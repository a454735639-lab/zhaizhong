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
    let haystack: String

    func matches(_ q: String) -> Bool {
        let k = q.trimmingCharacters(in: .whitespaces)
        if k.isEmpty { return true }
        return haystack.contains(k.lowercased())
    }

    static func == (l: Record, r: Record) -> Bool { l.id == r.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum DocCatalog {
    /// 材料清单（列 9…34，共 26 项中的前 22 项为签署材料，后 4 项为附加材料）
    static let names: [String] = [
        "借据（3份）", "借款合同（3份）", "本次贷款费用明细表（1份）", "养护须知（1份）",
        "授权付款委托书（4份）", "委托担保协议书（2份）", "贷款用途与还款方式责任须知（4份）",
        "服务合同（2份）", "居间服务协议（2份）", "意向协议书（1份）", "授权声明（1份）",
        "承诺书", "贷款知悉函", "客户须知函", "贷款申请书", "关于人行征信的说明函",
        "承诺书（海印）", "债权转让通知", "担保合同", "保证担保书", "定金协议",
        "债权转让协议", "准入申请表", "告知书", "保证书", "借款协议",
    ]

    /// 判断该格是否算「已归档」
    static func isFiled(_ v: String) -> Bool {
        !v.isEmpty && v != "/"
    }

    /// 异常标记（漏签/未按手印/签错等）
    static func isAnomaly(_ v: String) -> Bool {
        v.contains("漏") || v.contains("未按") || v.contains("错") || v.contains("未签")
    }
}

struct Dataset {
    let headers: [String]
    let records: [Record]
    let generatedAt: String
    let source: String

    static let empty = Dataset(headers: [], records: [], generatedAt: "", source: "")

    static func load() -> Dataset {
        guard let url = Bundle.main.url(forResource: "records", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["rows"] as? [[String]] else {
            return .empty
        }
        let headers = (root["headers"] as? [String]) ?? []
        var out: [Record] = []
        out.reserveCapacity(rows.count)
        for (i, r) in rows.enumerated() {
            func at(_ n: Int) -> String { n < r.count ? r[n] : "" }
            let docs = (8...33).map { at($0) }
            let rec = Record(
                id: i,
                seq: at(0), name: at(1), region: at(2), agent: at(3),
                regionHead: at(4), stockStatus: at(5), intakeDate: at(6),
                fileStatus: at(7), docs: docs, cabinet: at(34),
                settleDate: at(35), hasSlash: at(36), missingFlag: at(37),
                haystack: r.joined(separator: "\u{1}").lowercased()
            )
            out.append(rec)
        }
        return Dataset(
            headers: headers,
            records: out,
            generatedAt: (root["generatedAt"] as? String) ?? "",
            source: (root["source"] as? String) ?? ""
        )
    }
}
