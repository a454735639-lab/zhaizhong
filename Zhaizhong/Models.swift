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
    let docs: [String]         // 26 项材料，与 DocCatalog.names 对齐
    let cabinet: String        // 柜子编号
    let settleDate: String     // 结清日期
    let hasSlash: String
    let missingFlag: String

    /// 还原成 38 列行，用于导出
    var row: [String] {
        [seq, name, region, agent, regionHead, stockStatus, intakeDate, fileStatus]
            + docs + [cabinet, settleDate, hasSlash, missingFlag]
    }

    /// 只按姓名检索（含拼音无关的子串匹配）
    func matchesName(_ q: String) -> Bool {
        let k = q.trimmingCharacters(in: .whitespaces)
        if k.isEmpty { return true }
        return name.lowercased().contains(k.lowercased())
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

    static func isAnomaly(_ v: String) -> Bool {
        v.contains("漏") || v.contains("未按") || v.contains("错") || v.contains("未签")
    }
}

struct Dataset {
    var headers: [String]
    var records: [Record]
    var generatedAt: String
    var source: String

    static let empty = Dataset(headers: [], records: [], generatedAt: "", source: "")

    /// 内置数据（bundle）
    static func loadBundled() -> Dataset {
        guard let url = Bundle.main.url(forResource: "records", withExtension: "json") else {
            return .empty
        }
        return loadJSON(url) ?? .empty
    }

    /// 用户导入的数据（Documents），不存在则回退内置
    static func loadEffective() -> Dataset {
        if let d = loadJSON(Self.userURL) { return d }
        return loadBundled()
    }

    static var userURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("records.json")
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
            out.append(Record(
                id: i,
                seq: at(0), name: at(1), region: at(2), agent: at(3),
                regionHead: at(4), stockStatus: at(5), intakeDate: at(6),
                fileStatus: at(7), docs: (8...33).map { at($0) }, cabinet: at(34),
                settleDate: at(35), hasSlash: at(36), missingFlag: at(37)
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
        try data.write(to: url, options: .atomic)
    }
}
