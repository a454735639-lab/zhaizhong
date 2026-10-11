#!/usr/bin/env python3
"""验证 XLSXWriter 生成的 XML/zip 结构能被 openpyxl 读取。
直接复刻 XLSXWriter.swift 里的 XML 片段 + store-only zip 布局。"""
import zipfile, io, re, sys
import openpyxl

esc = lambda s: (s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
                  .replace('"', '&quot;').replace("'", '&apos;'))

def col_name(i):
    n, s = i + 1, ''
    while n > 0:
        r = (n - 1) % 26
        s = chr(65 + r) + s
        n = (n - 1) // 26
    return s

CONTENT_TYPES = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>'''

ROOT_RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''

WORKBOOK_RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'''

STYLES = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'''

def workbook(name):
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            f'<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            f'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            f'<sheets><sheet name="{esc(name)}" sheetId="1" r:id="rId1"/></sheets></workbook>')

def sheet_xml(headers, rows):
    parts = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
             '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>']
    def row_xml(vals, idx, bold):
        style = ' s="1"' if bold else ''
        s = f'<row r="{idx}">'
        for c, v in enumerate(vals):
            if not v:
                continue
            s += (f'<c r="{col_name(c)}{idx}"{style} t="inlineStr">'
                  f'<is><t xml:space="preserve">{esc(v)}</t></is></c>')
        return s + '</row>'
    parts.append(row_xml(headers, 1, True))
    for i, row in enumerate(rows):
        parts.append(row_xml(row, i + 2, False))
    parts.append('</sheetData></worksheet>')
    return ''.join(parts)

def build(headers, rows, sheet_name='已登记名单（总表）'):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w', zipfile.ZIP_STORED) as z:
        z.writestr('[Content_Types].xml', CONTENT_TYPES)
        z.writestr('_rels/.rels', ROOT_RELS)
        z.writestr('xl/workbook.xml', workbook(sheet_name))
        z.writestr('xl/_rels/workbook.xml.rels', WORKBOOK_RELS)
        z.writestr('xl/styles.xml', STYLES)
        z.writestr('xl/worksheets/sheet1.xml', sheet_xml(headers, rows))
    return buf.getvalue()

if __name__ == '__main__':
    import json
    d = json.load(open('/var/minis/workspace/zhaizhong/Zhaizhong/Resources/records.json'))
    headers = d['headers']
    rows = d['rows'][:500]
    data = build(headers, rows)
    open('/tmp/out.xlsx', 'wb').write(data)
    wb = openpyxl.load_workbook('/tmp/out.xlsx')
    ws = wb.active
    print('sheet name:', ws.title)
    print('dims:', ws.max_row, ws.max_column)
    assert ws.max_row == len(rows) + 1, ws.max_row
    assert ws.max_column == 38, ws.max_column
    hdr = [c.value for c in ws[1]]
    assert hdr[0] == '序号' and hdr[1] == '姓名', hdr[:3]
    first = [c.value for c in ws[2]]
    assert first[1] == rows[0][1], (first[1], rows[0][1])
    # 抽查中文/特殊字符往返
    assert first[2] == rows[0][2]
    print('roundtrip OK, sample:', first[:4])
    print('xlsx bytes:', len(data))
