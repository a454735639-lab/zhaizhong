#!/usr/bin/env python3
"""ImportParser.resolveColumns 的镜像校验（改完解析器后手动跑一遍的体检脚本）。

镜像 resolveColumns 的四段逻辑：
  1) 归一化后精确认领
  2) 别名认领（headerAliases）
  3) 仍未认领的按「表头包含模板名」认领（只挑未被占用的列，且挑最短的）
  4) 剩下的按位置回填（最小化最大偏差）

注意：这里测的是「同一套算法的 Python 镜像」，不是 Swift 真代码。
它的价值是快速验证各种表头布局下的映射结果，不能替代 XCTest。

用法： python3 tools/test_resolve.py [path/to/ImportParser.swift]
也可被 test_parser.py 导入（norm / resolve / accepts / EXPECTED）。
"""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
DEFAULT_SRC = HERE.parent / "Zhaizhong" / "ImportParser.swift"


def load_expected(src_path):
    src = pathlib.Path(src_path).read_text(encoding="utf-8")
    blk = re.search(r"expectedHeaders = \[(.*?)\n    \]", src, re.S).group(1)
    return re.findall(r'"([^"]*)"', blk)


EXPECTED = load_expected(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_SRC)

# 与 Swift 的 headerAliases 保持一致
ALIASES = {
    "征信说明函": ["关于人行征信的说明函", "人行征信说明函", "征信的说明函"],
    "费用明细表": ["本次贷款费用明细表", "贷款费用明细表"],
    "责任须知": ["贷款用途与还款方式责任须知", "贷款人对贷款用途与还款方式及责任须知"],
}


def norm(s):
    t = s.strip()
    for a, b in [("（", "("), ("）", ")"), ("“", '"'), ("”", '"'), ("＂", '"'), ("／", "/"), ("　", " ")]:
        t = t.replace(a, b)
    t = re.sub(r"\(\s*[0-9０-９一二三四五六七八九十]+\s*份\s*\)", "", t)
    return t.strip().lower()


def accepts(header, expected):
    h = norm(header)
    if not h:
        return True
    for n in [expected] + ALIASES.get(norm(expected), []):
        k = norm(n)
        if k and (h == k or k in h):
            return True
    return False


def resolve(headers):
    low = [norm(h) for h in headers]
    want = [norm(e) for e in EXPECTED]
    mp = [-1] * len(want)
    claimed = [False] * len(low)

    for i, k in enumerate(want):                       # 1) 精确
        if k in low:
            j = low.index(k)
            mp[i] = j
            claimed[j] = True

    for i, k in enumerate(want):                       # 2) 别名
        if mp[i] >= 0 or k not in ALIASES:
            continue
        hit = -1
        for a in ALIASES[k]:
            na = norm(a)
            if na in low:
                j = low.index(na)
                if not claimed[j]:
                    hit = j
                    break
        if hit < 0:
            for a in ALIASES[k]:
                na = norm(a)
                for j, h in enumerate(low):
                    if not claimed[j] and na in h:
                        hit = j
                        break
                if hit >= 0:
                    break
        if hit >= 0:
            mp[i] = hit
            claimed[hit] = True

    for i, k in enumerate(want):                       # 3) 包含（未占用 + 最短）
        if mp[i] >= 0 or len(k) < 2:
            continue
        pick, pick_len = -1, 1 << 30
        for j, h in enumerate(low):
            if claimed[j] or k not in h:
                continue
            if len(h) < pick_len:
                pick_len, pick = len(h), j
        if pick >= 0:
            mp[i] = pick
            claimed[pick] = True

    free = [j for j in range(len(low)) if not claimed[j]]      # 4) 位置回填
    need = [i for i in range(len(mp)) if mp[i] < 0]
    if not need:
        return mp, 0
    if len(free) >= len(need):
        best = (0, 1 << 30, 1 << 30)
        for off in range(len(free) - len(need) + 1):
            ds = [abs(free[off + k] - i) for k, i in enumerate(need)]
            if (max(ds), sum(ds)) < (best[1], best[2]):
                best = (off, max(ds), sum(ds))
        for k, i in enumerate(need):
            mp[i] = free[best[0] + k]
        return mp, best[1]
    for i in need:
        if i < len(low) and not claimed[i]:
            mp[i] = i
    return mp, 0


FAILED = 0


