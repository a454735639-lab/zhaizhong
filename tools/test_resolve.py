#!/usr/bin/env python3
"""验证 resolveColumns：按列名认领 + 余列按「最小化最大偏差」的位移对齐。
要求：任意位置插入新列、材料列名不一致、多出无关列，都不错位。"""
import re, pathlib

src = pathlib.Path("/var/minis/workspace/zhaizhong/Zhaizhong/ImportParser.swift").read_text()
blk = re.search(r"expectedHeaders = \[(.*?)\n    \]", src, re.S).group(1)
EXPECTED = re.findall(r'"([^"]*)"', blk)
print(f"模板列数 = {len(EXPECTED)}")

def resolve(headers):
    low = [h.strip().lower() for h in headers]
    mp = [-1] * len(EXPECTED)
    claimed = [False] * len(low)
    for i, e in enumerate(EXPECTED):                      # 1) 精确列名认领
        k = e.strip().lower()
        if k in low:
            j = low.index(k)
            mp[i] = j; claimed[j] = True
    free = [j for j in range(len(low)) if not claimed[j]]
    need = [i for i in range(len(mp)) if mp[i] < 0]
    if not need:
        return mp, 0
    if len(free) >= len(need):                            # 2) 位移对齐，取最大偏差最小者
        best = (0, 1 << 30, 1 << 30)
        for off in range(len(free) - len(need) + 1):
            ds = [abs(free[off + k] - i) for k, i in enumerate(need)]
            if (max(ds), sum(ds)) < (best[1], best[2]):
                best = (off, max(ds), sum(ds))
        for k, i in enumerate(need):
            mp[i] = free[best[0] + k]
        return mp, best[1]
    for i in need:                                        # 3) 列数不够：保守按位置
        if i < len(low) and not claimed[i]:
            mp[i] = i
    return mp, 0

def check(tag, headers):
    mp, cost = resolve(headers)
    bad = []
    for i, e in enumerate(EXPECTED):
        j = mp[i]
        if j < 0:
            if e != "合同编号":
                bad.append(f"{e} 缺失")
        elif not headers[j].startswith(e):
            bad.append(f"{e}->第{j+1}列({headers[j]})")
    ci = EXPECTED.index("合同编号")
    truth = headers.index("合同编号") if "合同编号" in headers else -1
    ok = (not bad) and mp[ci] == truth
    print(f"{'✓' if ok else '✗'} {tag}: 合同编号 -> {mp[ci]}（应为 {truth}）" +
          (f" 偏差 {cost}" if cost else "") + (f"  【错: {'; '.join(bad)}】" if bad else ""))
    return ok

mats = EXPECTED[8:34]
mats_renamed = [m + "（1份）" for m in mats]
CORE = EXPECTED[:8]
TAIL = EXPECTED[34:38]

S = []
S.append(("现状（无合同编号）", CORE + mats_renamed + TAIL))
S.append(("插在第3列", CORE[:2] + ["合同编号"] + CORE[2:] + mats_renamed + TAIL))
S.append(("插在末列", CORE + mats_renamed + TAIL + ["合同编号"]))
S.append(("材料列名不同+插第3列", CORE[:2] + ["合同编号"] + CORE[2:] + mats_renamed + TAIL))
S.append(("多插一列「备注」", CORE[:2] + ["合同编号", "备注"] + CORE[2:] + mats_renamed + TAIL))
S.append(("「备注」加在末尾", CORE[:2] + ["合同编号"] + CORE[2:] + mats_renamed + TAIL + ["备注"]))

res = [check(t, h) for t, h in S]
print("==== 总判定:", "全部通过 ✓" if all(res) else f"{res.count(False)} 个场景失败 ✗", "====")