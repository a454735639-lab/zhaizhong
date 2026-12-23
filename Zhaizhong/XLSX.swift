import Foundation

/// 解析 xlsx（zip + xml）为二维字符串表。
enum XLSX {

    struct Sheet {
        let name: String
        let rows: [[String]]
    }

    /// 读取指定工作表；name 为 nil 时取第一个。
    static func read(url: URL, sheet wanted: String?) throws -> Sheet {
        try read(data: try Data(contentsOf: url), sheet: wanted)
    }

    static func read(data: Data, sheet wanted: String?) throws -> Sheet {
        let zip = try ZipReader(data: data)

        let shared = try sharedStrings(zip)
        let sheets = try workbookSheets(zip)

        let target: (name: String, path: String)
        if let w = wanted, let hit = sheets.first(where: { $0.name == w }) {
            target = hit
        } else if let hit = sheets.first(where: { $0.name.contains("已登记") }) {
            target = hit
        } else if let first = sheets.first {
            target = first
        } else {
            throw ZipError.notArchive
        }

        let xml = try zip.data(for: target.path)
        let rows = try parseSheet(xml, shared: shared)
        return Sheet(name: target.name, rows: rows)
    }

    static func sheetNames(data: Data) throws -> [String] {
        try workbookSheets(try ZipReader(data: data)).map(\.name)
    }

    // MARK: - workbook

    private static func workbookSheets(_ zip: ZipReader) throws -> [(name: String, path: String)] {
        let wb = try zip.data(for: "xl/workbook.xml")
        let rels = try zip.data(for: "xl/_rels/workbook.xml.rels")

        var ridToTarget: [String: String] = [:]
        let relParser = RelsParser { id, target in ridToTarget[id] = target }
        relParser.parse(rels)

        var out: [(String, String)] = []
        let wbParser = WorkbookParser { name, rid in
            guard let t = ridToTarget[rid] else { return }
            let path = t.hasPrefix("/") ? String(t.dropFirst()) : "xl/" + t
            out.append((name, path))
        }
        wbParser.parse(wb)
        return out
    }

    private static func sharedStrings(_ zip: ZipReader) throws -> [String] {
        guard zip.names.contains("xl/sharedStrings.xml") else { return [] }
        let p = SharedStringsParser()
        p.parse(try zip.data(for: "xl/sharedStrings.xml"))
        return p.items
    }

    // MARK: - 单元格表

    private static func parseSheet(_ xml: Data, shared: [String]) throws -> [[String]] {
        let p = SheetParser(shared: shared)
        p.parse(xml)
        return p.rows
    }

    // MARK: - 工具

    /// "AB12" -> 27（0 基列号）
    static func columnIndex(_ ref: String) -> Int {
        var n = 0
        for ch in ref.unicodeScalars {
            let v = ch.value
            if v >= 65, v <= 90 {
                n = n * 26 + Int(v - 64)
            } else if v >= 97, v <= 122 {
                n = n * 26 + Int(v - 96)
            } else {
                break
            }
            // ref 来自文件内容，属不可信输入：不设上限时 n*26 会溢出崩溃，
            // 或让下游的补列循环追加上亿个空串（xlsx 最大列是 XFD = 16384）。
            if n > 16_383 { return 16_383 }
        }
        return min(max(0, n - 1), 16_383)
    }

    /// Excel 序列号 -> yyyy-MM-dd（1900 系统，含闰年 bug 偏移）
    static func dateString(serial: Double) -> String? {
        guard serial > 1, serial < 2958466 else { return nil }
        var days = Int(serial.rounded(.down))
        if days > 59 { days -= 1 }  // Excel 把 1900 当闰年
        let epoch = DateComponents(year: 1899, month: 12, day: 31)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let base = cal.date(from: epoch),
              let d = cal.date(byAdding: .day, value: days, to: base) else { return nil }
        return dayFormatter.string(from: d)
    }

    // 导入时每行最多调 2 次，复用同一个 formatter（原来每次新建）
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

// MARK: - XML 解析器

private final class RelsParser: NSObject, XMLParserDelegate {
    private let onRel: (String, String) -> Void
    init(onRel: @escaping (String, String) -> Void) { self.onRel = onRel }

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?,
                qualifiedName q: String?, attributes a: [String: String]) {
        guard e == "Relationship", let id = a["Id"], let t = a["Target"] else { return }
        onRel(id, t)
    }
}

private final class WorkbookParser: NSObject, XMLParserDelegate {
    private let onSheet: (String, String) -> Void
    init(onSheet: @escaping (String, String) -> Void) { self.onSheet = onSheet }

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?,
                qualifiedName q: String?, attributes a: [String: String]) {
        guard e == "sheet", let name = a["name"] else { return }
        let rid = a["r:id"] ?? a["id"] ?? ""
        onSheet(name, rid)
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var items: [String] = []
    private var cur = ""
    private var inT = false

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?,
                qualifiedName q: String?, attributes a: [String: String]) {
        if e == "si" { cur = "" }
        if e == "t" { inT = true }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) {
        if inT { cur += s }
    }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?,
                qualifiedName q: String?) {
        if e == "t" { inT = false }
        if e == "si" { items.append(cur) }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    var rows: [[String]] = []
    private let shared: [String]
    private var row: [String] = []
    private var rowIndex = 0
    private var col = -1
    private var cellType = ""
    private var text = ""
    private var cellText = ""
    private var sawValue = false

    init(shared: [String]) { self.shared = shared }

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.shouldProcessNamespaces = false
        p.parse()
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?,
                qualifiedName q: String?, attributes a: [String: String]) {
        switch e {
        case "row":
            row = []
            rowIndex = Int(a["r"] ?? "") ?? (rowIndex + 1)
            // col 必须每行归零：Excel 总会写 r="A1"，但 LibreOffice / 手写 XML 的单元格
            // 可能省略 r，此时靠 col += 1 递推。不归零会让上一行的末列把下一行整体右移。
            col = -1
        case "c":
            if let ref = a["r"] { col = XLSX.columnIndex(ref) } else { col += 1 }
            cellType = a["t"] ?? ""
            text = ""
            cellText = ""
            sawValue = false
        case "v", "t":
            text = ""
        default:
            break
        }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) {
        text += s
    }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?,
                qualifiedName q: String?) {
        switch e {
        case "v":
            cellText += text
            sawValue = true
        case "t":
            if cellType == "inlineStr" || cellType == "str" {
                cellText += text
                sawValue = true
            }
        case "c":
            var value = ""
            if sawValue {
                switch cellType {
                case "s":
                    let i = Int(cellText.trimmingCharacters(in: .whitespaces)) ?? -1
                    value = (i >= 0 && i < shared.count) ? shared[i] : ""
                default:
                    value = cellText.trimmingCharacters(in: .whitespaces)
                }
            }
            if col < 0 { col = 0 }
            while row.count <= col { row.append("") }
            row[col] = value
        case "row":
            rows.append(row)
            row = []
        default:
            break
        }
    }
}
