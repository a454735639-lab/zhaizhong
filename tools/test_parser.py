#!/usr/bin/env python3
"""ImportParser.parse 的镜像校验：用内存构造的 xlsx 跑「写 → 读 → 解析」全链路。

覆盖：表头不在第 1 行、日期序列号、布尔列、空姓名跳过、序号补号、插列后不错位、
以及「只有核心列的简化表」不再崩（原 isDateColumn(-1) 越界）。

注意：解析逻辑是 Swift 的 Python 镜像（resolveColumns 从 test_resolve 复用），
zip/xml 读取用的是 Python 的 openpyxl，而不是 App 里手写的 ZipReader/XLSX。
所以它能抓算法错误，不能替代真机或 XCTest。

用法： python3 tools/test_parser.py             # 自造数据，离线可跑
      python3 tools/test_parser.py <xlsx路径>  # 再用真实源表跑一遍
"""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import openpyxl                                               # noqa: E402

from test_resolve import EXPECTED, REAL, resolve              # noqa: E402
from test_writer import build                                 # noqa: E402

BAD = {"#N/A", "#VALUE!", "#REF!", "#DIV/0!", "#NAME?", "None", "null"}
PAD = " \t\r\n\u3000"
CORE_NAMES = EXPECTED[:8]
FAILED = 0


def clean(v):
    s = (v or "").strip(PAD)
    if s in BAD:
        return ""
    return s.replace("\n", " ")


def date_string(serial):
    import datetime
    if not (1 < serial < 2958466):
        return None
    days = int(serial)
    if days > 59:
        days -= 1
    return (datetime.date(1899, 12, 31) + datetime.timedelta(days=days)).isoformat()


def as_date(v):
    s = (v or "").strip(PAD)
    if not s:
        return ""
    try:
        d = float(s)
        if 20000 < d < 60000:
            return date_string(d) or s
    except ValueError:
        pass
    if " " in s and len(s) > 10 and (s.startswith("20") or s.startswith("19")):
        return s.split(" ")[0]
    return s


def as_bool(v):
    return "是" if (v or "").strip(PAD).lower() in ("1", "true", "是", "yes") else ""


def int_value(v):
    try:
        return int(v)
    except ValueError:
        pass
    try:
        return int(float(v))
    except ValueError:
        return None


def parse_rows(rows):
    """镜像 ImportParser.parse（不含 zip/xml 读取那一段）。"""
    if not rows:
        return [], [], ["工作表为空"], 0

    header_row, best_hits = -1, 0
    for i, r in enumerate(rows[:50]):
        hits = sum(1 for n in CORE_NAMES if any(n in c for c in r))
        if hits > best_hits:
            best_hits, header_row = hits, i
    if header_row < 0 or best_hits < 3:
        header_row = 0

    headers = [c.strip(PAD) for c in rows[header_row]]
    data_rows = rows[header_row + 1:]
    mp, _ = resolve(headers)

    warnings = []
    missing = [EXPECTED[i] for i, j in enumerate(mp) if j < 0]
    if missing:
        warnings.append(f"表中缺少 {len(missing)} 列：{'、'.join(missing[:6])}")

    def is_date_col(i):
        if i < 0 or i >= len(headers):
            return True
        h = headers[i]
        return not h or "时间" in h or "日期" in h

    trust = best_hits >= 6
    records, skipped, seq = [], 0, 0
    for raw in data_rows:
        src = [clean(c) for c in raw]
        r = [src[c] if 0 <= c < len(src) else "" for c in mp]

        if not trust or is_date_col(mp[6]):
            r[6] = as_date(r[6])
        if not trust or is_date_col(mp[35]):
            r[35] = as_date(r[35])

        if all(x == "" for x in r):
            continue
        if r[1] == "":
            skipped += 1
            continue

        if r[0] == "":
            seq += 1
            r[0] = str(seq)
        else:
            v = int_value(r[0])
            if v is not None:
                seq = v

        records.append(dict(seq=r[0], name=r[1], region=r[2], agent=r[3],
                            status=r[5], intake=r[6], file_status=r[7],
                            docs=r[8:34], cabinet=r[34], settle=r[35],
                            slash=as_bool(r[36]), missing=as_bool(r[37]),
                            contract=r[38]))
    if not records:
        warnings.append("未解析出任何记录")
    return headers, records, warnings, skipped


def read_back(rows):
    """写到临时 xlsx 再读回来（rows 的第一行当「标题行」，第二行才是真表头）。"""
    path = "/tmp/zhaizhong_parse_test.xlsx"
    data = build([""] * len(EXPECTED), rows)
    with open(path, "wb") as f:
        f.write(data)
    ws = openpyxl.load_workbook(path, data_only=True).active
    return [[("" if v is None else str(v)).strip() for v in row]
            for row in ws.iter_rows(values_only=True)]


def ok(tag, cond, extra=""):
    global FAILED
    if not cond:
        FAILED += 1
    print(f"{'✓' if cond else '✗'} {tag}" + (f"  {extra}" if extra else ""))


