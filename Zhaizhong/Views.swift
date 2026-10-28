import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $store.tab) {
            RecordListView()
                .tabItem { Label("查询", systemImage: "list.bullet.rectangle") }
                .badge(store.anomalyCount)
                .tag(0)
            RegionStatsView()
                .tabItem { Label("区域", systemImage: "chart.bar.xaxis") }
                .tag(1)
            DataView()
                .tabItem { Label("数据", systemImage: "externaldrive") }
                .tag(2)
        }
        .tint(Theme.accent)
        // @StateObject 初始化早于窗口连接，此时设置外观是空操作：
        // 在界面出现 / 回到前台时补一次，免得保存的深色被系统浅色盖掉。
        .onAppear { store.applyAppearance() }
        .onChange(of: scenePhase) { p in
            if p == .active { store.applyAppearance() }
        }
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

    var body: some View {
        NavigationStack(path: $path) {
            content
                .background { Theme.panel.ignoresSafeArea() }
                .navigationTitle("合同档案")
                .navigationBarTitleDisplayMode(.inline)
                // 搜索栏 + 状态快筛固定顶部，不随列表滚动
                .safeAreaInset(edge: .top, spacing: 0) { topBar }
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

    @ViewBuilder
    private var content: some View {
        if store.dataset.records.isEmpty {
            ScrollView {
                EmptyHint(icon: "tray.and.arrow.down",
                          title: "还没有数据",
                          message: "到「数据」页导入 Excel，或把表格共享给本 App")
                    .padding(.top, 24)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 9) {
                    StatStrip()
                        .padding(.horizontal, 16)
                        .padding(.top, 6)

                    if store.results.isEmpty {
                        EmptyHint(icon: "magnifyingglass",
                                  title: "没有匹配记录",
                                  message: store.isFiltering
                                    ? "换个姓名/编号或清除筛选试试"
                                    : "输入姓名、档案编号或合同编号开始搜索")
                    } else {
                        resultHeader

                        ForEach(store.results) { r in
                            Button { path.append(r) } label: {
                                FeedRow(record: r).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var resultHeader: some View {
        HStack(spacing: 8) {
            Text(store.isFiltering ? "筛选结果" : "全部")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Text("\(store.results.count)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 6)
            if store.isFiltering {
                Button { store.clearFilters() } label: {
                    Text("清除筛选")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 13)
        .padding(.bottom, 1)
    }

    private var topBar: some View {
        VStack(spacing: 0) {
            commandBar
            if !store.dataset.records.isEmpty {
                FilterChips().padding(.top, 2).padding(.bottom, 10)
            }
        }
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 0.5)
        }
    }

    /// 命令栏：搜索（固定顶栏）
    private var commandBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(store.query.isEmpty ? Theme.faint : Theme.accent)
            TextField("搜索姓名或档案编号", text: $store.query)
                .font(.system(size: 14.5))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !store.query.isEmpty {
                Button { store.query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(store.query.isEmpty ? Theme.line : Theme.accent.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
        .animation(.easeOut(duration: 0.15), value: store.query.isEmpty)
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

struct DocItem: Identifiable {
    let id: Int
    let name: String
    let value: String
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
                        .tint(Theme.accent)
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
            HStack(spacing: 10) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn.wrappedValue ? Theme.accent : Color.secondary)
                Text(name.isEmpty ? "（空）" : name).foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text("\(count)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            // 整行可点：撑满宽度 + 44pt 最小高度
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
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

/// 详情页一行「名称 —— 值」
private struct DocLine: View {
    let name: String
    let value: String
    var color: Color = Theme.sub
    var isLast: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(Theme.card)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 0.5).padding(.leading, 14)
            }
        }
    }
}

/// 可折叠小节标题（点击展开/收起）
private struct CollapsibleHead: View {
    let text: String
    @Binding var open: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
        } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.red.opacity(0.55)).frame(width: 3, height: 12)
                Text(text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.red)
                    .textCase(.uppercase)
                    .kerning(0.4)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.faint)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 7)
    }
}

struct RecordDetailView: View {
    @EnvironmentObject var store: Store
    let record: Record
    @State private var showShare = false
    @State private var shareURL: URL?
    @State private var heroHidden = false
    @State private var showMissing = false

    /// 导航栏标题：hero 划出后显示姓名，超过 6 字截断
    private var navTitle: String {
        let n = record.name
        return n.count > 6 ? String(n.prefix(6)) + "…" : n
    }

    /// 卡片 2×2 网格字段（档案编号/在库状态/柜子在首行；档案状态收在卡片末行）
    private var infoItems: [(String, String)] {
        [("区域", record.region), ("按揭员", record.agent),
         ("区域总", record.regionHead), ("进件时间", record.intakeDate)]
            .filter { !$0.1.isEmpty }
    }

    /// 异常材料（漏签/未按手印/错）—— 排在已归档材料之后
    private var anomalyItems: [(name: String, value: String)] {
        zip(DocCatalog.names, record.docs).compactMap { name, val in
            DocCatalog.isAnomaly(val) ? (name, val) : nil
        }
    }

    /// 未归档（缺件）—— 排在最后
    private var missingItems: [(name: String, value: String)] {
        zip(DocCatalog.names, record.docs).compactMap { name, val in
            (!DocCatalog.isFiled(val) && !DocCatalog.isAnomaly(val)) ? (name, "") : nil
        }
    }

    private var filedPairs: [DocItem] {
        zip(DocCatalog.names, record.docs)
            .enumerated()
            .filter { DocCatalog.isFiled($0.element.1) && !DocCatalog.isAnomaly($0.element.1) }
            .map { DocItem(id: $0.offset, name: $0.element.0, value: $0.element.1) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SectionLabel(text: "基本信息")

                RecordHeaderCard(record: record, items: infoItems, fileStatus: record.fileStatus)
                    .background(alignment: .bottom) {
                        // UIKit 探针：紧贴绿卡底边，KVO 监听滚动。dist<0 即整卡划出。
                        ScrollProbe(onChange: { d in
                            DispatchQueue.main.async {
                                let hidden = d < 0
                                if hidden != heroHidden { heroHidden = hidden }
                            }
                        })
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)

                SectionLabel(text: "已归档材料", count: "\(filedPairs.count) 项")
                VStack(spacing: 0) {
                    if filedPairs.isEmpty {
                        Text("无")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 11).padding(.horizontal, 14)
                    }
                    ForEach(Array(filedPairs.enumerated()), id: \.element.id) { i, item in
                        DocLine(name: item.name, value: item.value, isLast: i == filedPairs.count - 1)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 16)

                if !anomalyItems.isEmpty {
                    SectionLabel(text: "异常材料", count: "\(anomalyItems.count) 项", warn: true)
                    VStack(spacing: 0) {
                        ForEach(Array(anomalyItems.enumerated()), id: \.offset) { i, item in
                            DocLine(name: item.name, value: item.value, color: Theme.amber,
                                    isLast: i == anomalyItems.count - 1)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.amber.opacity(0.35), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                }

                if !missingItems.isEmpty {
                    CollapsibleHead(text: "缺件 · \(missingItems.count) 项", open: $showMissing)

                    if showMissing {
                        VStack(spacing: 0) {
                            ForEach(Array(missingItems.enumerated()), id: \.offset) { i, item in
                                DocLine(name: item.name, value: "未归档", color: Theme.red,
                                        isLast: i == missingItems.count - 1)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.line, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .background { Theme.panel.ignoresSafeArea() }
        .navigationTitle(heroHidden ? navTitle : "客户详情")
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
            ScrollView {
                VStack(spacing: 0) {
                    hero
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                    SectionLabel(text: "当前数据集")
                    datasetCard

                    SectionLabel(text: "工具")
                    toolsCard

                    SectionLabel(text: "外观")
                    appearanceCard

                    SectionLabel(text: "说明")
                    notesCard
                }
                .padding(.bottom, 28)
            }
            .background { Theme.panel.ignoresSafeArea() }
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

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "tablecells")
                    .font(.system(size: 9, weight: .bold))
                Text("EXCEL 名单")
                    .font(.system(size: 10, weight: .bold))
                    .kerning(0.8)
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(store.dataset.records.count)")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text("条记录")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
            }
            .padding(.top, 13)

            Text(store.isCustomData
                 ? "已导入，往下可查看来源与更新时间"
                 : "还没有数据，用下面的按钮导入 Excel")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
                .padding(.top, 3)

            HStack(spacing: 8) {
                Button { showPicker = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                        Text("选择 Excel 文件")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.accentDeep)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(store.importing)

                Button { store.runSelfTest(); showLog = true } label: {
                    Image(systemName: "stethoscope")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 40)
                        .background(.white.opacity(0.18),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(.white.opacity(0.26), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(store.importing)
            }
            .padding(.top, 15)

            if store.importing {
                HStack(spacing: 7) {
                    ProgressView().tint(.white).scaleEffect(0.8)
                    Text("正在解析…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.top, 11)
            }
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
    }

    // MARK: 卡片

    private var datasetCard: some View {
        VStack(spacing: 0) {
            infoRow("数据来源", store.dataset.source.isEmpty ? "—" : store.dataset.source, truncate: true)
            divider
            infoRow("更新时间", store.dataset.generatedAt.isEmpty ? "—" : store.dataset.generatedAt)
            divider
            infoRow("记录条数", "\(store.dataset.records.count) 条")
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var toolsCard: some View {
        VStack(spacing: 0) {
            actionRow("导入 Excel 文件", icon: "square.and.arrow.down",
                      tint: Theme.accent, disabled: store.importing) { showPicker = true }
            divider
            actionRow("运行诊断", icon: "stethoscope", tint: Theme.amber,
                      trailing: store.importLog.isEmpty ? nil : "\(store.importLog.count) 行",
                      disabled: store.importing) {
                store.runSelfTest()
                showLog = true
            }
            if !store.importLog.isEmpty {
                divider
                actionRow("查看日志", icon: "doc.text.magnifyingglass", tint: Theme.sub) {
                    showLog = true
                }
            }
            divider
            actionRow("导出全部", icon: "square.and.arrow.up", tint: Theme.accent,
                      trailing: "\(store.dataset.records.count) 条",
                      disabled: store.dataset.records.isEmpty) { exportAll() }
            divider
            actionRow("清空数据", icon: "trash", tint: Theme.red,
                      disabled: store.dataset.records.isEmpty) { confirmReset = true }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var appearanceCard: some View {
        Picker("外观模式", selection: $store.appearance) {
            Text("跟随系统").tag(0)
            Text("浅色").tag(1)
            Text("深色").tag(2)
        }
        .pickerStyle(.segmented)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            note("magnifyingglass", "搜索匹配姓名、档案编号或合同编号")
            note("line.3.horizontal.decrease.circle", "筛选支持状态 / 区域 / 材料异常")
            note("lock.shield", "数据全部离线，不联网、不上传")
            note("folder.badge.questionmark", "名单存在应用私有目录，不在「文件」App 里显示")
            note("square.and.arrow.up.on.square", "也可以把 Excel 共享给本 App 直接导入")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    // MARK: 零件

    private var divider: some View {
        Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 0.5).padding(.leading, 14)
    }

    private func infoRow(_ k: String, _ v: String, truncate: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(k).font(.system(size: 13)).foregroundStyle(Theme.sub)
            Spacer(minLength: 8)
            Text(v)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(truncate ? .middle : .tail)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private func note(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(Theme.faint)
                .frame(width: 16)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func actionRow(_ title: String, icon: String, tint: Color,
                           trailing: String? = nil, disabled: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(disabled ? Theme.faint : tint)
                    .frame(width: 27, height: 27)
                    .background((disabled ? Theme.faint : tint).opacity(0.11),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(disabled ? Theme.faint : Theme.ink)
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.faint.opacity(0.6))
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: 动作

    private func exportAll() {
        do {
            shareURL = try store.exportURL(records: store.dataset.records)
            showShare = true
        } catch {
            notify("导出失败：" + error.localizedDescription)
        }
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

    private var stats: [RegionStat] { store.regionStats }

    private var totals: (all: Int, inStock: Int, closed: Int, other: Int) {
        let all = stats.reduce(0) { $0 + $1.total }
        let inStock = stats.reduce(0) { $0 + $1.inStock }
        let closed = stats.reduce(0) { $0 + $1.closed }
        return (all, inStock, closed, max(0, all - inStock - closed))
    }

    private var maxTotal: Int { max(1, stats.first?.total ?? 1) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if stats.isEmpty {
                    EmptyHint(icon: "chart.bar.xaxis",
                              title: "暂无统计数据",
                              message: "到「数据」页导入 Excel 后这里会按区域汇总")
                        .padding(.top, 24)
                } else {
                    VStack(spacing: 0) {
                        totalCard
                            .padding(.horizontal, 16)
                            .padding(.top, 8)

                        SectionLabel(text: "区域分布",
                                     count: "共 \(stats.count) 个区域")

                        rankCard

                        if !store.dataset.source.isEmpty {
                            Text("数据源：\(store.dataset.source)\n更新于 \(store.dataset.generatedAt)")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.faint)
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20)
                                .padding(.top, 16)
                        }
                    }
                    .padding(.bottom, 28)
                }
            }
            .background { Theme.panel.ignoresSafeArea() }
            .navigationTitle("区域统计")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("区域档案总量")
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(0.4)
                        .foregroundStyle(Theme.faint)
                    Text("\(totals.all)")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 6)
                Donut(colors: [Theme.accent, Theme.sub, Theme.amber],
                      values: [totals.inStock, totals.closed, totals.other],
                      lineWidth: 11)
                    .frame(width: 66, height: 66)
            }

            StackedBar(segments: [(Theme.accent, totals.inStock),
                                  (Theme.sub, totals.closed),
                                  (Theme.amber, totals.other)],
                       height: 7)
                .padding(.top, 15)

            HStack(spacing: 14) {
                legend("在库", totals.inStock, Theme.accent)
                legend("已结清", totals.closed, Theme.sub)
                legend("其他", totals.other, Theme.amber)
                Spacer(minLength: 0)
            }
            .padding(.top, 10)

            if let top = stats.first {
                Divider().overlay(Theme.line).padding(.top, 13)
                Button {
                    store.regionFilter = [top.region]
                    store.statusFilter = []
                    store.onlyAnomaly = false
                    store.tab = 0
                } label: {
                    HStack(spacing: 8) {
                        Text("最大区域")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.sub)
                        Text(top.region)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 6)
                        Text("\(top.total) 条")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                        HStack(spacing: 2) {
                            Text("查看")
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    }
                    .padding(.top, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
    }

    private var rankCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(stats.prefix(15).enumerated()), id: \.element.id) { idx, s in
                RankRow(rank: idx + 1,
                        label: s.region,
                        value: s.total,
                        maxValue: maxTotal,
                        percent: totals.all > 0 ? Double(s.total) / Double(totals.all) : 0) {
                    store.regionFilter = [s.region]
                    store.statusFilter = []
                    store.onlyAnomaly = false
                    store.tab = 0
                }
                if idx < min(15, stats.count) - 1 {
                    Rectangle().fill(Theme.line.opacity(0.7)).frame(height: 0.5)
                        .padding(.leading, 24)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private func legend(_ name: String, _ n: Int, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(name)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.sub)
            Text("\(n)")
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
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
