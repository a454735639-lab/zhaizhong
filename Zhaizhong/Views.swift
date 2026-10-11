import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            RecordListView()
                .tabItem { Label("查询", systemImage: "magnifyingglass") }
            RegionStatsView()
                .tabItem { Label("区域", systemImage: "chart.bar") }
        }
    }
}

// MARK: - 列表

struct RecordListView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Record] = []
    @State private var showFilters = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.results.isEmpty {
                    ContentUnavailableViewCompat(
                        title: "没有匹配记录",
                        message: store.dataset.records.isEmpty ? "数据文件未加载" : "换个关键词或清除筛选"
                    )
                    .listRowSeparator(.hidden)
                }
                ForEach(store.results) { r in
                    NavigationLink(value: r) { RecordRow(record: r) }
                }
            }
            .listStyle(.plain)
            .navigationTitle("债重查询")
            .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "姓名 / 区域 / 按揭员 / 柜子编号")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFilters = true
                    } label: {
                        Image(systemName: store.isFiltering
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Text("\(store.results.count) / \(store.dataset.records.count)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationDestination(for: Record.self) { RecordDetailView(record: $0) }
            .sheet(isPresented: $showFilters) { FilterSheet() }
        }
    }
}

struct RecordRow: View {
    let record: Record

    private var filed: Int {
        record.docs.filter { DocCatalog.isFiled($0) && !DocCatalog.isAnomaly($0) }.count
    }
    private var anomalies: Int {
        record.docs.filter(DocCatalog.isAnomaly).count
    }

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
    let record: Record

    private var basic: [(String, String)] {
        [("序号", record.seq), ("姓名", record.name), ("区域", record.region),
         ("按揭员", record.agent), ("区域总", record.regionHead),
         ("在库状态", record.stockStatus), ("进件时间", record.intakeDate),
         ("档案状态", record.fileStatus), ("柜子编号", record.cabinet),
         ("结清日期", record.settleDate)]
            .filter { !$0.1.isEmpty }
    }

    private var filled: [String] { record.docs.filter { DocCatalog.isFiled($0) } }
    private var filedPairs: [DocItem] {
        zip(DocCatalog.names, record.docs)
            .enumerated()
            .filter { DocCatalog.isFiled($0.element.1) }
            .map { DocItem(id: $0.offset, name: $0.element.0, value: $0.element.1) }
    }
    private var emptyNames: [String] {
        zip(DocCatalog.names, record.docs).filter { !DocCatalog.isFiled($0.1) }.map { $0.0 }
    }
    private var empty: [String] { emptyNames }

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

            Section("已归档材料 · \(filled.count) 项") {
                if filled.isEmpty { Text("无").foregroundStyle(.secondary) }
                ForEach(filedPairs) { item in
                    HStack {
                        Text(item.name).font(.subheadline)
                        Spacer()
                        Text(item.value).font(.subheadline)
                            .foregroundStyle(DocCatalog.isAnomaly(item.value) ? .orange : .secondary)
                    }
                }
            }

            Section("未归档 · \(empty.count) 项") {
                if empty.isEmpty { Text("无").foregroundStyle(.secondary) }
                ForEach(empty, id: \.self) { n in
                    Text(n).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(record.name.isEmpty ? "记录" : record.name)
        .navigationBarTitleDisplayMode(.inline)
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
                    Text("数据源：\(store.dataset.source)\n导出时间：\(store.dataset.generatedAt)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("区域统计")
        }
    }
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
