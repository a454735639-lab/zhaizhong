#!/usr/bin/env python3
"""2.4.0：列表行新增「合同编号」一行；导入列位改为按列名解析。

设计要点：合同编号这列表里现在没有，用户打算以后加。
若按位置读，插入位置在哪都会让后面所有列错位 —— 所以改成
「按列名精确认领 + 剩余列按原顺序回填」，插列照样对齐。
"""
import re, pathlib, sys

ROOT = pathlib.Path("/var/minis/workspace/zhaizhong/Zhaizhong")
EDITS = []


def E(f, old, new):
    EDITS.append((f, old, new))


# ============ Models.swift ============
E("Models.swift",
  "    let fileStatus: String     // 档案状态\n",
  "    let fileStatus: String     // 档案状态\n"
  "    let contractNo: String     // 合同编号（表中若无该列则为空）\n")

E("Models.swift",
  "    let line2: String\n    let line3: String\n",
  "    let line2: String\n    let line3: String\n    let lineContract: String\n")

E("Models.swift",
  "         settleDate: String, hasSlash: String, missingFlag: String) {",
  "         settleDate: String, hasSlash: String, missingFlag: String,\n"
  "         contractNo: String = \"\") {")

E("Models.swift",
  "        self.missingFlag = missingFlag\n",
  "        self.missingFlag = missingFlag\n        self.contractNo = contractNo\n")

E("Models.swift",
  "        self.line3 = p3.joined(separator: \" · \")\n    }",
  "        self.line3 = p3.joined(separator: \" · \")\n"
  "        self.lineContract = contractNo.isEmpty ? \"\" : \"合同编号 \\(contractNo)\"\n    }")

E("Models.swift",
  "            + docs + [cabinet, settleDate, hasSlash, missingFlag]",
  "            + docs + [cabinet, settleDate, hasSlash, missingFlag, contractNo]")

E("Models.swift",
  "                settleDate: at(35), hasSlash: at(36), missingFlag: at(37)\n            ))",
  "                settleDate: at(35), hasSlash: at(36), missingFlag: at(37),\n"
  "                contractNo: at(38)\n            ))")

# ============ ImportParser.swift ============
E("ImportParser.swift",
  "        \"柜子编号\", \"结清日期\", \"是否含有“/”\", \"缺件标记\",\n",
  "        \"柜子编号\", \"结清日期\", \"是否含有“/”\", \"缺件标记\",\n"
  "        \"合同编号\",\n")

E("ImportParser.swift",
  "        var warnings: [String] = []\n",
  "        var warnings: [String] = []\n\n"
  "        // 列位映射：先按列名精确认领，剩下的按原顺序回填。\n"
  "        // 表里插入新列（例如「合同编号」）时不会让后面的列整体错位。\n"
  "        let map = resolveColumns(headers)\n")

E("ImportParser.swift",
  """            let expectNames = coreNames
            var wrongCols: [String] = []
            for i in 0..<expectNames.count where i < headers.count {
                if !headers[i].contains(expectNames[i]) { wrongCols.append(String(i + 1)) }
            }
""",
  """            let expectNames = coreNames
            var wrongCols: [String] = []
            // 用解析后的列位核对，而不是硬比位置：表格插过列也能正确对齐
            for i in 0..<expectNames.count {
                let j = map[i]
                if j < 0 || j >= headers.count || !headers[j].contains(expectNames[i]) {
                    wrongCols.append(String(i + 1))
                }
            }
""")

E("ImportParser.swift",
  """        for raw in dataRows {
            var r = raw.map { clean($0) }
            while r.count < 38 { r.append("") }
            r = Array(r.prefix(38))

            // 只有这两列可能是 Excel 日期序列号；表头可信时再要求它确实是日期列，
            // 避免同位置混入的普通数字（如 30000）被当成 1900 系统序列号。
            let trustHeader = bestHits >= 6
            if !trustHeader || isDateColumn(headers, 6) { r[6] = asDate(r[6]) }
            if !trustHeader || isDateColumn(headers, 35) { r[35] = asDate(r[35]) }
""",
  """        for raw in dataRows {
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
""")