def check(tag, headers, must=None, verbose=True):
    """must = 必须「按列名精确识别」的列（不能靠位置兜底）。"""
    global FAILED
    mp, cost = resolve(headers)
    bad, fallback = [], []
    for i, e in enumerate(EXPECTED):
        j = mp[i]
        if j < 0:
            if e in (must or []):
                bad.append(f"{e} 未命中")
            continue
        if not accepts(headers[j], e):
            if e in (must or []):
                bad.append(f"{e} 只落到位置兜底(第{j + 1}列 {headers[j]})")
            else:
                fallback.append(f"{e}←第{j + 1}列「{headers[j]}」")
    ok = not bad
    FAILED += 0 if ok else 1
    if verbose:
        print(f"{'✓' if ok else '✗'} {tag}（缺 {sum(1 for x in mp if x < 0)} 列，偏差 {cost}）"
              + ("" if ok else f"  【{'; '.join(bad[:4])}】"))
        if fallback:
            print(f"   ⚠ 位置兜底 {len(fallback)} 处：{'、'.join(fallback[:3])}"
                  f"（Swift 侧会写进 warnings 提示核对）")
    return mp


CORE = EXPECTED[:8]
TAIL = EXPECTED[34:38]
MATS = EXPECTED[8:34]

# 真实源表的表头（与 tools/export_data.py 的 HEADERS 一致）
REAL = CORE + [
    "借据（3份）", "借款合同（3份）", "本次贷款费用明细表（1份）", "养护须知（1份）",
    "授权付款委托书（4份）", "委托担保协议书（2份）",
    "贷款人对贷款用途与还款方式及责任须知（4份）", "服务合同（2份）",
    "居间服务协议（2份）", "意向协议书（1份）", "授权声明（1份）", "承诺书",
    "贷款知悉函", "客户须知函", "贷款申请书", "关于人行征信的说明函",
    "承诺书（海印）", "债权转让通知", "担保合同", "保证担保书", "定金协议",
    "债权转让协议", "准入申请表", "告知书", "保证书", "借款协议",
    "柜子编号", "结清日期", '是否含有"/"', "缺件标记",
]
KEY5 = ["借据", "费用明细表", "责任须知", "征信说明函", '是否含有“/”']


def main():
    global FAILED
    print(f"模板列数 = {len(EXPECTED)}")
    assert len(REAL) == 38, len(REAL)

    print("\n-- 表头布局 --")
    check("真实源表（38 列，全称表头，无合同编号）", REAL, must=KEY5)
    check("真实源表 + 合同编号在末列", REAL + ["合同编号"], must=KEY5 + ["合同编号"])
    check("真实源表 + 合同编号插在第 3 列", REAL[:2] + ["合同编号"] + REAL[2:], must=KEY5 + ["合同编号"])
    check("真实源表 + 插一列「备注」在第 3 列", REAL[:2] + ["备注"] + REAL[2:], must=KEY5)
    check("真实源表 + 「备注」加在末尾", REAL + ["备注"], must=KEY5)
    check("材料列名带全角括号", CORE + [m.replace("(", "（").replace(")", "）") for m in MATS] + TAIL)

    print("\n-- 回归 --")
    # 1) 只有 8 个核心列的简化表 —— 正是原来 isDateColumn(-1) 崩掉的那张表
    mp = check("只有 8 个核心列的简化表", CORE, must=[])
    missing = [EXPECTED[i] for i, j in enumerate(mp) if j < 0]
    print(f"   缺列 {len(missing)} 个：{'、'.join(missing[:4])} …"
          f"（Swift 侧写进 warnings；isDateColumn 已挡住 -1，不再崩）")

    # 2) 两个「承诺书」不能互相抢
    mp = check("承诺书 / 承诺书（海印）都在", REAL, must=["承诺书", "承诺书（海印）"])
    i1, i2 = EXPECTED.index("承诺书"), EXPECTED.index("承诺书（海印）")
    clash = mp[i1] == mp[i2]
    print(f"   承诺书->第{mp[i1] + 1}列，承诺书（海印）->第{mp[i2] + 1}列  "
          + ("✗ 两者映射到同一列！" if clash else "✓ 未冲突"))
    if clash:
        FAILED += 1

    # 3) 「备注」不能被当成「合同编号」而不吭声
    hdr = REAL + ["备注"]
    mp = check("备注在末尾时 合同编号 的处理", hdr)
    ci = EXPECTED.index("合同编号")
    if mp[ci] >= 0:
        print(f"   合同编号->第{mp[ci] + 1}列「{hdr[mp[ci]]}」；accepts() = "
              f"{accepts(hdr[mp[ci]], '合同编号')}（False 即会触发「按位置对上、请核对」告警）")

    print("\n==== 总判定:", "全部通过 ✓" if FAILED == 0 else f"{FAILED} 个场景失败 ✗", "====")
    return 1 if FAILED else 0


if __name__ == '__main__':
    sys.exit(main())
