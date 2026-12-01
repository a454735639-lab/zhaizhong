import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var scenePhase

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
        .tint(Theme.accent)
        // @StateObject 初始化早于窗口连接，此时设置外观是空操作：
        // 在界面出现 / 回到前台时补一次，免得保存的深色被系统浅色盖掉。
        .onAppear { store.applyAppearance() }
        .onChange(of: scenePhase) { p in
            if p == .active { store.applyAppearance() }
            // 退到后台就清掉导出的临时 xlsx（里面是全量客户名单）
            if p == .background { store.cleanupExports() }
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
                        StatStrip()
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    if store.results.isEmpty {
                        Section {
                            EmptyHint(icon: "magnifyingglass",
                                      title: "没有匹配记录",
                                      message: store.isFiltering ? "换个姓名/编号或清除筛选试试" : "输入姓名、档案编号或合同编号开始搜索")
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } else {
                        Section {
                            ForEach(store.results) { r in
                                Button { path.append(r) } label: {
                                    FeedRow(record: r).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                            }
                        } header: {
                            Text(store.isFiltering ? "筛选结果 \(store.results.count) 条" : "全部 \(store.results.count) 条")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.panel)
            .navigationTitle("合同档案")
            .navigationBarTitleDisplayMode(.inline)
            // 搜索栏 + 状态快筛固定顶部，不随列表滚动
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    commandBar
                    if !store.dataset.records.isEmpty {
                        FilterChips().padding(.vertical, 8)
                    }
                }
                .background(.bar)
            }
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
                if let u = shareURL {
                    ShareSheet(items: [u], onComplete: { store.cleanupExports() })
                }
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

    /// 命令栏：搜索（固定顶栏）
    private var commandBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.accent)
            TextField("搜索姓名或档案编号", text: $store.query)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !store.query.isEmpty {
                Button { store.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.sub)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 16).padding(.vertical, 8)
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
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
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
    var color: Color = .secondary
    var isLast: Bool = false

    var body: some View {
        HStack {
            Text(name).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).fontWeight(.medium).foregroundStyle(color)
        }
        .padding(.vertical, 9).padding(.horizontal, 12)
        .background(Theme.card)
        .overlay(alignment: .bottom) {
            if !isLast { Rectangle().fill(Theme.line).frame(height: 0.5) }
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
            HStack(spacing: 6) {
                Text(text)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.sub)
                    .textCase(.uppercase)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.sub)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color(uiColor: .tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 6)
    }
}

