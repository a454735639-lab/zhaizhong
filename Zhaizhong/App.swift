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

/// 导入结果「条数骤降」时等待用户确认
struct PendingReplace {
    let result: ImportParser.Result
    let source: String
    let oldCount: Int
    var newCount: Int { result.records.count }
}

@MainActor
final class Store: ObservableObject {
    /// 上次退出时的设置（搜索词 / 筛选 / 标签页）持久化在 UserDefaults，重进恢复。
    private let defaults = UserDefaults.standard

    /// 空白字符：含中文输入法常打出的全角空格 U+3000
    private static let padChars = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "\u{3000}"))

    /// 输入防抖：连打时只在停顿后重算，避免每个字符都全表扫
    private var queryTask: Task<Void, Never>?
    @Published var query = "" {
        didSet {
            queryTask?.cancel()
            queryTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                // 防抖之后再落盘：原来每个字符都写一次 UserDefaults
                if defaults.string(forKey: "ui.query") != query {
                    defaults.set(query, forKey: "ui.query")
                }
                dirty()
            }
        }
    }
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

    @Published private(set) var dataset: Dataset = .empty
    @Published private(set) var isCustomData = false
    /// 是否存在上一版数据（「回滚到上次导入」）
    @Published private(set) var canRollback = false
    // 派生结果：只在筛选条件或数据变化时算一次。
    // 之前是 computed property，body 里被读 11 次 → 每次渲染全表扫 11 遍。
    @Published private(set) var results: [Record] = []
    @Published private(set) var regionCounts: [(String, Int)] = []
    @Published private(set) var statusCounts: [(String, Int)] = []
    @Published private(set) var regionStats: [RegionStat] = []
    @Published private(set) var inStockCount = 0
    @Published private(set) var closedCount = 0
    @Published private(set) var anomalyCount = 0
    /// 条数骤降、等待用户确认的导入结果
    @Published private(set) var pendingReplace: PendingReplace?

    private var ready = false

    init() {
        reload()
        query = defaults.string(forKey: "ui.query") ?? ""
        regionFilter = Set(defaults.stringArray(forKey: "ui.region") ?? [])
        statusFilter = Set(defaults.stringArray(forKey: "ui.status") ?? [])
        onlyAnomaly = defaults.bool(forKey: "ui.anomaly")
        tab = defaults.integer(forKey: "ui.tab")
        appearance = defaults.integer(forKey: "ui.appearance")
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
        let fm = FileManager.default
        isCustomData = fm.fileExists(atPath: Dataset.userURL.path)
        canRollback = fm.fileExists(atPath: Dataset.prevURL.path)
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
        let q = query.trimmingCharacters(in: Self.padChars).lowercased()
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
    }

    // MARK: - 导入 / 导出

    /// 落地解析结果并刷新（解析在后台线程做完再调这里）。
    /// 返回 true 表示这次导入「条数骤降」，已挂起等待用户确认，尚未写盘。
    @discardableResult
    func apply(_ r: ImportParser.Result, sourceName: String) throws -> Bool {
        guard !r.records.isEmpty else { throw ImportError.empty }
        let oldCount = dataset.records.count
        // 条数不到原有的一半，几乎都是选错文件 / 选错工作表 / 在 Excel 里筛选过再导出。
        // 这种情况不再直接覆盖，先问一句。
        if oldCount > 20 && r.records.count * 2 < oldCount {
            pendingReplace = PendingReplace(result: r, source: sourceName, oldCount: oldCount)
            return true
        }
        try commit(r, sourceName: sourceName)
        return false
    }

    /// 用户确认「就是要替换」
    func confirmReplace() {
        guard let p = pendingReplace else { return }
        pendingReplace = nil
        do {
            try commit(p.result, sourceName: p.source)
            noteImport("✓ 已替换为 \(p.newCount) 条（原 \(p.oldCount) 条，可在「数据」页回滚）")
        } catch {
            noteImport("✗ 保存失败：\(error.localizedDescription)")
            importMessage = "保存失败：" + error.localizedDescription
        }
    }

    func cancelReplace() {
        guard let p = pendingReplace else { return }
        pendingReplace = nil
        noteImport("· 已取消替换，保留原 \(dataset.records.count) 条（新文件解析出 \(p.newCount) 条）")
    }

    /// 一笔事务：tmp 落盘 → 旧文件留档 → 换新 → 失败则还原
    private func commit(_ r: ImportParser.Result, sourceName: String) throws {
        let ds = Dataset(headers: r.headers,
                         records: r.records,
                         generatedAt: Self.stamp(),
                         source: sourceName)
        let fm = FileManager.default
        try? fm.removeItem(at: Dataset.tmpURL)
        try ds.save(to: Dataset.tmpURL)

        if fm.fileExists(atPath: Dataset.userURL.path) {
            try? fm.removeItem(at: Dataset.prevURL)
            try? fm.copyItem(at: Dataset.userURL, to: Dataset.prevURL)
            Dataset.markNoBackup(Dataset.prevURL)
        }
        do {
            if fm.fileExists(atPath: Dataset.userURL.path) {
                try fm.removeItem(at: Dataset.userURL)
            }
            try fm.moveItem(at: Dataset.tmpURL, to: Dataset.userURL)
        } catch {
            // 换文件失败：把上一版放回去，别让用户既没有新数据也没有旧数据
            if fm.fileExists(atPath: Dataset.prevURL.path),
               !fm.fileExists(atPath: Dataset.userURL.path) {
                try? fm.copyItem(at: Dataset.prevURL, to: Dataset.userURL)
            }
            throw error
        }
        Dataset.markNoBackup(Dataset.userURL)
        reload()
    }

    /// 回滚到上一版（把 records.json 与 records.prev.json 对调，来回都能走）
    func rollback() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: Dataset.prevURL.path),
              fm.fileExists(atPath: Dataset.userURL.path) else {
            noteImport("· 没有可回滚的上一版数据")
            return
        }
        do {
            try? fm.removeItem(at: Dataset.tmpURL)
            try fm.moveItem(at: Dataset.userURL, to: Dataset.tmpURL)
            try fm.moveItem(at: Dataset.prevURL, to: Dataset.userURL)
            try fm.moveItem(at: Dataset.tmpURL, to: Dataset.prevURL)
        } catch {
            noteImport("✗ 回滚失败：\(error.localizedDescription)")
            importMessage = "回滚失败：" + error.localizedDescription
            return
        }
        Dataset.markNoBackup(Dataset.userURL)
        Dataset.markNoBackup(Dataset.prevURL)
        clearFilters()
        reload()
        noteImport("✓ 已回滚，当前 \(dataset.records.count) 条")
    }

    static var exportDir: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("债重导出", isDirectory: true)
    }

    func exportURL(records: [Record]) throws -> URL {
        let rows = records.map(\.row)
        let data = XLSXWriter.build(sheetName: "已登记名单（总表）",
                                    headers: ImportParser.expectedHeaders,
                                    rows: rows)
        let dir = Self.exportDir
        // 上次导出的临时文件不再需要，先清掉（导出后已被分享面板复制走）
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("债重查询-\(Self.exportFormatter.string(from: Date())).xlsx")
        // 导出文件含全量姓名/合同编号，和 records.json 一样按「锁屏不可读」写
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// 分享结束后清掉临时 xlsx：里面是全量客户名单，不该长期留在 tmp
    func cleanupExports() {
        try? FileManager.default.removeItem(at: Self.exportDir)
    }

    private static let exportFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmm"
        return f
    }()

    /// 清空用户数据，回到空列表（App 不带内置数据）
    func resetToEmpty() {
        let fm = FileManager.default
        try? fm.removeItem(at: Dataset.userURL)
        try? fm.removeItem(at: Dataset.prevURL)
        try? fm.removeItem(at: Dataset.tmpURL)
        clearFilters()
        reload()
    }

    // MARK: - 导入（统一入口，文件选择器 / 共享打开 都走这里）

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
                        let needsConfirm = try self.apply(r, sourceName: name)
                        if needsConfirm {
                            self.noteImport("⚠︎ 新文件只解析出 \(r.records.count) 条，不到原有的一半，等待确认")
                        } else {
                            var m = "✓ 导入成功 \(r.records.count) 条（工作表：\(r.sheetName)）"
                            if !r.warnings.isEmpty { m += " ⚠︎ " + r.warnings.joined(separator: "；") }
                            self.noteImport(m)
                        }
                    } catch {
                        self.noteImport("✗ 保存失败：\(error.localizedDescription)")
                        self.importMessage = "保存失败：" + error.localizedDescription
                    }
                }
            }
        }
    }

    /// 逐项自检当前数据，写进 importLog。
    /// 原来扫 Documents 目录找 xlsx 自检——v2.3.0 关掉文件共享后那个目录恒为空，
    /// 诊断永远停在「跳过解析自检」，等于没做。现在改成体检「已经导进来的这份数据」，
    /// 那才是用户真正会出问题的地方。
    func runSelfTest() {
        importLog = []
        noteImport("— 诊断 " + Self.stamp() + " —")
        let fm = FileManager.default

        // 1) 数据文件
        if let a = try? fm.attributesOfItem(atPath: Dataset.userURL.path) {
            let size = (a[.size] as? Int) ?? 0
            let prot = (a[.protectionKey] as? FileProtectionType)?.rawValue ?? "未知"
            noteImport("✓ 数据文件 \(size) 字节，保护等级 \(prot)")
        } else {
            noteImport("✗ 数据文件不存在：\(Dataset.userURL.path)")
        }
        if let a = try? fm.attributesOfItem(atPath: Dataset.prevURL.path) {
            let size = (a[.size] as? Int) ?? 0
            noteImport("· 上一版备份 \(size) 字节（可回滚）")
        }

        // 2) 记录完整性
        let recs = dataset.records
        guard !recs.isEmpty else {
            noteImport("✗ 当前没有记录，先到上面导入 .xlsx")
            return
        }
        noteImport("✓ 记录 \(recs.count) 条，来源 \(dataset.source.isEmpty ? "未知" : dataset.source)")
        if !dataset.generatedAt.isEmpty { noteImport("· 导入时间 \(dataset.generatedAt)") }

        let badDocs = recs.filter { $0.docs.count != DocCatalog.names.count }.count
        noteImport(badDocs == 0
                   ? "✓ 材料列 \(DocCatalog.names.count) 项齐全"
                   : "✗ \(badDocs) 条记录的材料列数异常（应为 \(DocCatalog.names.count)）")

        func fill(_ kp: KeyPath<Record, String>, _ label: String) {
            let n = recs.reduce(0) { $0 + ($1[keyPath: kp].isEmpty ? 0 : 1) }
            let mark = n == recs.count ? "✓" : "⚠︎"
            noteImport("\(mark) \(label) \(n)/\(recs.count)"
                       + (n == recs.count ? "" : "（\(recs.count - n) 条为空）"))
        }
        fill(\.name, "姓名")
        fill(\.seq, "档案编号")
        fill(\.region, "区域")
        fill(\.agent, "按揭员")
        fill(\.stockStatus, "在库状态")
        fill(\.intakeDate, "进件时间")
        fill(\.fileStatus, "档案状态")
        fill(\.cabinet, "柜子编号")
        fill(\.contractNo, "合同编号")

        // 3) 分布
        var byStatus: [String: Int] = [:]
        for r in recs {
            byStatus[r.stockStatus.isEmpty ? "(未填)" : r.stockStatus, default: 0] += 1
        }
        noteImport("· 状态分布：" + byStatus.sorted { $0.value > $1.value }
            .map { "\($0.key) \($0.value)" }.joined(separator: " / "))
        noteImport("· 材料异常 \(anomalyCount) 条，区域 \(regionStats.count) 个")

        if !dataset.headers.isEmpty {
            noteImport("· 表头 \(dataset.headers.count) 列："
                       + dataset.headers.prefix(4).joined(separator: " / ") + " …")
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
