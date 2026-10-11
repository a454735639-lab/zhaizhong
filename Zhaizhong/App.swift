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
