import Foundation

/// 把 xlsx 的工作表转成 Record 列表。表头在第 2 行、数据从第 3 行起（与源表一致），
/// 同时兼容「表头在第 1 行」的简化表。
enum ImportParser {

    static let expectedHeaders = [
        "序号", "姓名", "区域", "按揭员", "区域总", "在库状态", "进件时间", "档案状态",
        "借据", "借款合同", "费用明细表", "养护须知", "授权付款委托书", "委托担保协议书",
        "责任须知", "服务合同", "居间服务协议", "意向协议书", "授权声明", "承诺书",
        "贷款知悉函", "客户须知函", "贷款申请书", "征信说明函", "承诺书（海印）",
        "债权转让通知", "担保合同", "保证担保书", "定金协议", "债权转让协议",
        "准入申请表", "告知书", "保证书", "借款协议",
        "柜子编号", "结清日期", "是否含有“/”", "缺件标记",
    ]

    struct Result {
        let records: [Record]
        let headers: [String]
        let sheetName: String
        let skipped: Int
        let warnings: [String]
    }

    private static let bad = ["#N/A", "#VALUE!", "#REF!", "#DIV/0!", "#NAME?", "None", "null"]

    static func parse(url: URL) throws -> Result {
        try parse(data: try Data(contentsOf: url))
    }

    static func parse(data: Data) throws -> Result {
        let sheet = try XLSX.read(data: data, sheet: nil)
        let rows = sheet.rows
        guard !rows.isEmpty else {
            return Result(records: [], headers: [], sheetName: sheet.name,
                          skipped: 0, warnings: ["工作表为空"])
        }

        // 定位表头行：找含「姓名」的行
        var headerRow = -1
        for (i, r) in rows.prefix(10).enumerated() where r.contains(where: { $0.contains("姓名") }) {
            headerRow = i
            break
        }
        if headerRow < 0 { headerRow = 0 }
        let headers = rows[headerRow].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let dataRows = rows.dropFirst(headerRow + 1)

        var warnings: [String] = []
        var records: [Record] = []
        var skipped = 0
        var seq = 0

        for raw in dataRows {
            var r = raw.map { clean($0) }
            while r.count < 38 { r.append("") }
            r = Array(r.prefix(38))

            // 只有这两列可能是 Excel 日期序列号
            r[6] = asDate(r[6])
            r[35] = asDate(r[35])

            if r.allSatisfy({ $0.isEmpty }) { continue }
            // 只丢掉连序号/柜子都没有的空壳行
            if r[1].isEmpty && r[2].isEmpty && r[5].isEmpty && r[34].isEmpty && r[0].isEmpty {
                skipped += 1
                continue
            }

            if r[0].isEmpty {
                seq += 1
                r[0] = String(seq)
            } else if let v = Int(r[0]) {
                seq = v
            }

            let docs = Array(r[8...33])
            records.append(Record(
                id: records.count,
                seq: r[0], name: r[1], region: r[2], agent: r[3], regionHead: r[4],
                stockStatus: r[5], intakeDate: r[6], fileStatus: r[7],
                docs: docs, cabinet: r[34], settleDate: r[35],
                hasSlash: asBool(r[36]), missingFlag: asBool(r[37])
            ))
        }

        if records.isEmpty { warnings.append("未解析出任何记录，请确认表格结构") }
        if skipped > 0 { warnings.append("跳过 \(skipped) 行无效数据") }
        let found = Set(headers)
        if !found.contains("姓名") { warnings.append("未找到「姓名」列，可能选错了工作表") }

        return Result(records: records, headers: headers, sheetName: sheet.name,
                      skipped: skipped, warnings: warnings)
    }

    private static func clean(_ v: String) -> String {
        let s = v.trimmingCharacters(in: .whitespacesAndNewlines)
        if bad.contains(s) { return "" }
        return s.replacingOccurrences(of: "\n", with: " ")
    }

    /// 日期列：Excel 序列号 -> yyyy-MM-dd，已是文本的原样返回
    private static func asDate(_ v: String) -> String {
        let s = v.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return "" }
        if let d = Double(s), d > 20000, d < 60000 {
            return XLSX.dateString(serial: d) ?? s
        }
        if let r = s.range(of: " "), s.count > 10, s.hasPrefix("20") || s.hasPrefix("19") {
            return String(s[s.startIndex..<r.lowerBound])
        }
        return s
    }

    /// 布尔列（是否含有"/"、缺件标记）
    private static func asBool(_ v: String) -> String {
        switch v.trimmingCharacters(in: .whitespaces).lowercased() {
        case "1", "true", "是", "yes": return "是"
        default: return ""
        }
    }
}