E("ImportParser.swift",
  """                hasSlash: asBool(r[36]), missingFlag: asBool(r[37])
            ))""",
  """                hasSlash: asBool(r[36]), missingFlag: asBool(r[37]),
                contractNo: r[38]
            ))""")

E("ImportParser.swift",
  "    private static func isDateColumn(_ headers: [String], _ i: Int) -> Bool {",
  """    /// 列位解析：先按列名精确认领，剩下的按原顺序回填。
    /// 返回每个期望列在源行中的下标（-1 = 该列在表中不存在）。
    private static func resolveColumns(_ headers: [String]) -> [Int] {
        let low = headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        var map = [Int](repeating: -1, count: expectedHeaders.count)
        var claimed = [Bool](repeating: false, count: low.count)
        for i in 0..<expectedHeaders.count {
            let key = expectedHeaders[i].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let j = low.firstIndex(of: key) {
                map[i] = j
                claimed[j] = true
            }
        }
        var free: [Int] = []
        for j in 0..<low.count where !claimed[j] { free.append(j) }
        var need: [Int] = []
        for i in 0..<map.count where map[i] < 0 { need.append(i) }
        if free.count == need.count {
            // 数量吻合：剩余列按原顺序一一对应（插过列也能对齐）
            for (k, i) in need.enumerated() { map[i] = free[k] }
        } else {
            // 数量不吻合（多出无关列）：保守回落到按位置对齐
            for i in need where i < low.count && !claimed[i] { map[i] = i }
        }
        return map
    }

    private static func isDateColumn(_ headers: [String], _ i: Int) -> Bool {""")

# ============ Theme.swift（列表行） ============
E("Theme.swift",
  "    private var line2: String { record.line2 }",
  "    private var lineContract: String { record.lineContract }\n"
  "    private var line2: String { record.line2 }")

E("Theme.swift",
  """                        )
                }
                if !line2.isEmpty {""",
  """                        )
                }
                if !lineContract.isEmpty {
                    Text(lineContract).font(.caption2).foregroundStyle(Theme.sub).lineLimit(1)
                }
                if !line2.isEmpty {""")


def main():
    # 先把所有锚点校验一遍，任一不匹配就整体中止
    problems = []
    for f, old, new in EDITS:
        p = ROOT / f
        if not p.exists():
            problems.append(f"{f}: 文件不存在")
            continue
        n = p.read_text(encoding="utf-8").count(old)
        if n != 1:
            problems.append(f"{f}: 锚点出现 {n} 次（应为 1）-> {old.strip().splitlines()[0][:60]}")
    if problems:
        print("锚点校验失败，未做任何修改：")
        for x in problems:
            print("  ✗", x)
        return 1

    touched = set()
    for f, old, new in EDITS:
        p = ROOT / f
        s = p.read_text(encoding="utf-8")
        p.write_text(s.replace(old, new, 1), encoding="utf-8")
        touched.add(f)

    print(f"✓ 全部锚点通过（{len(EDITS)} 处），已应用：{', '.join(sorted(touched))}")

    pl = pathlib.Path("/var/minis/workspace/zhaizhong/project.yml")
    t = pl.read_text(encoding="utf-8")
    t2 = t.replace('MARKETING_VERSION: "2.3.0"', 'MARKETING_VERSION: "2.4.0"')
    t2 = t2.replace('CURRENT_PROJECT_VERSION: "31"', 'CURRENT_PROJECT_VERSION: "32"')
    assert t2 != t and t2.count("2.4.0") == 1 and t2.count('"32"') == 1
    pl.write_text(t2, encoding="utf-8")
    print("✓ 版本 -> 2.4.0 / build 32")
    return 0


sys.exit(main())