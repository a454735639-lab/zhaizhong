import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView(selection: $store.tab) {
            RecordListView()
                .tabItem { Label("查询", systemImage: "magnifyingglass") }
                .tag(0)
            RegionStatsView()
                .tabItem { Label("区域", systemImage: "chart.pie") }
                .tag(1)
            DataView()
                .tabItem { Label("数据", systemImage: "externaldrive") }
                .tag(2)
        }
        .tint(Theme.brand)
        // 「文件」App 里长按 Excel → 共享 → 债重查询，直接走这里导入
        .onOpenURL { url in
            store.noteImport("· 收到共享文件 \(url.lastPathComponent)")
            store.tab = 2
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                store.importFile(at: url)
            }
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

    private var inStock: Int { store.results.filter { $0.stockStatus == "在库" }.count }
    private var closed: Int { store.results.filter { $0.stockStatus == "已结清" }.count }
    private var anomaly: Int {
        store.results.filter { r in r.docs.contains(where: DocCatalog.isAnomaly) }.count
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.dataset.records.isEmpty {
                    Section {
                        EmptyHint(icon: "tray.and.arrow.down",
                                  title: "还没有数据",
                                  message: "到「数据」页导入 Excel，或把表格共享给本 App")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } else {
                    Section {
                        summaryCard
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    if store.results.isEmpty {
                        Section {
                            EmptyHint(icon: "magnifyingglass",
                                      title: "没有匹配记录",
                                      message: store.isFiltering ? "换个姓名或清除筛选试试" : "输入姓名开始搜索")
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } else {
                        Section {
                            ForEach(store.results) { r in
                                NavigationLink(value: r) { RecordRow(record: r) }
                            }
                        } header: {
                            Text(store.isFiltering ? "筛选结果 \(store.results.count) 条" : "全部 \(store.results.count) 条")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("债重查询")
            .navigationBarTitleDisplayMode(.inline)
            // 搜索栏固定在顶部，不随列表滚动
            .safeAreaInset(edge: .top, spacing: 0) { searchBar }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            exportCurrent()
                        } label: {
                            Label("导出当前结果（\(store.results.count) 条）", systemImage: "square.and.arrow.up")
                        }
                        .disabled(store.results.isEmpty)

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

    /// 固定顶栏搜索框（自带清除按钮 + 结果计数）
    private var searchBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TextField("搜索客户姓名", text: $store.query)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)

                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()
        }
    }

    private var summaryCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                StatTile(value: "\(store.results.count)", label: "当前结果",
                         color: Theme.brand, systemImage: "person.2.fill")
                StatTile(value: "\(inStock)", label: "在库",
                         color: .green, systemImage: "shippingbox.fill")
                StatTile(value: "\(closed)", label: "已结清",
                         color: .gray, systemImage: "checkmark.seal.fill")
                StatTile(value: "\(anomaly)", label: "含异常",
                         color: .orange, systemImage: "exclamationmark.triangle.fill")
            }
            RatioBar(segments: [
                (inStock, .green),
                (closed, .gray),
                (max(0, store.results.count - inStock - closed), .orange),
            ])
        }
        .card()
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

    private var initial: String {
        record.name.isEmpty ? "?" : String(record.name.prefix(1))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Text(initial)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Theme.brandGradient, in: Circle())

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(record.name)
                        .font(.body).fontWeight(.semibold)
                    if !record.seq.isEmpty {
                        Text("#\(record.seq)").font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    StatusBadge(text: record.stockStatus)
                }

                if !record.region.isEmpty || !record.agent.isEmpty || !record.cabinet.isEmpty {
                    HStack(spacing: 6) {
                        if !record.region.isEmpty {
                            Chip(text: record.region, color: Theme.brand, systemImage: "mappin")
                        }
                        if !record.agent.isEmpty {
                            Chip(text: record.agent, color: .secondary, systemImage: "person")
                        }
                        if !record.cabinet.isEmpty {
                            Chip(text: record.cabinet, color: .brown, systemImage: "archivebox")
                        }
                    }
                }

                HStack(spacing: 10) {
                    Label("\(filed)/\(record.docs.count)", systemImage: "doc.text")
                    if anomalies > 0 {
                        Label("\(anomalies) 处异常", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if !record.intakeDate.isEmpty {
                        Label(record.intakeDate, systemImage: "calendar")
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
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
            Text(text).font(.caption2).fontWeight(.semibold)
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
    @State private var regionQuery = ""
    @State private var showAllRegions = false

    private var visibleRegions: [(String, Int)] {
        let all = store.regionCounts
        let q = regionQuery.trimmingCharacters(in: .whitespaces)
        let filtered = q.isEmpty ? all : all.filter { $0.0.localizedCaseInsensitiveContains(q) }
        if !q.isEmpty || showAllRegions { return filtered }
        return Array(filtered.prefix(12))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("在库状态") {
                    ForEach(Array(store.statusCounts.enumerated()), id: \.offset) { _, item in
                        toggleRow(item.0, count: item.1, isOn: binding(for: item.0, in: \.statusFilter))
                    }
                }

                Section("区域") {
                    ForEach(Array(visibleRegions.enumerated()), id: \.offset) { _, item in
                        toggleRow(item.0, count: item.1, isOn: binding(for: item.0, in: \.regionFilter))
                    }
                    if regionQuery.isEmpty && !showAllRegions && store.regionCounts.count > 12 {
                        Button("显示全部 \(store.regionCounts.count) 个区域") { showAllRegions = true }
                            .font(.footnote)
                    }
                }

                Section {
                    Toggle("只看材料异常", isOn: $store.onlyAnomaly)
                        .tint(Theme.brand)
                } footer: {
                    Text("异常 = 材料格中出现「漏签 / 未按手印 / 签错」等标记")
                }
            }
            .searchable(text: $regionQuery, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索区域")
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清除") { store.clearFilters() }
                        .disabled(!store.isFiltering)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    /// 可多选的一行：勾选 + 名称 + 条数
    private func toggleRow(_ name: String, count: Int, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn.wrappedValue ? Theme.brand : Color.secondary)
                Text(name.isEmpty ? "（空）" : name).foregroundStyle(.primary)
                Spacer()
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .buttonStyle(.plain)
    }

    private func binding(for name: String, in keyPath: ReferenceWritableKeyPath<Store, Set<String>>) -> Binding<Bool> {
        Binding(
            get: { store[keyPath: keyPath].contains(name) },
            set: { on in
                if on { store[keyPath: keyPath].insert(name) }
                else { store[keyPath: keyPath].remove(name) }
            }
        )
    }
}

// MARK: - 详情

struct RecordDetailView: View {
    @EnvironmentObject var store: Store
    let record: Record
    @State private var showShare = false
    @State private var shareURL: URL?

    private var basic: [(String, String)] {
        [("档案编号", record.seq), ("姓名", record.name), ("区域", record.region),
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
            Section {
                VStack(spacing: 8) {
                    Text(record.name)
                        .font(.title2).fontWeight(.bold)
                    HStack(spacing: 6) {
                        StatusBadge(text: record.stockStatus)
                        if !record.region.isEmpty { Chip(text: record.region, color: Theme.brand) }
                        if !record.cabinet.isEmpty { Chip(text: record.cabinet, color: .brown) }
                    }
                    RatioBar(segments: [
                        (filedPairs.count, .green),
                        (emptyNames.count, .gray),
                    ])
                    .padding(.top, 2)
                    Text("材料已归档 \(filedPairs.count) / \(record.docs.count) 项")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            Section("基本信息") {
                ForEach(basic, id: \.0) { k, v in
                    HStack {
                        Text(k).foregroundStyle(.secondary)
                        Spacer()
                        Text(v).multilineTextAlignment(.trailing).fontWeight(.medium)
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
                        Text(item.value).font(.subheadline).fontWeight(.medium)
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
        .listStyle(.insetGrouped)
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
    @State private var showPicker = false
    @State private var showShare = false
    @State private var shareURL: URL?
    @State private var alertMsg: String?
    @State private var confirmReset = false
    @State private var pendingURL: URL?
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    dataHero
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    Button { showPicker = true } label: {
                        Label("选择 Excel 文件（.xlsx）", systemImage: "square.and.arrow.down")
                    }
                    .disabled(store.importing)

                    Button { importFromDocumentsFolder() } label: {
                        Label("从 App 文件夹导入", systemImage: "folder")
                    }
                    .disabled(store.importing)

                    if store.importing {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在解析…").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("导入")
                } footer: {
                    Text("导入会替换当前数据，原 Excel 不受影响。\n也可以直接在「文件」App 里长按 Excel → 共享 → 债重查询。")
                }

                Section {
                    Button { store.runSelfTest(); showLog = true } label: {
                        Label("运行诊断", systemImage: "stethoscope")
                    }
                    .disabled(store.importing)

                    if !store.importLog.isEmpty {
                        Button { showLog = true } label: {
                            HStack {
                                Label("查看日志（\(store.importLog.count) 行）", systemImage: "doc.text.magnifyingglass")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                } header: {
                    Text("诊断")
                } footer: {
                    if store.importLog.isEmpty {
                        Text("导入失败时先点「运行诊断」，日志会写在这里。")
                    }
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
                        Label("清空数据", systemImage: "trash")
                    }
                    .disabled(store.dataset.records.isEmpty)
                } header: {
                    Text("导出 / 清空")
                }

                Section {
                    Label("搜索只匹配客户姓名", systemImage: "magnifyingglass")
                    Label("筛选支持状态 / 区域 / 材料异常", systemImage: "line.3.horizontal.decrease.circle")
                    Label("数据全部离线，不联网、不上传", systemImage: "lock.shield")
                } header: {
                    Text("说明")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("数据")
            .sheet(isPresented: $showPicker) {
                DocumentPicker { url in
                    store.noteImport("· 选择器已回调")
                    pendingURL = url
                } onCancel: {
                    store.noteImport("· 选择器被取消")
                }
            }
            .sheet(isPresented: $showShare) {
                if let u = shareURL { ShareSheet(items: [u]) }
            }
            .sheet(isPresented: $showLog) {
                LogSheet(lines: store.importLog)
            }
            .onChange(of: pendingURL) { u in
                guard let u else { return }
                pendingURL = nil
                // 等选择器完全收起再处理，避免和动画抢帧
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    store.importFile(at: u)
                }
            }
            .onChange(of: store.importMessage) { m in
                guard let m else { return }
                notify(m)
                store.importMessage = nil
            }
            .alert("导入", isPresented: Binding(
                get: { alertMsg != nil },
                set: { if !$0 { alertMsg = nil } }
            )) {
                Button("好", role: .cancel) { alertMsg = nil }
            } message: {
                Text(alertMsg ?? "")
            }
            .confirmationDialog("清空数据？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("清空", role: .destructive) { store.resetToEmpty() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("当前导入的数据将被删除，回到空列表。原 Excel 不受影响。")
            }
        }
    }

    private var dataHero: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                StatTile(value: "\(store.dataset.records.count)", label: "记录条数",
                         color: Theme.brand, systemImage: "tablecells")
                StatTile(value: store.isCustomData ? "已导入" : "未导入", label: "数据来源",
                         color: store.isCustomData ? .green : .secondary, systemImage: "tray.full")
            }
            if !store.isCustomData {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle").font(.caption2)
                    Text("还没有数据，用下面任一方式导入 Excel").font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !store.dataset.source.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text").font(.caption2)
                        Text(store.dataset.source)
                            .font(.caption)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .foregroundStyle(.secondary)
                }
                if !store.dataset.generatedAt.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "clock").font(.caption2)
                        Text("更新于 \(store.dataset.generatedAt)").font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    private func notify(_ msg: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { alertMsg = msg }
    }

    /// 兜底通道：把 .xlsx 放进「文件」App → 我的 iPhone → 债重查询，直接扫这个目录。
    private func importFromDocumentsFolder() {
        guard let url = store.documentsXLSX().first else {
            store.noteImport("· Documents 里没有 .xlsx")
            notify("App 文件夹里没有 .xlsx。\n把 Excel 放进「文件」App → 我的 iPhone → 债重查询，再点这里。")
            return
        }
        store.importFile(at: url)
    }
}

/// 诊断日志全屏页，方便长按全选复制
struct LogSheet: View {
    let lines: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if lines.isEmpty {
                        Text("还没有日志。点「运行诊断」生成。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(color(for: line))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
                .textSelection(.enabled)
            }
            .navigationTitle("诊断日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        UIPasteboard.general.string = lines.joined(separator: "\n")
                    } label: {
                        Label("复制全部", systemImage: "doc.on.doc")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("✗") { return .red }
        if line.hasPrefix("✓") { return .green }
        return .secondary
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

    private var totals: (Int, Int, Int) {
        (stats.reduce(0) { $0 + $1.total },
         stats.reduce(0) { $0 + $1.inStock },
         stats.reduce(0) { $0 + $1.closed })
    }

    var body: some View {
        NavigationStack {
            List {
                if stats.isEmpty {
                    Section {
                        EmptyHint(icon: "chart.pie", title: "暂无统计数据",
                                  message: "到「数据」页导入 Excel 后这里会按区域汇总")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } else {
                    Section {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                StatTile(value: "\(stats.count)", label: "区域",
                                         color: Theme.brand, systemImage: "map")
                                StatTile(value: "\(totals.0)", label: "总记录",
                                         color: .indigo, systemImage: "person.2.fill")
                                StatTile(value: "\(totals.1)", label: "在库",
                                         color: .green, systemImage: "shippingbox.fill")
                                StatTile(value: "\(totals.2)", label: "已结清",
                                         color: .gray, systemImage: "checkmark.seal.fill")
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    Section("按区域") {
                        ForEach(stats) { s in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(s.region).font(.subheadline).fontWeight(.medium)
                                    Spacer()
                                    Text("\(s.total)").font(.subheadline).fontWeight(.semibold)
                                }
                                RatioBar(segments: [
                                    (s.inStock, .green),
                                    (s.closed, .gray),
                                    (max(0, s.total - s.inStock - s.closed), .orange),
                                ], height: 5)
                                HStack(spacing: 10) {
                                    Label("在库 \(s.inStock)", systemImage: "shippingbox")
                                        .foregroundStyle(.green)
                                    Label("结清 \(s.closed)", systemImage: "checkmark.seal")
                                        .foregroundStyle(.secondary)
                                }
                                .font(.caption2)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if !store.dataset.source.isEmpty {
                    Section {
                        Text("数据源：\(store.dataset.source)\n更新时间：\(store.dataset.generatedAt)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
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
