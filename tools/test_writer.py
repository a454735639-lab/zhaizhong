#!/usr/bin/env python3
"""验证 XLSXWriter 生成的 XML/zip 结构正确：openpyxl 能读回、列数与内容无损。

镜像 XLSXWriter.swift 的 XML 片段与 zip 布局，并对 store(0) / deflate(8) 两种
压缩方式各跑一遍 —— Swift 侧现在优先 deflate，只有往返校验通过才采用，
这里用 Python 的 zipfile 验证「同样的结构套上 method 8 依然能被 Excel 生态读懂」。

用法： python3 tools/test_writer.py
"""
import io
import sys
import zipfile

import openpyxl

COLS = 39
SPECIAL = 'A&B <C> "D" \'E\''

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
            '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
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


def build(headers, rows, method=zipfile.ZIP_STORED, sheet_name='已登记名单（总表）'):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w', method) as z:
        z.writestr('[Content_Types].xml', CONTENT_TYPES)
        z.writestr('_rels/.rels', ROOT_RELS)
        z.writestr('xl/workbook.xml', workbook(sheet_name))
        z.writestr('xl/_rels/workbook.xml.rels', WORKBOOK_RELS)
        z.writestr('xl/styles.xml', STYLES)
        z.writestr('xl/worksheets/sheet1.xml', sheet_xml(headers, rows))
    return buf.getvalue()


def sample():
    """造一份 39 列 × 300 行的假数据（结构对得上真实导出）。"""
    headers = [f'列{i}' for i in range(COLS)]
    headers[0], headers[1] = '序号', '姓名'
    rows = []
    for i in range(300):
        r = [''] * COLS
        r[0] = str(i + 1)
        r[1] = '张三' if i % 7 else SPECIAL
        r[2] = '广州%d区' % (i % 20)
        r[8] = '已归档'
        r[38] = 'HT-%06d' % i
        rows.append(r)
    return headers, rows


FAILED = 0


def run(tag, method):
    global FAILED
    headers, rows = sample()
    data = build(headers, rows, method)
    path = '/tmp/zhaizhong_test.xlsx'
    with open(path, 'wb') as f:
        f.write(data)
    try:
        wb = openpyxl.load_workbook(path)
        ws = wb.active
        assert ws.title == '已登记名单（总表）', ws.title
        assert ws.max_row == len(rows) + 1, ws.max_row
        assert ws.max_column == COLS, ws.max_column
        hdr = [c.value for c in ws[1]]
        assert hdr[0] == '序号' and hdr[1] == '姓名', hdr[:2]
        first = [c.value for c in ws[2]]
        assert first[1] == SPECIAL, repr(first[1])
        assert first[38] == rows[0][38], first[38]
        print(f"✓ {tag}：可被 openpyxl 读回，{ws.max_row - 1} 行 × {ws.max_column} 列，"
              f"{len(data) / 1024:.0f} KB，转义往返 OK")
    except Exception as e:                                  # noqa: BLE001
        FAILED += 1
        print(f"✗ {tag}：{type(e).__name__}: {e}")
    return len(data)


if __name__ == '__main__':
    a = run('store(0)  未压缩', zipfile.ZIP_STORED)
    b = run('deflate(8) 压缩', zipfile.ZIP_DEFLATED)
    if b > 0:
        print(f"   压缩后体积 {b / a:.1%}（Swift 侧对 XML 的压缩比通常更低）")
    print("==== 总判定:", "全部通过 ✓" if FAILED == 0 else f"{FAILED} 个失败 ✗", "====")
    sys.exit(1 if FAILED else 0)
