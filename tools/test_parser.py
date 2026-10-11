#!/usr/bin/env python3
"""把 ImportParser.swift 的逻辑逐行移植到 Python，用真表验证解析结果。
目的是确认：表头定位、日期序列号转换、布尔列归一、跳过行统计、记录条数。"""
import zipfile, re, sys
import xml.etree.ElementTree as ET

NS = '{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'
XLSX = '/var/minis/attachments/uploads/债重组客户签约汇总- 冬梅10.10.xlsx'

BAD = {'#N/A', '#VALUE!', '#REF!', '#DIV/0!', '#NAME?', 'None', 'null'}


def col_index(ref):
    n = 0
    for ch in ref:
        v = ord(ch)
        if 65 <= v <= 90:
            n = n * 26 + (v - 64)
        elif 97 <= v <= 122:
            n = n * 26 + (v - 96)
        else:
            break
    return max(0, n - 1)


def date_string(serial):
    import datetime
    if not (1 < serial < 2958466):
        return None
    days = int(serial)
    if days > 59:
        days -= 1
    return (datetime.date(1899, 12, 31) + datetime.timedelta(days=days)).isoformat()


def clean(v):
    s = (v or '').strip()
    if s in BAD:
        return ''
    return s.replace('\n', ' ')


def as_date(v):
    s = (v or '').strip()
    if not s:
        return ''
    try:
        d = float(s)
        if 20000 < d < 60000:
            return date_string(d) or s
    except ValueError:
        pass
    if ' ' in s and len(s) > 10 and (s.startswith('20') or s.startswith('19')):
        return s.split(' ')[0]
    return s


def as_bool(v):
    return '是' if (v or '').strip().lower() in ('1', 'true', '是', 'yes') else ''


def read_sheet(path, wanted=None):
    z = zipfile.ZipFile(path)
    shared = []
    if 'xl/sharedStrings.xml' in z.namelist():
        root = ET.fromstring(z.read('xl/sharedStrings.xml'))
        for si in root.findall(f'{NS}si'):
            shared.append(''.join(t.text or '' for t in si.iter(f'{NS}t')))

    wb = ET.fromstring(z.read('xl/workbook.xml'))
    rels = ET.fromstring(z.read('xl/_rels/workbook.xml.rels'))
    rid = {r.get('Id'): r.get('Target') for r in rels}
    sheets = []
    for sh in wb.iter(f'{NS}sheet'):
        name = sh.get('name')
        r = sh.get('{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id')
        t = rid.get(r, '')
        p = t[1:] if t.startswith('/') else 'xl/' + t
        sheets.append((name, p))

    target = None
    if wanted:
        target = next((s for s in sheets if s[0] == wanted), None)
    if target is None:
        target = next((s for s in sheets if '已登记' in s[0]), None)
    if target is None:
        target = sheets[0]

    root = ET.fromstring(z.read(target[1]))
    rows = []
    for row in root.iter(f'{NS}row'):
        cells = {}
        for c in row.findall(f'{NS}c'):
            col = col_index(c.get('r') or 'A1')
            t = c.get('t') or ''
            v = c.find(f'{NS}v')
            if v is not None and v.text is not None:
                if t == 's':
                    i = int(v.text.strip())
                    val = shared[i] if 0 <= i < len(shared) else ''
                else:
                    val = v.text.strip()
            else:
                is_el = c.find(f'{NS}is')
                if is_el is not None:
                    val = ''.join(x.text or '' for x in is_el.iter(f'{NS}t'))
                else:
                    val = ''
            cells[col] = val
        width = (max(cells) + 1) if cells else 0
        rows.append([cells.get(i, '') for i in range(width)])
    return target[0], rows


def parse(path):
    sheet_name, rows = read_sheet(path, None)
    header_row = -1
    for i, r in enumerate(rows[:10]):
        if any('姓名' in x for x in r):
            header_row = i
            break
    if header_row < 0:
        header_row = 0
    headers = [x.strip() for x in rows[header_row]]
    data_rows = rows[header_row + 1:]

    records, skipped, seq = [], 0, 0
    for raw in data_rows:
        r = [clean(x) for x in raw]
        r += [''] * (38 - len(r))
        r = r[:38]
        r[6] = as_date(r[6])
        r[35] = as_date(r[35])
        if all(x == '' for x in r):
            continue
        if r[1] == '' and r[2] == '' and r[5] == '':
            skipped += 1
            continue
        if r[0] == '':
            seq += 1
            r[0] = str(seq)
        else:
            try:
                seq = int(r[0])
            except ValueError:
                pass
        records.append(dict(seq=r[0], name=r[1], region=r[2], agent=r[3],
                            status=r[5], intake=r[6], docs=r[8:34],
                            cabinet=r[34], settle=r[35],
                            slash=as_bool(r[36]), missing=as_bool(r[37])))
    return sheet_name, headers, records, skipped


if __name__ == '__main__':
    name, headers, recs, skipped = parse(XLSX)
    print('sheet:', name)
    print('header[0:4]:', headers[:4])
    print('records:', len(recs), 'skipped:', skipped)
    print('named:', sum(1 for r in recs if r['name']))
    print('sample0:', {k: v for k, v in recs[0].items() if k != 'docs'})
    print('intake非空:', sum(1 for r in recs if r['intake']))
    print('settle非空:', sum(1 for r in recs if r['settle']))
    print('slash是:', sum(1 for r in recs if r['slash'] == '是'))
    print('missing是:', sum(1 for r in recs if r['missing'] == '是'))
    print('docs长度集合:', {len(r['docs']) for r in recs})
    print('空姓名条数:', sum(1 for r in recs if not r['name']))
    assert len(recs) == 2696, len(recs)
    assert all(len(r['docs']) == 26 for r in recs)
    print('ASSERT OK: 2696 records, 26 docs each')
