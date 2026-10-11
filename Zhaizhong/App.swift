import SwiftUI

@main
struct ZhaizhongApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
        }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var query = ""
    @Published var regionFilter: String? = nil
    @Published var statusFilter: String? = nil
    @Published var onlyAnomaly = false

    @Published private(set) var dataset: Dataset = .empty
    @Published private(set) var isCustomData = false
    @Published var toast: String? = nil

    init() {
        reload()
    }

    func reload() {
        let custom = FileManager.default.fileExists(atPath: Dataset.userURL.path)
        isCustomData = custom
        dataset = Dataset.loadEffective()
    }

    var regions: [String] {
        Set(dataset.records.map(\.region).filter { !$0.isEmpty }).sorted()
    }

    var statuses: [String] {
        Set(dataset.records.map(\.stockStatus).filter { !$0.isEmpty }).sorted()
    }

    var results: [Record] {
        dataset.records.filter { r in
            if let g = regionFilter, r.region != g { return false }
            if let s = statusFilter, r.stockStatus != s { return false }
            if onlyAnomaly, !r.docs.contains(where: DocCatalog.isAnomaly) { return false }
            return r.matchesName(query)
        }
    }

    var isFiltering: Bool {
        regionFilter != nil || statusFilter != nil || onlyAnomaly || !query.isEmpty
    }

    func clearFilters() {
        query = ""
        regionFilter = nil
        statusFilter = nil
        onlyAnomaly = false
    }

    // MARK: - 导入 / 导出

    /// 落地解析结果并刷新（解析在后台线程做完再调这里）
    func apply(_ r: ImportParser.Result, sourceName: String) throws {
        guard !r.records.isEmpty else { throw ImportError.empty }
        let ds = Dataset(
            headers: r.headers,
            records: r.records,
            generatedAt: Self.stamp(),
            source: sourceName
        )
        try ds.save(to: Dataset.userURL)
        reload()
    }

    func exportURL(records: [Record]) throws -> URL {
        let rows = records.map(\.row)
        let data = XLSXWriter.build(sheetName: "已登记名单（总表）",
                                    headers: ImportParser.expectedHeaders,
                                    rows: rows)
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("债重导出", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmm"
        let url = dir.appendingPathComponent("债重查询-\(f.string(from: Date())).xlsx")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// 恢复内置数据
    func resetToBundled() {
        try? FileManager.default.removeItem(at: Dataset.userURL)
        reload()
    }

    // MARK: - 导入（统一入口，文件选择器 / 共享打开 / 扫 Documents 都走这里）

    @Published var importLog: [String] = []
    @Published var importMessage: String?
    @Published private(set) var importing = false

    func noteImport(_ s: String) {
        importLog.insert(s, at: 0)
        if importLog.count > 60 { importLog.removeLast(importLog.count - 60) }
    }

    /// 从任意 URL 导入：同步读进内存（安全作用域只在调用栈内有效），解析放到后台。
    func importFile(at url: URL) {
        let name = url.lastPathComponent
        let scoped = url.startAccessingSecurityScopedResource()
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            noteImport("✗ 读取 \(name) 失败：\(error.localizedDescription)")
            importMessage = "读取文件失败：" + error.localizedDescription
            return
        }
        if scoped { url.stopAccessingSecurityScopedResource() }
        noteImport("✓ 读取 \(name) \(data.count) 字节")
        importData(data, name: name)
    }

    func importData(_ data: Data, name: String) {
        importing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try ImportParser.parse(data: data) }
            DispatchQueue.main.async {
                self.importing = false
                switch outcome {
                case .failure(let e):
                    self.noteImport("✗ 解析失败：\(e.localizedDescription)")
                    self.importMessage = "解析失败：" + e.localizedDescription
                case .success(let r):
                    do {
                        try self.apply(r, sourceName: name)
                        var m = "✓ 导入成功 \(r.records.count) 条（工作表：\(r.sheetName)）"
                        if !r.warnings.isEmpty { m += " ⚠︎ " + r.warnings.joined(separator: "；") }
                        self.noteImport(m)
                    } catch {
                        self.noteImport("✗ 保存失败：\(error.localizedDescription)")
                        self.importMessage = "保存失败：" + error.localizedDescription
                    }
                }
            }
        }
    }

    /// Documents 目录里的候选 .xlsx（新到旧）
    func documentsXLSX() -> [URL] {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
        let files = (try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "xlsx" && !$0.lastPathComponent.hasPrefix("~$") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 逐项自检，写进 importLog
    func runSelfTest() {
        importLog = []
        noteImport("— 诊断 " + Self.stamp() + " —")
        let fm = FileManager.default

        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let files = (try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            noteImport("Documents：\(docs.path)")
            noteImport("· 目录内 \(files.count) 个文件")
            for f in files.prefix(20) {
                let sz = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
                noteImport("  · \(f.lastPathComponent) \(sz)B")
            }
        } else {
            noteImport("✗ 取不到 Documents 目录")
        }

        if let u = Bundle.main.url(forResource: "records", withExtension: "json") {
            let n = Dataset.loadJSON(u)?.records.count ?? -1
            noteImport(n > 0 ? "✓ 内置数据 \(n) 条" : "✗ 内置 records.json 读不出记录")
        } else {
            noteImport("· 无内置 records.json（正常，数据靠导入）")
        }

        guard let p = documentsXLSX().first else {
            noteImport("· Documents 里没有 .xlsx，跳过解析自检")
            return
        }
        do {
            let d = try Data(contentsOf: p)
            noteImport("✓ 读取 \(p.lastPathComponent) \(d.count) 字节")
            let names = try XLSX.sheetNames(data: d)
            noteImport("· 工作表 \(names.count) 个：" + names.prefix(5).joined(separator: " / "))
            let r = try ImportParser.parse(data: d)
            noteImport("✓ 解析 \(r.sheetName)：\(r.records.count) 条"
                       + (r.warnings.isEmpty ? "" : " ⚠︎ " + r.warnings.joined(separator: "；")))
        } catch {
            noteImport("✗ 解析自检失败：\(error.localizedDescription)")
        }
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: Date())
    }
}

enum ImportError: LocalizedError {
    case empty

    var errorDescription: String? {
        switch self {
        case .empty: return "表格中没有解析出有效记录，请确认选择的是「已登记名单（总表）」"
        }
    }
}
