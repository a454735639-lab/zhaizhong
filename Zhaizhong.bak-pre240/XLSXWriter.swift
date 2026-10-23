import Foundation

/// 生成 xlsx（store 压缩，inline string），Excel / Numbers / WPS 均可打开。
enum XLSXWriter {

    static func build(sheetName: String, headers: [String], rows: [[String]]) -> Data {
        var z = ZipWriter()
        z.add("[Content_Types].xml", contentTypes)
        z.add("_rels/.rels", rootRels)
        z.add("xl/workbook.xml", workbook(sheetName))
        z.add("xl/_rels/workbook.xml.rels", workbookRels)
        z.add("xl/styles.xml", styles)
        z.add("xl/worksheets/sheet1.xml", sheet(headers: headers, rows: rows))
        return z.finish()
    }

    private static func esc(_ s: String) -> String {
        var o = ""
        o.reserveCapacity(s.count + 8)
        for ch in s {
            switch ch {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "\"": o += "&quot;"
            case "'": o += "&apos;"
            default:
                if let v = ch.unicodeScalars.first?.value, v < 0x20, ch != "\n", ch != "\t" {
                    continue
                }
                o.append(ch)
            }
        }
        return o
    }

    private static func colName(_ i: Int) -> String {
        var n = i + 1
        var s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(UInt8(65 + r))) + s
            n = (n - 1) / 26
        }
        return s
    }

    private static func sheet(headers: [String], rows: [[String]]) -> String {
        var parts: [String] = []
        parts.reserveCapacity(rows.count + 2)
        parts.append("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>")

        func rowXML(_ vals: [String], _ idx: Int, bold: Bool) -> String {
            let style = bold ? " s=\"1\"" : ""
            var s = "<row r=\"\(idx)\">"
            for (c, v) in vals.enumerated() where !v.isEmpty {
                s += "<c r=\"\(colName(c))\(idx)\"\(style) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(v))</t></is></c>"
            }
            return s + "</row>"
        }

        parts.append(rowXML(headers, 1, bold: true))
        for (i, row) in rows.enumerated() {
            parts.append(rowXML(row, i + 2, bold: false))
        }
        parts.append("</sheetData></worksheet>")
        return parts.joined()
    }

    private static let contentTypes = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>
    """

    private static let rootRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
    """

    private static func workbook(_ name: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="\(esc(name))" sheetId="1" r:id="rId1"/></sheets></workbook>
        """
    }

    private static let workbookRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>
    """

    private static let styles = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
    """
}
