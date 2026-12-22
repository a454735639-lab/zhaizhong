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

    /// 搜索词。
    ///
    /// 故意**不是** `@Published`：输入框自己持有文本（`SearchBar.text`），
    /// 停顿 120ms 后才写回这里。
    ///
    /// 之前是 `@Published` 且直接绑给 TextField，于是每敲一个字都会 `objectWillChange`
    /// → 整个 body 重算：List 重 diff 全表、FilterChips 的「全部」高亮翻转、
    /// 工具栏图标换形、列表头文案改口、清空按钮凭空插入 HStack。
    /// 中文输入法在组合期（marked text）被这次结构重建打断，拼音和候选就没了
    /// —— 也就是用户说的「经常打不出字」。
    var query = "" {
        didSet {
            defaults.set(query, forKey: "ui.query")
            dirty()
        }
    }
    /// 外部把搜索词清掉时（清除筛选 / 清空数据）通知界面同步输入框。
    /// 因为 query 不再是 @Published，界面收不到它变化的通知，所以单独发一个信号。
    @Published private(set) var queryEpoch = 0
    @Published var regionFilter: Set<String> = [] { didSet { defaults.set(Array(regionFilter), forKey: "ui.region"); dirty() } }
    @Published var statusFilter: Set<String> = [] { didSet { defaults.set(Array(statusFilter), forKey: "ui.status"); dirty() } }
    @Published var onlyAnomaly = false { didSet { defaults.set(onlyAnomaly, forKey: "ui.anomaly"); dirty() } }
    @Published var tab = 0 { didSet { defaults.set(tab, forKey: "ui.tab") } }
    /// 外观模式：0 跟随系统 / 1 浅色 / 2 深色。写入后立即改所有窗口的 override。
    @Published var appearance = 0 {
        didSet {
            defaults.set(appearance, forKey: "ui.appearance")
            applyAppearance()
        }
    }
    /// 液态玻璃质感：开 → 卡片/面板半透明 + 折射 + 安全底色；关 → 实色卡片
    @Published var glass = true {
        didSet { Theme.glass = glass; defaults.set(glass, forKey: "ui.glass") }
    }

    @Published private(set) var dataset: Dataset = .empty
    @Published private(set) var isCustomData = false
    // 派生结果：只在筛选条件或数据变化时算一次。
    // 之前是 computed property，body 里被读 11 次 → 每次渲染全表扫 11 遍。
    @Published private(set) var results: [Record] = []
    @Published private(set) var regionCounts: [(String, Int)] = []
    @Published private(set) var statusCounts: [(String, Int)] = []
    @Published private(set) var regionStats: [RegionStat] = []
    @Published private(set) var inStockCount = 0
    @Published private(set) var closedCount = 0
    @Published private(set) var anomalyCount = 0

    private var ready = false

    init() {
        reload()
        query = defaults.string(forKey: "ui.query") ?? ""
        regionFilter = Set(defaults.stringArray(forKey: "ui.region") ?? [])
        statusFilter = Set(defaults.stringArray(forKey: "ui.status") ?? [])
        onlyAnomaly = defaults.bool(forKey: "ui.anomaly")
        tab = defaults.integer(forKey: "ui.tab")
        appearance = defaults.integer(forKey: "ui.appearance")
        glass = defaults.object(forKey: "ui.glass") as? Bool ?? true
        Theme.glass = glass
        ready = true
        recompute()
        // 属性观察器在 init 内不触发，这里补一次
        applyAppearance()
    }

    /// 应用外观模式到所有活跃窗口（iOS 15+ 用 UIWindowScene，回退到 keyWindow）
    func applyAppearance() {
        let style: UIUserInterfaceStyle
        switch appearance {
        case 1: style = .light
        case 2: style = .dark
        default: style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows { w.overrideUserInterfaceStyle = style }
        }
    }

    func reload() {
        Dataset.migrateLegacyIfNeeded()
        isCustomData = FileManager.default.fileExists(atPath: Dataset.userURL.path)
        dataset = Dataset.loadEffective()
        // apply() 不会写入空数据集，所以「文件在、记录为空」只可能是文件损坏
        if isCustomData, dataset.records.isEmpty {
            noteImport("⚠︎ records.json 存在但解析不出记录（可能已损坏），当前按空数据处理")
        }
        rebuildRegionStats()
        if ready { recompute() }
    }
    /// 是否处于筛选/搜索状态（用于按钮图标与文案）
    var isFiltering: Bool {
        !regionFilter.isEmpty || !statusFilter.isEmpty || onlyAnomaly || !query.isEmpty
    }

    private func dirty() { if ready { recompute() } }

    /// 一趟遍历同时算：结果集、各区域/状态计数、区域统计、三个汇总数
    private func recompute() {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let hasQuery = !q.isEmpty
        let hasRegion = !regionFilter.isEmpty
        let hasStatus = !statusFilter.isEmpty

        var out: [Record] = []
        var byRegion: [String: Int] = [:]
        var byStatus: [String: Int] = [:]
        var inStock = 0, closed = 0, anomaly = 0

        for r in dataset.records {
            let nameHit = !hasQuery || r.nameLower.contains(q) || r.seqLower.contains(q)
                || (!r.contractLower.isEmpty && r.contractLower.contains(q))
            let regionHit = !hasRegion || regionFilter.contains(r.region)
            let statusHit = !hasStatus || statusFilter.contains(r.stockStatus)
            let isAnomaly = r.anomalyFlag
            let anomalyHit = !onlyAnomaly || isAnomaly

            // 区域/状态计数：按「除自身之外」的条件统计，这样勾一项能看到另一项的剩余分布
            if nameHit && statusHit && anomalyHit, !r.region.isEmpty {
                byRegion[r.region, default: 0] += 1
            }
            if nameHit && regionHit && anomalyHit, !r.stockStatus.isEmpty {
                byStatus[r.stockStatus, default: 0] += 1
            }

            guard nameHit, regionHit, statusHit, anomalyHit else { continue }
            out.append(r)

            if r.stockStatus == "在库" { inStock += 1 }
            if r.stockStatus == "已结清" { closed += 1 }
            if isAnomaly { anomaly += 1 }
        }

        func ranked(_ m: [String: Int]) -> [(String, Int)] {
            m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        }

        results = out
        regionCounts = ranked(byRegion)
        statusCounts = ranked(byStatus)
        inStockCount = inStock
        closedCount = closed
        anomalyCount = anomaly
    }

    /// 区域统计只看全量、不跟查询联动 → 只在数据变化时算一次
    private func rebuildRegionStats() {
        var agg: [String: (Int, Int, Int)] = [:]
        agg.reserveCapacity(128)
        for r in dataset.records {
            let key = r.region.isEmpty ? "(未填)" : r.region
            var a = agg[key] ?? (0, 0, 0)
            a.0 += 1
            if r.stockStatus == "在库" { a.1 += 1 }
            if r.stockStatus == "已结清" { a.2 += 1 }
            agg[key] = a
        }
        regionStats = agg
            .map { RegionStat(region: $0.key, total: $0.value.0,
                              inStock: $0.value.1, closed: $0.value.2) }
            .sorted { $0.total > $1.total }
    }

    func clearFilters() {
        query = ""
        regionFilter = []
        statusFilter = []
        onlyAnomaly = false
        queryEpoch &+= 1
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
        // 上次导出的临时文件不再需要，先清掉（导出后已被分享面板复制走）
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("债重查询-\(Self.exportFormatter.string(from: Date())).xlsx")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static let exportFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmm"
        return f
    }()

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
        // 选错文件（比如 .xls / .csv / 图片）时给明确提示，而不是抛 zip 结构错误
        guard data.count > 4, data[0] == 0x50, data[1] == 0x4B else {
            noteImport("✗ \(name) 不是 .xlsx（缺 zip 头 PK）")
            importMessage = "这个文件不是 .xlsx 格式。\n请选后缀为 .xlsx 的 Excel 文件（.xls 不支持）。"
            return
        }
        if importing {
            noteImport("· 已有导入正在进行，忽略本次（\(name)）")
            return
        }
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
        stampFormatter.string(from: Date())
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}

enum ImportError: LocalizedError {
    case empty

    var errorDescription: String? {
        switch self {
        case .empty: return "表格中没有解析出有效记录，请确认选择的是「已登记名单（总表）」"
        }
    }
}
