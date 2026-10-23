#!/usr/bin/env python3
"""2.3.0：安全与健壮性修复。所有锚点先全量校验，任一不匹配则整体中止（不写任何文件）。"""
import re, sys, pathlib

SRC = pathlib.Path("/var/minis/workspace/zhaizhong/Zhaizhong")
PROJ = pathlib.Path("/var/minis/workspace/zhaizhong/project.yml")

edits = []          # (path, old, new, label)
regexes = []        # (path, pattern, repl, label)

def E(f, label, old, new):
    edits.append((SRC / f, old, new, label))

def R(f, label, pat, repl):
    regexes.append((SRC / f, pat, repl, label))

# ---------- 1) Zip.swift：解压体积收口 ----------
E("Zip.swift", "inflate 起始",
"""    private static func inflate(_ src: [UInt8], _ size: Int) -> [UInt8]? {
        guard !src.isEmpty else { return [] }
        var cap = size > 0 ? size : max(4096, src.count * 4)
        for _ in 0..<12 {""",
"""    /// 单个条目解压后的体积上限
    private static let maxEntrySize = 256 << 20

    private static func inflate(_ src: [UInt8], _ size: Int) -> [UInt8]? {
        guard !src.isEmpty else { return [] }
        // size 来自文件中央目录，属不可信输入：以压缩体积为基准收口，
        // 声明值只在不超过压缩比上限时才被采信。意外损坏的文件仍走正常路径，
        // 只有体积声明明显失真时才在这里失败（返回 nil -> inflateFailed）。
        let ratioCap = max(1 << 16, src.count * 1024)
        var cap = min(max(size, 1 << 12), min(ratioCap, Self.maxEntrySize))
        for _ in 0..<12 {""")

E("Zip.swift", "inflate 扩容",
"""            if n > 0 && n < cap { return Array(out[0..<n]) }
            if n == cap { cap *= 2; continue }
            return nil""",
"""            if n > 0 && n < cap { return Array(out[0..<n]) }
            if n == cap {
                if cap >= Self.maxEntrySize { return nil }
                cap = min(cap * 2, Self.maxEntrySize)
                continue
            }
            return nil""")

# ---------- 2) XLSX.swift：列引用限幅 ----------
E("XLSX.swift", "columnIndex",
"""    static func columnIndex(_ ref: String) -> Int {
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
        }
        return max(0, n - 1)
    }""",
"""    static func columnIndex(_ ref: String) -> Int {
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
    }""")

# ---------- 3) ImportParser.swift：表头定位 + 列位校验 ----------
E("ImportParser.swift", "表头定位",
"""        // 定位表头行：找含「姓名」的行
        var headerRow = -1
        for (i, r) in rows.prefix(10).enumerated() where r.contains(where: { $0.contains("姓名") }) {
            headerRow = i
            break
        }
        if headerRow < 0 { headerRow = 0 }""",
"""        // 定位表头行：在前 50 行里挑「核心列名命中最多」的一行。
        // 原先只找「姓名」且限前 10 行，表头一旦在更下面就会退化成 headerRow = 0，
        // 把标题行当表头、整表字段静默平移，却照报「导入成功」。
        let coreNames = ["序号", "姓名", "区域", "按揭员", "区域总", "在库状态", "进件时间", "档案状态"]
        var headerRow = -1
        var bestHits = 0
        for (i, r) in rows.prefix(50).enumerated() {
            var hits = 0
            for n in coreNames where r.contains(where: { $0.contains(n) }) { hits += 1 }
            if hits > bestHits {
                bestHits = hits
                headerRow = i
            }
        }
        if headerRow < 0 || bestHits < 3 { headerRow = 0 }""")

E("ImportParser.swift", "列位校验",
"""        var warnings: [String] = []""",
"""        var warnings: [String] = []
        // 列是按位置映射的：表头与实际列位对不上必须说出来，否则数据静默装进错误字段。
        if bestHits < 3 {
            warnings.append("未找到表头行，已按第 1 行解析，列顺序可能错位")
        } else if bestHits < 6 {
            warnings.append("表头仅命中 \\(bestHits)/\\(coreNames.count) 个核心列名，请核对列顺序")
        } else {
            let expectNames = coreNames
            var wrongCols: [String] = []
            for i in 0..<expectNames.count where i < headers.count {
                if !headers[i].contains(expectNames[i]) { wrongCols.append(String(i + 1)) }
            }
            if wrongCols.count >= 2 {
                warnings.append("第 \\(wrongCols.joined(separator: "、")) 列与模板列名不一致，请核对数据是否错位")
            }
        }""")

