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
        "合同编号",
    ]

    struct Result {
        let records: [Record]
        let headers: [String]
        let sheetName: String
        let skipped: Int
        let warnings: [String]
    }

    private static let bad = ["#N/A", "#VALUE!", "#REF!", "#DIV/0!", "#NAME?", "None", "null"]

    /// 源表列名与模板简称差得较远的几处，显式列出来。
    /// 光靠归一化/包含匹配救不了：「关于人行征信的说明函」里「征信」和「说明函」中间夹了个「的」，
    /// 模板的「征信说明函」既不是它的子串、它也不是模板的子串，只能落到位置兜底。
    /// 键是归一化后的模板名。
    private static let headerAliases: [String: [String]] = [
        "征信说明函": ["关于人行征信的说明函", "人行征信说明函", "征信的说明函"],
        "费用明细表": ["本次贷款费用明细表", "贷款费用明细表"],
        "责任须知": ["贷款用途与还款方式责任须知", "贷款人对贷款用途与还款方式及责任须知"],
    ]

    /// 空白字符：含中文输入法常打出的全角空格 U+3000（`.whitespaces` 不含它）
    private static let padChars = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "\u{3000}"))

    static func parse(data: Data) throws -> Result {
        let sheet = try XLSX.read(data: data, sheet: nil)
        let rows = sheet.rows
        guard !rows.isEmpty else {
            return Result(records: [], headers: [], sheetName: sheet.name,
                          skipped: 0, warnings: ["工作表为空"])
        }

        // 定位表头行：在前 50 行里挑「核心列名命中最多」的一行。
        // 原先只找「姓名」且限前 10 行，表头一旦在更下面就会退化成 headerRow = 0，
        // 把标题行当表头、整表字段静默平移，却照报「导入成功」。
        let coreNames = ["序号", "姓名", "区域", "按揭员", "区域总", "在库状态", "进件时间", "档案状态"]
        var headerRow = -1
        var bestHits = 0
        for (i, r) in rows.prefix(50).enumerated() {
            var hits = 0
            for n in coreNames where r.contains(where: { $0.contains(n) }) { hits += 1 }
            if hits > bestHits {
                bestHits = hits
                headerRow = i
            }
        }
        if headerRow < 0 || bestHits < 3 { headerRow = 0 }
        let headers = rows[headerRow].map { $0.trimmingCharacters(in: padChars) }
        let dataRows = rows.dropFirst(headerRow + 1)

        var warnings: [String] = []

        // 列位映射：先按列名认领（归一化后精确 + 包含两轮），剩下的按原顺序回填。
        // 表里插入新列（例如「合同编号」）时不会让后面的列整体错位。
        let map = resolveColumns(headers)

        // 缺列要明说：某几列在表里根本不存在时，对应字段会整列变空，
        // 只靠「条数没变」是发现不了的。
        let missingCols = (0..<expectedHeaders.count).filter { map[$0] < 0 }
        if !missingCols.isEmpty {
            let names = missingCols.prefix(6).map { expectedHeaders[$0] }.joined(separator: "、")
            let more = missingCols.count > 6 ? " 等 \(missingCols.count) 列" : ""
            warnings.append("表中缺少「\(names)」\(more)，这些字段将为空")
        }

        // 位置兜底是最后一招：如果某个期望列被「按位置」塞进了一列表头文字毫不相干的列，
        // 必须点名说出来，否则「合同编号」里会静默出现「备注」的内容。
        var suspects: [String] = []
        for i in 0..<map.count {
            let j = map[i]
            guard j >= 0, j < headers.count else { continue }
            if !accepts(headers[j], expectedHeaders[i]) {
                suspects.append("「\(expectedHeaders[i])」←「\(headers[j])」")
            }
        }
        if !suspects.isEmpty {
            let head = suspects.prefix(4).joined(separator: "、")
            let more = suspects.count > 4 ? " 等 \(suspects.count) 处" : ""
            warnings.append("以下几列是按位置对上的、表头对不上，请核对：\(head)\(more)")
        }

        // 列是按位置映射的：表头与实际列位对不上必须说出来，否则数据静默装进错误字段。
        if bestHits < 3 {
            warnings.append("未找到表头行，已按第 1 行解析，列顺序可能错位")
        } else if bestHits < 6 {
            warnings.append("表头仅命中 \(bestHits)/\(coreNames.count) 个核心列名，请核对列顺序")
        } else {
            let expectNames = coreNames
            var wrongCols: [String] = []
            // 用解析后的列位核对，而不是硬比位置：表格插过列也能正确对齐
            for i in 0..<expectNames.count {
                let j = map[i]
                if j < 0 || j >= headers.count || !headers[j].contains(expectNames[i]) {
                    wrongCols.append(String(i + 1))
                }
            }
            if wrongCols.count >= 2 {
                warnings.append("第 \(wrongCols.joined(separator: "、")) 列与模板列名不一致，请核对数据是否错位")
            }
        }
        var records: [Record] = []
        var skipped = 0
        var seq = 0

        for raw in dataRows {
            let src = raw.map { clean($0) }
            // 按映射取列：取不到的位置留空，天然免疫缺列 / 多列
            var r: [String] = []
            r.reserveCapacity(expectedHeaders.count)
            for c in map { r.append(c >= 0 && c < src.count ? src[c] : "") }

            // 只有这两列可能是 Excel 日期序列号；表头可信时再要求它确实是日期列，
            // 避免同位置混入的普通数字（如 30000）被当成 1900 系统序列号。
            let trustHeader = bestHits >= 6
            if !trustHeader || isDateColumn(headers, map[6]) { r[6] = asDate(r[6]) }
            if !trustHeader || isDateColumn(headers, map[35]) { r[35] = asDate(r[35]) }

            if r.allSatisfy({ $0.isEmpty }) { continue }
            // 没有姓名的行（含只有序号/柜子的空壳行）直接不导入
            if r[1].isEmpty {
                skipped += 1
                continue
            }

            if r[0].isEmpty {
                seq += 1
                r[0] = String(seq)
            } else if let v = intValue(r[0]) {
                seq = v
            }

            let docs = Array(r[8...33])
            records.append(Record(
                id: records.count,
                seq: r[0], name: r[1], region: r[2], agent: r[3], regionHead: r[4],
                stockStatus: r[5], intakeDate: r[6], fileStatus: r[7],
                docs: docs, cabinet: r[34], settleDate: r[35],
                hasSlash: asBool(r[36]), missingFlag: asBool(r[37]),
                contractNo: r[38]
            ))
        }

        if records.isEmpty { warnings.append("未解析出任何记录，请确认表格结构") }
        if skipped > 0 { warnings.append("跳过 \(skipped) 行无效数据") }
        let found = Set(headers.map(norm))
        if !found.contains("姓名") { warnings.append("未找到「姓名」列，可能选错了工作表") }

        return Result(records: records, headers: headers, sheetName: sheet.name,
                      skipped: skipped, warnings: warnings)
    }

    private static func clean(_ v: String) -> String {
        let s = v.trimmingCharacters(in: padChars)
        if bad.contains(s) { return "" }
        return s.replacingOccurrences(of: "\n", with: " ")
    }

    /// 表头归一化：全半角括号/引号/斜杠统一 + 去掉「（3份）」这类份数后缀 + 去空白 + 小写。
    ///
    /// 源表用的是全称（`借据（3份）`、`关于人行征信的说明函`），模板用的是简称（`借据`、`征信说明函`）。
    /// 不归一化的话 39 列里只有十几个能精确命中，其余全靠位置位移兜底——一插列就静默错位。
    private static func norm(_ s: String) -> String {
        var t = s.trimmingCharacters(in: padChars)
        for (a, b) in [("（", "("), ("）", ")"), ("“", "\""), ("”", "\""),
                       ("＂", "\""), ("／", "/"), ("　", " ")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        t = t.replacingOccurrences(of: #"\(\s*[0-9０-９一二三四五六七八九十]+\s*份\s*\)"#,
                                   with: "", options: .regularExpression)
        return t.trimmingCharacters(in: padChars).lowercased()
    }

    /// 列位解析：归一化后精确认领 → 包含认领 → 剩余按位置回填。
    /// 返回每个期望列在源行中的下标（-1 = 该列在表中不存在）。
    private static func resolveColumns(_ headers: [String]) -> [Int] {
        let low = headers.map(norm)
        let want = expectedHeaders.map(norm)
        var map = [Int](repeating: -1, count: want.count)
        var claimed = [Bool](repeating: false, count: low.count)

        // 1) 精确认领
        for i in 0..<want.count {
            guard let j = low.firstIndex(of: want[i]) else { continue }
            map[i] = j
            claimed[j] = true
        }

        // 2) 别名认领：模板简称与源表列名差得较远、归一化和包含都救不了的那几列
        for i in 0..<want.count where map[i] < 0 {
            guard let aliases = headerAliases[want[i]] else { continue }
            let keys = aliases.map(norm)
            var hit = -1
            for k in keys {
                if let j = low.firstIndex(of: k), !claimed[j] {
                    hit = j
                    break
                }
            }
            if hit < 0 {
                // 退一步：源表可能在别名前后又加了字
                for k in keys {
                    if let j = (0..<low.count).first(where: { !claimed[$0] && low[$0].contains(k) }) {
                        hit = j
                        break
                    }
                }
            }
            if hit >= 0 {
                map[i] = hit
                claimed[hit] = true
            }
        }

        // 3) 包含认领：源表常带前缀/后缀（`关于人行征信的说明函` ↔ `征信说明函`）。
        //    只在尚未占用的列里挑，且挑最短的那个，避免「承诺书」抢走「承诺书（海印）」。
        for i in 0..<want.count where map[i] < 0 {
            let key = want[i]
            guard key.count >= 2 else { continue }
            var pick = -1
            var pickLen = Int.max
            for j in 0..<low.count where !claimed[j] && low[j].contains(key) {
                if low[j].count < pickLen {
                    pickLen = low[j].count
                    pick = j
                }
            }
            if pick >= 0 {
                map[i] = pick
                claimed[pick] = true
            }
        }

        // 4) 剩下的按位置回填
        var free: [Int] = []
        for j in 0..<low.count where !claimed[j] { free.append(j) }
        var need: [Int] = []
        for i in 0..<map.count where map[i] < 0 { need.append(i) }
        if need.isEmpty { return map }
        if free.count >= need.count {
            // 在剩余列里挑一个整体位移，使配对的最大偏差最小 ——
            // 表里多插一列（插在哪都行）会被自动跳过，而不是把后面全部错位。
            var bestOffset = 0
            var bestMax = Int.max
            var bestSum = Int.max
            for off in 0...(free.count - need.count) {
                var mx = 0
                var sum = 0
                for (k, i) in need.enumerated() {
                    let d = abs(free[off + k] - i)
                    if d > mx { mx = d }
                    sum += d
                }
                if mx < bestMax || (mx == bestMax && sum < bestSum) {
                    bestMax = mx
                    bestSum = sum
                    bestOffset = off
                }
            }
            for (k, i) in need.enumerated() { map[i] = free[bestOffset + k] }
        } else {
            // 表里列比模板少：能按位置对上的按位置，其余留空
            for i in need where i < low.count && !claimed[i] { map[i] = i }
        }
        return map
    }

    /// 这个表头能不能被认为就是某个期望列（用来识别「位置兜底兜错了」）。
    /// 空表头视为可以——没写名字的列按位置对上还算合理。
    private static func accepts(_ header: String, _ expected: String) -> Bool {
        let h = norm(header)
        if h.isEmpty { return true }
        let names = [expected] + (headerAliases[norm(expected)] ?? [])
        return names.contains { n in
            let k = norm(n)
            return !k.isEmpty && (h == k || h.contains(k))
        }
    }

    /// 日期列：表头缺失 / 该列不存在（i < 0）时一律按「可能是日期」处理。
    /// i 为 -1 表示该列在表中不存在，必须在这里挡住，否则 headers[-1] 直接越界崩溃。
    private static func isDateColumn(_ headers: [String], _ i: Int) -> Bool {
        guard i >= 0, i < headers.count else { return true }
        let h = headers[i]
        return h.isEmpty || h.contains("时间") || h.contains("日期")
    }

    /// 序号/整数列：`"12"`、`"12.0"`、`"12 "` 都要能认
    private static func intValue(_ v: String) -> Int? {
        if let i = Int(v) { return i }
        if let d = Double(v), d.isFinite, d > -1e12, d < 1e12 { return Int(d) }
        return nil
    }

    private static func asDate(_ v: String) -> String {
        let s = v.trimmingCharacters(in: padChars)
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
        switch v.trimmingCharacters(in: padChars).lowercased() {
        case "1", "true", "是", "yes": return "是"
        default: return ""
        }
    }
}
