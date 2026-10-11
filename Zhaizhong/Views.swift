import SwiftUI
import UniformTypeIdentifiers

let xlsxType: UTType = UTType(filenameExtension: "xlsx") ?? .data

struct RootView: View {
    var body: some View {
        TabView {
            RecordListView()
                .tabItem { Label("查询", systemImage: "magnifyingglass") }
            RegionStatsView()
                .tabItem { Label("区域", systemImage: "chart.bar") }
            DataView()
                .tabItem { Label("数据", systemImage: "square.and.arrow.up.on.square") }
        }
    }
}

// MARK: - 列表

struct RecordListView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Record] = []
    @State private var showFilters = false
    @State private var showShare = false
    @State private var shareURL: URL?
    @State private var exportError: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.results.isEmpty {
                    ContentUnavailableViewCompat(
                        title: "没有匹配记录",
                        message: store.dataset.records.isEmpty ? "数据未加载，请到「数据」页导入" : "换个姓名试试"
                    )
                    .listRowSeparator(.hidden)
                }
                ForEach(store.results) { r in
                    NavigationLink(value: r) { RecordRow(record: r) }
                }
            }
            .listStyle(.plain)
            .navigationTitle("债重查询")
            .searchable(text: $store.query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索客户姓名")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("\(store.results.count) / \(store.dataset.records.count)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportCurrent()
                        } label: {
                            Label("导出当前结果（\(store.results.count) 条）", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            showFilters = true
                        } label: {
                            Label("筛选", systemImage: "line.3.horizontal.decrease.circle")
                        }
                    } label: {
                        Image(systemName: store.isFiltering
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "ellipsis.circle")
                    }
                }
            }
            .navigationDestination(for: Record.self) { RecordDetailView(record: $0) }
            .sheet(isPresented: $showFilters) { FilterSheet() }
            .sheet(isPresented: $showShare) {
                if let u = shareURL { ShareSheet(items: [u]) }
            }
            .alert("导出失败", isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )) {
                Button("好", role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    private func exportCurrent() {
        do {
            shareURL = try store.exportURL(records: store.results)
            showShare = true
        } catch {
            exportError = error.localizedDescription
        }
    }
}

struct RecordRow: View {
    let record: Record

    private var filed: Int {
        record.docs.filter { DocCatalog.isFiled($0) && !DocCatalog.isAnomaly($0) }.count
    }
    private var anomalies: Int { record.docs.filter(DocCatalog.isAnomaly).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(record.name.isEmpty ? "(无名)" : record.name)
                    .font(.body).fontWeight(.semibold)
                Text("#\(record.seq)").font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                StatusBadge(text: record.stockStatus)
            }
            HStack(spacing: 10) {
                if !record.region.isEmpty { chip(record.region, .blue) }
                if !record.agent.isEmpty { chip(record.agent, .gray) }
                if !record.cabinet.isEmpty { chip(record.cabinet, .brown) }
            }
            HStack(spacing: 10) {
                Label("\(filed)/\(record.docs.count)", systemImage: "doc.text")
                if anomalies > 0 {
                    Label("\(anomalies) 处异常", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                if !record.intakeDate.isEmpty { Text(record.intakeDate) }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func chip(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(c.opacity(0.14), in: Capsule())
            .foregroundStyle(c)
    }
}

struct DocItem: Identifiable {
    let id: Int
    let name: String
    let value: String
}

struct StatusBadge: View {
    let text: String
    private var color: Color {
        switch text {
        case "在库": return .green
        case "已结清": return .gray
        case "解约", "解约或贷后": return .red
        case "贷后", "已转贷后": return .purple
        default: return .orange
        }
    }
    var body: some View {
        if text.isEmpty { EmptyView() }
        else {
            Text(text).font(.caption2).fontWeight(.medium)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(color.opacity(0.16), in: Capsule())
                .foregroundStyle(color)
        }
    }
}

// MARK: - 筛选

struct FilterSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("在库状态") {
                    Picker("状态", selection: $store.statusFilter) {
                        Text("全部").tag(String?.none)
                        ForEach(store.statuses, id: \.self) { s in
                            Text(s).tag(String?.some(s))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("区域") {
                    Picker("区域", selection: $store.regionFilter) {
                        Text("全部").tag(String?.none)
                        ForEach(store.regions, id: \.self) { s in
                            Text(s).tag(String?.some(s))
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
                Section {
                    Toggle("只看材料异常", isOn: $store.onlyAnomaly)
                } footer: {
                    Text("异常 = 材料格中出现「漏签 / 未按手印 / 签错」等标记")
                }
            }
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清除") { store.clearFilters() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 详情

struct RecordDetailView: View {
    @EnvironmentObject var store: Store
    let record: Record
    @State private var showShare = false
    @State private var shareURL: URL?

    private var basic: [(String, String)] {
        [("序号", record.seq), ("姓名", record.name), ("区域", record.region),
         ("按揭员", record.agent), ("区域总", record.regionHead),
         ("在库状态", record.stockStatus), ("进件时间", record.intakeDate),
         ("档案状态", record.fileStatus), ("柜子编号", record.cabinet),
         ("结清日期", record.settleDate)]
            .filter { !$0.1.isEmpty }
    }

    private var filedPairs: [DocItem] {
        zip(DocCatalog.names, record.docs)
            .enumerated()
            .filter { DocCatalog.isFiled($0.element.1) }
            .map { DocItem(id: $0.offset, name: $0.element.0, value: $0.element.1) }
    }
    private var emptyNames: [String] {
        zip(DocCatalog.names, record.docs).filter { !DocCatalog.isFiled($0.1) }.map { $0.0 }
    }

    var body: some View {
        List {
            Section("基本信息") {
                ForEach(basic, id: \.0) { k, v in
                    HStack {
                        Text(k).foregroundStyle(.secondary)
                        Spacer()
                        Text(v).multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline)
                }
            }

            Section("已归档材料 · \(filedPairs.count) 项") {
                if filedPairs.isEmpty { Text("无").foregroundStyle(.secondary) }
                ForEach(filedPairs) { item in
                    HStack {
                        Text(item.name).font(.subheadline)
                        Spacer()
                        Text(item.value).font(.subheadline)
                            .foregroundStyle(DocCatalog.isAnomaly(item.value) ? .orange : .secondary)
                    }
                }
            }

            Section("未归档 · \(emptyNames.count) 项") {
                if emptyNames.isEmpty { Text("无").foregroundStyle(.secondary) }
                ForEach(emptyNames, id: \.self) { n in
                    Text(n).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(record.name.isEmpty ? "记录" : record.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    shareURL = try? store.exportURL(records: [record])
                    showShare = shareURL != nil
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let u = shareURL { ShareSheet(items: [u]) }
        }
    }
}

// MARK: - 数据管理

struct DataView: View {
    @EnvironmentObject var store: Store
    @State private var showImporter = false
    @State private var showShare = false
    @State private var shareURL: URL?
    @State private var alertMsg: String?
    @State private var confirmReset = false
    @State private var busy = false
    @State private var log: [String] = []

    var body: some View {
        NavigationStack {
            List {
                Section("当前数据") {
                    row("记录条数", "\(store.dataset.records.count)")
                    row("数据来源", store.dataset.source.isEmpty ? "内置" : store.dataset.source)
                    row("更新时间", store.dataset.generatedAt.isEmpty ? "—" : store.dataset.generatedAt)
                }

                Section {
                    Button { showImporter = true } label: {
                        Label("导入 Excel（.xlsx）", systemImage: "square.and.arrow.down")
                    }
                    .disabled(busy)

                    Button { importFromDocumentsFolder() } label: {
                        Label("从「文件」App 的 App 文件夹导入", systemImage: "folder")
                    }
                    .disabled(busy)

                    if busy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在解析…").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("导入")
                } footer: {
                    Text("导入会替换当前数据，原 Excel 不受影响。失败时看下面的诊断日志。")
                }

                Section {
                    Button { runSelfTest() } label: {
                        Label("运行诊断", systemImage: "stethoscope")
                    }
                    .disabled(busy)

                    ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption)
                            .textSelection(.enabled)
                            .foregroundStyle(color(for: line))
                    }
                } header: {
                    Text("诊断")
                }

                Section {
                    Button {
                        do {
                            shareURL = try store.exportURL(records: store.dataset.records)
                            showShare = true
                        } catch {
                            notify("导出失败：" + error.localizedDescription)
                        }
                    } label: {
                        Label("导出全部（\(store.dataset.records.count) 条）", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.dataset.records.isEmpty)

                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("恢复内置数据", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("导出 / 重置")
                }

                Section("说明") {
                    Text("• 搜索只匹配客户姓名\n• 筛选可按在库状态、区域、材料异常\n• 数据全部离线，不联网、不上传")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("数据")
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [xlsxType, .spreadsheet, .data],
                          allowsMultipleSelection: false) { result in
                handleImport(result)
            }
            .sheet(isPresented: $showShare) {
                if let u = shareURL { ShareSheet(items: [u]) }
            }
            .alert("导入", isPresented: Binding(
                get: { alertMsg != nil },
                set: { if !$0 { alertMsg = nil } }
            )) {
                Button("好", role: .cancel) { alertMsg = nil }
            } message: {
                Text(alertMsg ?? "")
            }
            .confirmationDialog("恢复内置数据？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("恢复", role: .destructive) { store.resetToBundled() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("导入的数据将被删除，回到 App 自带的初始数据。")
            }
        }
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("✗") { return .red }
        if line.hasPrefix("✓") { return .green }
        return .secondary
    }

    private func note(_ line: String) {
        log.insert(line, at: 0)
        if log.count > 60 { log.removeLast(log.count - 60) }
    }

    /// 弹窗延后一点，避免和文件选择器收起动画抢同一帧
    private func notify(_ msg: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { alertMsg = msg }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing).font(.subheadline)
        }
        .font(.subheadline)
    }

    // MARK: 导入

    private func handleImport(_ result: Result<[URL], Error>) {
        note("· 选择器已回调")
        switch result {
        case .failure(let e):
            note("✗ 选择器报错：\(e.localizedDescription)")
            notify("导入失败：" + e.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else {
                note("✗ 选择器没有返回文件")
                return
            }
            let name = url.lastPathComponent
            // 安全作用域 URL 只在回调内有效：这里同步把整个文件读进内存，再交给后台解析
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                note("✓ 读取 \(name) \(data.count) 字节")
                runImport(data: data, name: name)
            } catch {
                note("✗ 读取失败：\(error.localizedDescription)")
                notify("读取文件失败：" + error.localizedDescription)
            }
        }
    }

    /// 兜底通道：把 .xlsx 放进「文件」App → 我的 iPhone → 债重查询，直接扫这个目录。
    private func importFromDocumentsFolder() {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            note("✗ 取不到 Documents 目录")
            notify("取不到 App 的 Documents 目录")
            return
        }
        let files = (try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? []
        let xlsx = files
            .filter { $0.pathExtension.lowercased() == "xlsx" && !$0.lastPathComponent.hasPrefix("~$") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        guard let url = xlsx.last else {
            note("· Documents 内 \(files.count) 个文件，没有 .xlsx")
            notify("App 文件夹里没有 .xlsx。\n把 Excel 放进「文件」App → 我的 iPhone → 债重查询，再点这里。")
            return
        }
        do {
            let data = try Data(contentsOf: url)
            note("✓ 读取 \(url.lastPathComponent) \(data.count) 字节")
            runImport(data: data, name: url.lastPathComponent)
        } catch {
            note("✗ 读取失败：\(error.localizedDescription)")
            notify("读取文件失败：" + error.localizedDescription)
        }
    }

    private func runImport(data: Data, name: String) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try ImportParser.parse(data: data) }
            DispatchQueue.main.async {
                busy = false
                switch outcome {
                case .failure(let e):
                    note("✗ 解析失败：\(e.localizedDescription)")
                    notify("解析失败：" + e.localizedDescription)
                case .success(let r):
                    do {
                        try store.apply(r, sourceName: name)
                        var m = "✓ 导入成功 \(r.records.count) 条（工作表：\(r.sheetName)）"
                        if !r.warnings.isEmpty { m += " ⚠︎ " + r.warnings.joined(separator: "；") }
                        note(m)
                    } catch {
                        note("✗ 保存失败：\(error.localizedDescription)")
                        notify("保存失败：" + error.localizedDescription)
                    }
                }
            }
        }
    }

    // MARK: 诊断

    private func runSelfTest() {
        log = []
        note("— 诊断 " + Store.stamp() + " —")
        let fm = FileManager.default

        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let files = (try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            note("Documents：\(docs.path)")
            note("· 目录内 \(files.count) 个文件")
            for f in files.prefix(20) {
                let sz = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
                note("  · \(f.lastPathComponent) \(sz)B")
            }
        } else {
            note("✗ 取不到 Documents 目录")
        }

        if let u = Bundle.main.url(forResource: "records", withExtension: "json") {
            let n = Dataset.loadJSON(u)?.records.count ?? -1
            note(n > 0 ? "✓ 内置数据 \(n) 条" : "✗ 内置 records.json 读不出记录")
        } else {
            note("✗ bundle 里没有 records.json")
        }

        var probe: URL?
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let files = (try? fm.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? []
            probe = files
                .filter { $0.pathExtension.lowercased() == "xlsx" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .last
        }
        guard let p = probe else {
            note("· Documents 里没有 .xlsx，跳过解析自检")
            return
        }
        do {
            let d = try Data(contentsOf: p)
            note("✓ 读取 \(p.lastPathComponent) \(d.count) 字节")
            let names = try XLSX.sheetNames(data: d)
            note("· 工作表 \(names.count) 个：" + names.prefix(5).joined(separator: " / "))
            let r = try ImportParser.parse(data: d)
            note("✓ 解析 \(r.sheetName)：\(r.records.count) 条"
                 + (r.warnings.isEmpty ? "" : " ⚠︎ " + r.warnings.joined(separator: "；")))
        } catch {
            note("✗ 解析自检失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - 区域统计

struct RegionStatsView: View {
    @EnvironmentObject var store: Store

    private struct Stat: Identifiable {
        var id: String { region }
        let region: String
        let total: Int
        let inStock: Int
        let closed: Int
    }

    private var stats: [Stat] {
        var m: [String: (Int, Int, Int)] = [:]
        for r in store.dataset.records {
            let key = r.region.isEmpty ? "(未填)" : r.region
            var v = m[key] ?? (0, 0, 0)
            v.0 += 1
            if r.stockStatus == "在库" { v.1 += 1 }
            if r.stockStatus == "已结清" { v.2 += 1 }
            m[key] = v
        }
        return m.map { Stat(region: $0.key, total: $0.value.0, inStock: $0.value.1, closed: $0.value.2) }
            .sorted { $0.total > $1.total }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("总记录", systemImage: "person.2")
                        Spacer()
                        Text("\(store.dataset.records.count)").fontWeight(.semibold)
                    }
                }
                Section("按区域") {
                    ForEach(stats) { s in
                        HStack {
                            Text(s.region).font(.subheadline)
                            Spacer()
                            Text("在库 \(s.inStock)").font(.caption).foregroundStyle(.green)
                            Text("结清 \(s.closed)").font(.caption).foregroundStyle(.secondary)
                            Text("共 \(s.total)").font(.caption).fontWeight(.medium)
                                .frame(minWidth: 52, alignment: .trailing)
                        }
                    }
                }
                Section {
                    Text("数据源：\(store.dataset.source)\n更新时间：\(store.dataset.generatedAt)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("区域统计")
        }
    }
}

// MARK: - 系统分享

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - iOS 16 兼容

struct ContentUnavailableViewCompat: View {
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.largeTitle).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}
