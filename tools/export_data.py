#!/usr/bin/env python3
"""把「已登记名单（总表）」导出成 App 用的 records.json。
用法: python3 export_data.py <xlsx路径> <输出json路径>
"""
import json
import re
import sys

import openpyxl

SHEET = '已登记名单（总表）'

HEADERS = [
    '序号', '姓名', '区域', '按揭员', '区域总', '在库状态', '进件时间', '档案状态',
    '借据（3份）', '借款合同（3份）', '本次贷款费用明细表（1份）', '养护须知（1份）',
    '授权付款委托书（4份）', '委托担保协议书（2份）',
    '贷款人对贷款用途与还款方式及责任须知（4份）', '服务合同（2份）',
    '居间服务协议（2份）', '意向协议书（1份）', '授权声明（1份）', '承诺书',
    '贷款知悉函', '客户须知函', '贷款申请书', '关于人行征信的说明函',
    '承诺书（海印）', '债权转让通知', '担保合同', '保证担保书', '定金协议',
    '债权转让协议', '准入申请表', '告知书', '保证书', '借款协议',
    '柜子编号', '结清日期', '是否含有"/"', '缺件标记',
]

DATE_RE = re.compile(r'^(\d{4})-(\d{2})-(\d{2})[ T]00:00:00(\.0+)?$')
BAD = {'#N/A', '#VALUE!', '#REF!', '#DIV/0!', 'None', 'null'}


def clean(v):
    if v is None:
        return ''
    if isinstance(v, bool):
        return '是' if v else ''
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    s = str(v).strip()
    if s in BAD:
        return ''
    m = DATE_RE.match(s)
    if m:
        return '%s-%s-%s' % m.group(1, 2, 3)
    return s.replace('\n', ' ').strip()


def main(src, dst):
    wb = openpyxl.load_workbook(src, read_only=True, data_only=True)
    if SHEET not in wb.sheetnames:
        sys.exit('sheet not found: %s' % SHEET)
    ws = wb[SHEET]
    rows = []
    for raw in ws.iter_rows(min_row=3, values_only=True):
        r = [clean(x) for x in raw]
        while len(r) < len(HEADERS):
            r.append('')
        r = r[:len(HEADERS)]
        if not r[1] and not any(r):
            continue
        rows.append(r)

    # 序号空缺的补上
    seq = 0
    for r in rows:
        if r[0]:
            try:
                seq = int(float(r[0]))
            except ValueError:
                pass
        else:
            seq += 1
            r[0] = str(seq)

    payload = {
        'generatedAt': __import__('datetime').datetime.now().strftime('%Y-%m-%d %H:%M'),
        'source': src.split('/')[-1],
        'sheet': SHEET,
        'headers': HEADERS,
        'rows': rows,
    }
    with open(dst, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, separators=(',', ':'))
    print('rows=%d cols=%d' % (len(rows), len(HEADERS)))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