E("ImportParser.swift", "日期列按表头",
"""            // 只有这两列可能是 Excel 日期序列号
            r[6] = asDate(r[6])
            r[35] = asDate(r[35])""",
"""            // 只有这两列可能是 Excel 日期序列号；表头可信时再要求它确实是日期列，
            // 避免同位置混入的普通数字（如 30000）被当成 1900 系统序列号。
            let trustHeader = bestHits >= 6
            if !trustHeader || isDateColumn(headers, 6) { r[6] = asDate(r[6]) }
            if !trustHeader || isDateColumn(headers, 35) { r[35] = asDate(r[35]) }""")

E("ImportParser.swift", "isDateColumn 助手",
"""    private static func asDate(_ v: String) -> String {""",
"""    /// 表头被识别为「时间/日期」列才做序列号转换；表头缺失时保留旧行为。
    private static func isDateColumn(_ headers: [String], _ i: Int) -> Bool {
        guard i < headers.count else { return true }
        let h = headers[i]
        return h.isEmpty || h.contains("时间") || h.contains("日期")
    }

    private static func asDate(_ v: String) -> String {""")

# ---------- 4) Models.swift：名单移出 Documents + 文件级保护 ----------
E("Models.swift", "loadEffective",
"""    static func loadEffective() -> Dataset {
        loadJSON(Self.userURL) ?? .empty
    }""",
"""    static func loadEffective() -> Dataset {
        migrateLegacyIfNeeded()
        return loadJSON(Self.userURL) ?? .empty
    }

    /// 旧路径（仅用于一次性迁移）
    static var legacyUserURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("records.json")
    }

    /// 把旧版本放在 Documents/records.json 的名单搬进受保护目录（幂等）。
    /// 用「读字节 + 重新写」而不是 move：move 会连旧的文件保护等级一起带过来。
    static func migrateLegacyIfNeeded() {
        let fm = FileManager.default
        let old = legacyUserURL
        let new = userURL
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        guard let d = try? Data(contentsOf: old) else { return }
        guard (try? d.write(to: new, options: [.atomic, .completeFileProtection])) != nil else { return }
        markNoBackup(new)
        try? fm.removeItem(at: old)
    }

    /// 名单不进 iCloud/iTunes 备份：丢了重新导入 Excel 即可，几秒钟的事
    static func markNoBackup(_ url: URL) {
        var u = url
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }""")

E("Models.swift", "userURL",
"""    static var userURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("records.json")
    }""",
"""    /// 客户名单含个人隐私，放在 Application Support 而不是 Documents ——
    /// Documents 会被「文件」App / iTunes 文件共享暴露在「我的 iPhone」下。
    static var userURL: URL {
        let fm = FileManager.default
        var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir.appendPathComponent("Zhaizhong", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("records.json")
    }""")

E("Models.swift", "save 加文件保护",
"""        try data.write(to: url, options: .atomic)""",
"""        // CompleteFileProtection：设备锁屏后该文件不可读；.atomic 保证写入中途断电不损坏
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        Dataset.markNoBackup(url)""")

# ---------- 5) App.swift：迁移 + 损坏提示 + 并发互斥 ----------
E("App.swift", "reload",
"""    func reload() {
        isCustomData = FileManager.default.fileExists(atPath: Dataset.userURL.path)
        dataset = Dataset.loadEffective()""",
"""    func reload() {
        Dataset.migrateLegacyIfNeeded()
        isCustomData = FileManager.default.fileExists(atPath: Dataset.userURL.path)
        dataset = Dataset.loadEffective()
        // apply() 不会写入空数据集，所以「文件在、记录为空」只可能是文件损坏
        if isCustomData, dataset.records.isEmpty {
            noteImport("⚠︎ records.json 存在但解析不出记录（可能已损坏），当前按空数据处理")
        }""")

E("App.swift", "importData 互斥",
"""        importing = true
        DispatchQueue.global(qos: .userInitiated).async {""",
"""        if importing {
            noteImport("· 已有导入正在进行，忽略本次（\\(name)）")
            return
        }
        importing = true
        DispatchQueue.global(qos: .userInitiated).async {""")

# ---------- 6) Views.swift ----------
E("Views.swift", "去掉文件夹导入按钮",
"""
                    Button { importFromDocumentsFolder() } label: {
                        Label("从 App 文件夹导入", systemImage: "folder")
                    }
                    .disabled(store.importing)
""",
"""""")

