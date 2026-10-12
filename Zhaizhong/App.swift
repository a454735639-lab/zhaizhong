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
    /// 上次退出时的设置（搜索词 / 筛选 / 标签页）持久化在 UserDefaults，重进恢复。
    private let defaults = UserDefaults.standard

    @Published var query = "" { didSet { defaults.set(query, forKey: "ui.query") } }
    @Published var regionFilter: Set<String> = [] { didSet { defaults.set(Array(regionFilter), forKey: "ui.region") } }
    @Published var statusFilter: Set<String> = [] { didSet { defaults.set(Array(statusFilter), forKey: "ui.status") } }
    @Published var onlyAnomaly = false { didSet { defaults.set(onlyAnomaly, forKey: "ui.anomaly") } }
    @Published var tab = 0 { didSet { defaults.set(tab, forKey: "ui.tab") } }

    @Published private(set) var dataset: Dataset = .empty
    @Published private(set) var isCustomData = false
    @Published var toast: String? = nil

    init() {
        reload()
        query = defaults.string(forKey: "ui.query") ?? ""
        regionFilter = Set(defaults.stringArray(forKey: "ui.region") ?? [])
        statusFilter = Set(defaults.stringArray(forKey: "ui.status") ?? [])
        onlyAnomaly = defaults.bool(forKey: "ui.anomaly")
        tab = defaults.integer(forKey: "ui.tab")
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
            if !regionFilter.isEmpty, !regionFilter.contains(r.region) { return false }
            if !statusFilter.isEmpty, !statusFilter.contains(r.stockStatus) { return false }
            if onlyAnomaly, !r.docs.contains(where: DocCatalog.isAnomaly) { return false }
            return r.matchesName(query)
        }
    }

    var isFiltering: Bool {
        !regionFilter.isEmpty || !statusFilter.isEmpty || onlyAnomaly || !query.isEmpty
    }

    /// 当前结果里每个区域/状态的条数（供筛选面板显示）
    var regionCounts: [(String, Int)] {
        let pool = dataset.records.filter { r in
            if !statusFilter.isEmpty, !statusFilter.contains(r.stockStatus) { return false }
            if onlyAnomaly, !r.docs.contains(where: DocCatalog.isAnomaly) { return false }
            return r.matchesName(query)
        }
        var m: [String: Int] = [:]
        for r in pool where !r.region.isEmpty { m[r.region, default: 0] += 1 }
        return m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    }

    var statusCounts: [(String, Int)] {
        let pool = dataset.records.filter { r in
            if !regionFilter.isEmpty, !regionFilter.contains(r.region) { return false }
            if onlyAnomaly, !r.docs.contains(where: DocCatalog.isAnomaly) { return false }
            return r.matchesName(query)
        }
        var m: [String: Int] = [:]
        for r in pool where !r.stockStatus.isEmpty { m[r.stockStatus, default: 0] += 1 }
        return m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
    }

    func clearFilters() {
        query = ""
        regionFilter = []
        statusFilter = []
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

    /// 清空用户数据，回到空列表（App 不带内置数据）
    func resetToEmpty() {
        try? FileManager.default.removeItem(at: Dataset.userURL)
        clearFilters()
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

        noteImport("· 无内置数据（正常，数据靠导入）")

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
