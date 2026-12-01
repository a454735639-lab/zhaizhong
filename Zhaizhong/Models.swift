import Foundation

struct Record: Identifiable, Hashable {
    let id: Int
    let seq: String
    let name: String
    let region: String
    let agent: String          // 按揭员
    let regionHead: String     // 区域总
    let stockStatus: String    // 在库状态
    let intakeDate: String     // 进件时间
    let fileStatus: String     // 档案状态
    let contractNo: String     // 合同编号（表中若无该列则为空）
    let docs: [String]         // 26 项材料，与 DocCatalog.names 对齐
    let cabinet: String        // 柜子编号
    let settleDate: String     // 结清日期
    let hasSlash: String
    let missingFlag: String

    /// 预计算缓存：避免每次按键全表重扫 26 项材料、反复 lowercased()
    let nameLower: String
    let seqLower: String
    let contractLower: String
    let anomalyFlag: Bool
    let anomalyCount: Int
    /// 列表行展示文本（预计算，避免滚动时每帧拼字符串）
    let line2: String
    let line3: String
    let lineContract: String

    init(id: Int, seq: String, name: String, region: String, agent: String,
         regionHead: String, stockStatus: String, intakeDate: String,
         fileStatus: String, docs: [String], cabinet: String,
         settleDate: String, hasSlash: String, missingFlag: String,
         contractNo: String = "") {
        self.id = id
        self.seq = seq
        self.name = name
        self.region = region
        self.agent = agent
        self.regionHead = regionHead
        self.stockStatus = stockStatus
        self.intakeDate = intakeDate
        self.fileStatus = fileStatus
        self.docs = docs
        self.cabinet = cabinet
        self.settleDate = settleDate
        self.hasSlash = hasSlash
        self.missingFlag = missingFlag
        self.contractNo = contractNo
        self.nameLower = name.lowercased()
        self.seqLower = seq.lowercased()
        self.contractLower = contractNo.lowercased()
        let ac = docs.filter { DocCatalog.isAnomaly($0) }.count
        self.anomalyCount = ac
        self.anomalyFlag = ac > 0
        self.line2 = [region, agent].filter { !$0.isEmpty }.joined(separator: " · ")
        var p3: [String] = []
        if !seq.isEmpty { p3.append("档案编号 \(seq)") }
        if !cabinet.isEmpty { p3.append("柜 \(cabinet)") }
        if !intakeDate.isEmpty { p3.append("进件日期 \(intakeDate)") }
        self.line3 = p3.joined(separator: " · ")
        self.lineContract = contractNo.isEmpty ? "" : "合同编号 \(contractNo)"
    }

    /// 还原成 38 列行，用于导出
    var row: [String] {
        [seq, name, region, agent, regionHead, stockStatus, intakeDate, fileStatus]
            + docs + [cabinet, settleDate, hasSlash, missingFlag, contractNo]
    }