def make_data(n=25):
    """造 n 行真实布局的数据（39 列，全称表头）。"""
    data = []
    for i in range(n):
        r = [""] * len(EXPECTED)
        r[0] = "" if i % 5 == 0 else str(100 + i)          # 每 5 行留空序号，测补号
        r[1] = "客户%02d" % i
        r[2] = "区域%d" % (i % 3)
        r[3] = "按揭员%d" % (i % 4)
        r[4] = "区域总%d" % (i % 2)
        r[5] = ["在库", "已结清", "贷后"][i % 3]
        r[6] = "45000" if i % 2 == 0 else "2024-05-06"     # 一半是 Excel 序列号
        r[7] = "正常"
        for k in range(8, 34):
            r[k] = "已归档" if (i + k) % 3 else ""
        r[20] = "漏签" if i % 4 == 0 else "已归档"
        r[34] = "C%02d" % (i % 5)
        r[36] = "是" if i % 3 == 0 else ""
        r[38] = "HT%04d" % i
        data.append(r)
    return data


def main():
    print(f"模板列数 = {len(EXPECTED)}，源表表头样例 {len(REAL)} 列\n")

    # ---- 场景 A：真实布局，标题行占第 1 行、表头在第 2 行 ----
    data = make_data(25)
    data.insert(3, [""] * len(EXPECTED))                             # 整行全空
    data.insert(5, ["9"] + [""] * (len(EXPECTED) - 1))               # 只有序号、没有姓名
    rows = read_back([REAL] + data)
    headers, recs, warns, skipped = parse_rows(rows)
    ok("表头自动定位到第 2 行", headers[:2] == ["序号", "姓名"], str(headers[:2]))
    ok("记录条数 = 有效数据行", len(recs) == 25, f"实际 {len(recs)}")
    ok("空壳行被跳过", skipped == 1, f"skipped={skipped}")
    ok("日期序列号被转换", re.fullmatch(r"\d{4}-\d{2}-\d{2}", recs[0]["intake"] or "") is not None,
       recs[0]["intake"])
    ok("文本日期原样保留", recs[1]["intake"] == "2024-05-06", recs[1]["intake"])
    ok("空序号被补号", recs[0]["seq"] != "", f"seq={recs[0]['seq']}")
    ok("布尔列归一", all(r["slash"] in ("是", "") for r in recs))
    ok("合同编号取到", recs[0]["contract"] == "HT0000", recs[0]["contract"])
    ok("材料 26 项", all(len(r["docs"]) == 26 for r in recs))
    ok("姓名/区域未被列位带歪", recs[0]["name"] == "客户00" and recs[0]["region"] == "区域0")
    ok("无「缺列」告警", not any("缺少" in w for w in warns), "；".join(warns[:2]))

    # ---- 场景 B：合同编号插在第 3 列 ----
    real2 = REAL[:2] + ["合同编号"] + REAL[2:]
    d2 = []
    for r in make_data(5):
        rr = [""] * len(EXPECTED)
        rr[0], rr[1], rr[2] = r[0], r[1], r[38]              # 合同编号挪到第 3 列
        for k in range(3, len(EXPECTED)):
            rr[k] = r[k - 1]
        d2.append(rr)
    rows2 = read_back([real2] + d2)
    _, recs2, _, _ = parse_rows(rows2)
    ok("插列后合同编号仍正确", recs2[0]["contract"] == "HT0000", recs2[0]["contract"])
    ok("插列后姓名仍正确", recs2[0]["name"] == "客户00", recs2[0]["name"])

    # ---- 场景 C：简化表（只有 8 个核心列）—— 原来会崩在这里 ----
    rows3 = read_back([EXPECTED[:8]] + [[r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7]]
                                        for r in make_data(6)])
    _, recs3, warns3, _ = parse_rows(rows3)
    ok("简化表不再崩（镜像无异常）", True)
    ok("简化表能出记录", len(recs3) == 6, f"实际 {len(recs3)}")
    ok("简化表给出缺列告警", any("缺少" in w for w in warns3),
       next((w for w in warns3 if "缺少" in w), "无"))
    ok("简化表材料列全空", all(all(x == "" for x in r["docs"]) for r in recs3))

    # ---- 场景 D：真实源表（可选）----
    if len(sys.argv) > 1:
        p = sys.argv[1]
        wb = openpyxl.load_workbook(p, data_only=True)
        ws = wb["已登记名单（总表）"] if "已登记名单（总表）" in wb.sheetnames else wb.worksheets[0]
        rows4 = [[("" if v is None else str(v)).strip() for v in row]
                 for row in ws.iter_rows(values_only=True)]
        h4, recs4, warns4, sk4 = parse_rows(rows4)
        print(f"\n-- 真实源表 {pathlib.Path(p).name} --")
        print(f"   表头 {len(h4)} 列，记录 {len(recs4)} 条，跳过 {sk4} 行")
        print(f"   告警：{'；'.join(warns4) if warns4 else '无'}")
        print(f"   合同编号非空 {sum(1 for r in recs4 if r['contract'])} 条，"
              f"进件时间非空 {sum(1 for r in recs4 if r['intake'])} 条")
        ok("真实源表能解析出记录", len(recs4) > 0)
        ok("真实源表材料列 26 项", all(len(r["docs"]) == 26 for r in recs4))

    print("\n==== 总判定:", "全部通过 ✓" if FAILED == 0 else f"{FAILED} 项失败 ✗", "====")
    return 1 if FAILED else 0


if __name__ == '__main__':
    sys.exit(main())