E("Views.swift", "导入说明文案",
"""                    Text("导入会替换当前数据，原 Excel 不受影响。\\n也可以直接在「文件」App 里长按 Excel → 共享 → 债重查询。")""",
"""                    Text("导入会替换当前数据，原 Excel 不受影响。\\n也可以直接在「文件」App 里长按 Excel → 共享 → 债重查询。\\n（本 App 的文件夹已从「文件」App 隐藏，客户名单不再对外可见。）")""")

E("Views.swift", "说明区加一条",
"""                    Label("数据全部离线，不联网、不上传", systemImage: "lock.shield")""",
"""                    Label("数据全部离线，不联网、不上传", systemImage: "lock.shield")
                    Label("名单落在受保护目录，锁屏后读不到", systemImage: "lock.doc")""")

E("Views.swift", "RootView scenePhase",
"""struct RootView: View {
    @EnvironmentObject var store: Store
""",
"""struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\\.scenePhase) private var scenePhase
""")

E("Views.swift", "外观补应用",
"""        .tint(Theme.accent)
        // 「文件」App 里长按 Excel → 共享 → 债重查询，直接走这里导入""",
"""        .tint(Theme.accent)
        // @StateObject 初始化早于窗口连接，此时设置外观是空操作：
        // 在界面出现 / 回到前台时补一次，免得保存的深色被系统浅色盖掉。
        .onAppear { store.applyAppearance() }
        .onChange(of: scenePhase) { p in
            if p == .active { store.applyAppearance() }
        }
        // 「文件」App 里长按 Excel → 共享 → 债重查询，直接走这里导入""")

# ---------- 7) Info.plist：关闭文件夹暴露 ----------
R("Info.plist", "UIFileSharingEnabled",
  r"(<key>UIFileSharingEnabled</key>\s*)<true/>", r"\1<false/>")
R("Info.plist", "LSSupportsOpeningDocumentsInPlace",
  r"(<key>LSSupportsOpeningDocumentsInPlace</key>\s*)<true/>", r"\1<false/>")

# ---------- 校验 ----------
fails = []
for p, old, new, label in edits:
    t = p.read_text(encoding="utf-8")
    n = t.count(old)
    if n != 1:
        fails.append(f"{p.name} :: {label} :: 锚点出现 {n} 次（需 1）")
for p, pat, repl, label in regexes:
    t = p.read_text(encoding="utf-8")
    n = len(re.findall(pat, t))
    if n != 1:
        fails.append(f"{p.name} :: {label} :: 正则命中 {n} 次（需 1）")

if fails:
    print("❌ 锚点校验失败，未写任何文件：")
    for f in fails: print("   " + f)
    sys.exit(1)
print("✓ 全部锚点校验通过（%d 处替换 + %d 处正则）" % (len(edits), len(regexes)))

# ---------- 应用 ----------
for p, old, new, label in edits:
    t = p.read_text(encoding="utf-8")
    p.write_text(t.replace(old, new), encoding="utf-8")
for p, pat, repl, label in regexes:
    t = p.read_text(encoding="utf-8")
    p.write_text(re.sub(pat, repl, t), encoding="utf-8")

# ---------- 版本号 ----------
t = PROJ.read_text(encoding="utf-8")
t2 = t.replace('MARKETING_VERSION: "2.2.2"', 'MARKETING_VERSION: "2.3.0"')
t2 = t2.replace('CURRENT_PROJECT_VERSION: "30"', 'CURRENT_PROJECT_VERSION: "31"')
assert t2 != t and "2.3.0" in t2 and '"31"' in t2
PROJ.write_text(t2, encoding="utf-8")

print("✓ 补丁已应用，版本 -> 2.3.0 / build 31")

# ---------- 粗查：括号平衡（忽略注释与字符串字面量） ----------
def balance(txt):
    out, i, n = [], 0, len(txt)
    depth = 0
    in_str = False
    while i < n:
        c = txt[i]
        if in_str:
            if c == "\\": i += 2; continue
            if c == '"': in_str = False
        else:
            if c == "/" and i + 1 < n and txt[i+1] == "/":
                while i < n and txt[i] != "\n": i += 1
                continue
            if c == "/" and i + 1 < n and txt[i+1] == "*":
                i += 2
                while i + 1 < n and not (txt[i] == "*" and txt[i+1] == "/"): i += 1
                i += 2; continue
            if c == '"': in_str = True
            elif c in "({[": depth += 1
            elif c in ")}]": depth -= 1
        i += 1
    return depth

bad = []
for p in sorted(SRC.glob("*.swift")):
    d = balance(p.read_text(encoding="utf-8"))
    if d != 0: bad.append(f"{p.name} 括号差 {d}")
print("✓ 括号平衡检查通过" if not bad else "❌ " + "; ".join(bad))