    static func == (l: Record, r: Record) -> Bool { l.id == r.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum DocCatalog {
    static let names: [String] = [
        "借据（3份）", "借款合同（3份）", "本次贷款费用明细表（1份）", "养护须知（1份）",
        "授权付款委托书（4份）", "委托担保协议书（2份）", "贷款用途与还款方式责任须知（4份）",
        "服务合同（2份）", "居间服务协议（2份）", "意向协议书（1份）", "授权声明（1份）",
        "承诺书", "贷款知悉函", "客户须知函", "贷款申请书", "关于人行征信的说明函",
        "承诺书（海印）", "债权转让通知", "担保合同", "保证担保书", "定金协议",
        "债权转让协议", "准入申请表", "告知书", "保证书", "借款协议",
    ]

    static func isFiled(_ v: String) -> Bool { !v.isEmpty && v != "/" }

    /// 异常标记词表。
    /// 原来用 `v.contains("错")` 一个单字兜底，命中面太宽：
    /// 「错峰」「无差错」「交错」都会被标成材料异常，直接把用户引到不存在的缺件上。
    /// 这里收成明确词：漏笔/未签/签错/日期错 各成一类，保留「漏」单字
    /// 是因为表里确实有「漏身份证」这类写法。
    private static let anomalyWords = [
        "漏签", "漏盖", "漏填", "漏", "未按手印", "未按", "未签字", "未签",
        "签错", "错签", "日期错", "金额错", "错填",
    ]

    static func isAnomaly(_ v: String) -> Bool {
        anomalyWords.contains { v.contains($0) }
    }
}

struct RegionStat: Identifiable, Hashable {
    var id: String { region }
    let region: String
    let total: Int
    let inStock: Int
    let closed: Int
}

struct Dataset {
    var headers: [String]
    var records: [Record]
    var generatedAt: String
    var source: String

    static let empty = Dataset(headers: [], records: [], generatedAt: "", source: "")

    /// 用户导入的数据（Documents）。App 不带内置数据，首启为空。
    static func loadEffective() -> Dataset {
        migrateLegacyIfNeeded()
        return loadJSON(Self.userURL) ?? .empty
    }

    /// 旧路径（仅用于一次性迁移）
    static var legacyUserURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("records.json")
    }

    /// 把旧版本放在 Documents/records.json 的名单搬进受保护目录（幂等）。
    /// 用「读字节 + 重新写」而不是 move：move 会连旧的文件保护等级一起带过来。
    static func migrateLegacyIfNeeded() {
        let fm = FileManager.default
        let old = legacyUserURL
        let new = userURL
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        guard let d = try? Data(contentsOf: old) else { return }
        guard (try? d.write(to: new, options: [.atomic, .completeFileProtection])) != nil else { return }
        markNoBackup(new)
        try? fm.removeItem(at: old)
    }

    /// 名单不进 iCloud/iTunes 备份：丢了重新导入 Excel 即可，几秒钟的事
    static func markNoBackup(_ url: URL) {
        var u = url
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }

    /// 客户名单含个人隐私，放在 Application Support 而不是 Documents ——
    /// Documents 会被「文件」App / iTunes 文件共享暴露在「我的 iPhone」下。
    static var userURL: URL {
        let fm = FileManager.default
        var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir.appendPathComponent("Zhaizhong", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("records.json")
    }

    /// 上一版（回滚用）与导入中转文件，与主文件同目录。
    /// 导入改成一笔事务：先写 tmp → 校验 → 旧文件留档成 prev → 换上新文件。
    /// 这样「选错文件 / 选错工作表 / 筛选后只导出几行」都不会把全量名单直接冲掉。
    static var prevURL: URL {
        userURL.deletingLastPathComponent().appendingPathComponent("records.prev.json")
    }

    static var tmpURL: URL {
        userURL.deletingLastPathComponent().appendingPathComponent("records.tmp.json")
    }

    static func loadJSON(_ url: URL) -> Dataset? {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["rows"] as? [[String]] else { return nil }
        let headers = (root["headers"] as? [String]) ?? []
        var out: [Record] = []
        out.reserveCapacity(rows.count)
        for (i, r) in rows.enumerated() {
            func at(_ n: Int) -> String { n < r.count ? r[n] : "" }
            // 姓名为空的行不导入（含旧版本遗留的数据）
            if at(1).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            out.append(Record(
                id: i,
                seq: at(0), name: at(1), region: at(2), agent: at(3),
                regionHead: at(4), stockStatus: at(5), intakeDate: at(6),
                fileStatus: at(7), docs: (8...33).map { at($0) }, cabinet: at(34),
                settleDate: at(35), hasSlash: at(36), missingFlag: at(37),
                contractNo: at(38)
            ))
        }
        return Dataset(
            headers: headers, records: out,
            generatedAt: (root["generatedAt"] as? String) ?? "",
            source: (root["source"] as? String) ?? ""
        )
    }

    func save(to url: URL) throws {
        let payload: [String: Any] = [
            "generatedAt": generatedAt,
            "source": source,
            "headers": headers,
            "rows": records.map(\.row),
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        // CompleteFileProtection：设备锁屏后该文件不可读；.atomic 保证写入中途断电不损坏
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        Dataset.markNoBackup(url)
    }
}