/// 详情页小节标题
private struct SectionHead: View {
    let text: String
    var warn: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if warn {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Theme.red).frame(width: 3, height: 13)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2).foregroundStyle(Theme.red)
            }
            Text(text)
                .font(warn ? .caption.weight(.bold) : .caption.weight(.semibold))
                .foregroundStyle(warn ? Theme.red : Theme.sub)
                .textCase(.uppercase)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 6)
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
                SectionHead(text: "基本信息")

                RecordHeaderCard(record: record, items: infoItems, fileStatus: record.fileStatus)
                    .background(alignment: .bottom) {
                        // UIKit 探针：紧贴绿卡底边，KVO 监听滚动。dist<0 即整卡划出。
                        ScrollProbe(onChange: { d in
                            let hidden = d < 0
                            // 只在跨过阈值时动一次 State：KVO 每帧都回调，
                            // 原来每帧都往主线程投一次 async 是白费
                            if hidden == heroHidden { return }
                            if Thread.isMainThread {
                                heroHidden = hidden
                            } else {
                                DispatchQueue.main.async { heroHidden = hidden }
                            }
                        })
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                SectionHead(text: "已归档材料 · \(filedPairs.count) 项")
                VStack(spacing: 0) {
                    if filedPairs.isEmpty {
                        Text("无").font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 9).padding(.horizontal, 12)
                    }
                    ForEach(Array(filedPairs.enumerated()), id: \.element.id) { i, item in
                        DocLine(name: item.name, value: item.value, isLast: i == filedPairs.count - 1)
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)

                if !anomalyItems.isEmpty {
                    SectionHead(text: "异常材料 · \(anomalyItems.count) 项", warn: true)
                    VStack(spacing: 0) {
                        ForEach(Array(anomalyItems.enumerated()), id: \.offset) { i, item in
                            DocLine(name: item.name, value: item.value, color: Theme.amber,
                                    isLast: i == anomalyItems.count - 1)
                        }
                    }
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.line, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.line, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .background(Theme.panel)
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
            if let u = shareURL {
                ShareSheet(items: [u], onComplete: { store.cleanupExports() })
            }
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

                    if store.importing {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在解析…").foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("导入")
                } footer: {
                    Text("导入会替换当前数据，原 Excel 不受影响。\n也可以直接在「文件」App 里长按 Excel → 共享 → 债重查询。\n（本 App 的文件夹已从「文件」App 隐藏，客户名单不再对外可见。）")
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

                    Button { store.rollback() } label: {
                        Label("回滚到上次导入", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!store.canRollback)
                } header: {
                    Text("导出 / 回滚")
                } footer: {
                    Text(store.canRollback
                         ? "每次导入都会把上一版留档，「回滚」可与当前版本对调。"
                         : "导入成功后这里会多出「回滚到上次导入」，选错文件时能一键恢复。")
                }

                Section {
                    Picker("外观模式", selection: $store.appearance) {
                        Text("跟随系统").tag(0)
                        Text("浅色").tag(1)
                        Text("深色").tag(2)
                    }
                } header: {
                    Text("外观")
                }

                Section {
                    Label("搜索匹配姓名、档案编号或合同编号", systemImage: "magnifyingglass")
                    Label("筛选支持状态 / 区域 / 材料异常", systemImage: "line.3.horizontal.decrease.circle")
                    Label("数据全部离线，不联网、不上传", systemImage: "lock.shield")
                    Label("名单落在受保护目录，锁屏后读不到", systemImage: "lock.doc")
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
                if let u = shareURL {
                    ShareSheet(items: [u], onComplete: { store.cleanupExports() })
                }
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
            // 普通提示与「条数骤降确认」共用同一个 alert：
            // 同一层级挂两个 .alert 会互相顶掉，只能合成一个。
            .alert(alertTitle, isPresented: Binding(
                get: { alertMsg != nil || store.pendingReplace != nil },
                set: { if !$0 { alertMsg = nil } }
            )) {
                if store.pendingReplace != nil {
                    Button("取消", role: .cancel) { store.cancelReplace() }
                    Button("仍然替换", role: .destructive) { store.confirmReplace() }
                } else {
                    Button("好", role: .cancel) { alertMsg = nil }
                }
            } message: {
                if let p = store.pendingReplace {
                    Text("新文件只解析出 \(p.newCount) 条，原有 \(p.oldCount) 条，不到一半。\n如果是选错了文件或工作表，请点「取消」。")
                } else {
                    Text(alertMsg ?? "")
                }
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
            HStack(spacing: 0) {
                heroCell("记录条数", "\(store.dataset.records.count)", Theme.accent)
                heroDivider
                heroCell("数据来源", store.isCustomData ? "已导入" : "未导入",
                         store.isCustomData ? Theme.accent : Theme.sub)
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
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

    private var alertTitle: String {
        store.pendingReplace == nil ? "导入" : "确认替换数据？"
    }

    private var heroDivider: some View {
        Rectangle().fill(Theme.line).frame(width: 1, height: 30)
    }

    private func heroCell(_ k: String, _ v: String, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.title3.weight(.bold)).foregroundStyle(c).monospacedDigit()
            Text(k).font(.caption2).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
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

    private var totals: (Int, Int, Int) {
        (stats.reduce(0) { $0 + $1.total },
         stats.reduce(0) { $0 + $1.inStock },
         stats.reduce(0) { $0 + $1.closed })
    }

    private func legend(_ name: String, _ n: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(name).font(.caption).foregroundStyle(Theme.sub)
            Spacer(minLength: 8)
            Text("\(n)").font(.caption).fontWeight(.semibold)
        }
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
                        VStack(spacing: 12) {
                            HStack(spacing: 16) {
                                Donut(colors: [Theme.accent, Theme.sub, Theme.amber, Theme.red],
                                      values: [totals.1, totals.2,
                                               max(0, totals.0 - totals.1 - totals.2), 0])
                                    .frame(width: 92, height: 92)
                                VStack(alignment: .leading, spacing: 6) {
                                    legend("在库", totals.1, Theme.accent)
                                    legend("已结清", totals.2, Theme.sub)
                                    legend("其他", max(0, totals.0 - totals.1 - totals.2), Theme.amber)
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    Section("区域 Top 10") {
                        ForEach(Array(Array(stats.prefix(10)).enumerated()), id: \.offset) { _, s in
                            RankRow(label: s.region, value: s.total,
                                    maxValue: stats.first?.total ?? 1)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    if let top = stats.first {
                        Section("最大区域 · 点按查看") {
                            Button {
                                // 先清干净再设区域：留着上次的搜索词会跳过去一片空白
                                store.clearFilters()
                                store.regionFilter = [top.region]
                                store.tab = 0
                            } label: {
                                HStack(spacing: 9) {
                                    Text(top.region).font(.headline)
                                    Spacer()
                                    Text("\(top.total)").font(.subheadline).foregroundStyle(Theme.sub)
                                    Text("查看 ›").font(.caption).foregroundStyle(Theme.accent)
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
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
    /// 分享结束（含取消）后回调：用来清掉 tmp 里的导出文件
    var onComplete: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in
            DispatchQueue.main.async { onComplete?() }
        }
        return vc
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
