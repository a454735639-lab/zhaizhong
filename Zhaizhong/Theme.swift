import SwiftUI
import UIKit

// MARK: - 配色（第二版：深底 + 墨绿）

enum Theme {
    /// 全局液态玻璃开关：Store 置位（默认关，数据页可开）
    static var glass = false

    /// 深色模式下提亮，保证在深底上可读（WCAG AA 4.5:1）
    static let accent = dyn(light: (0.055, 0.624, 0.431), dark: (0.20, 0.83, 0.60))   // #0e9f6e
    static let accentSoft = dyn(light: (0.086, 0.71, 0.514), dark: (0.30, 0.88, 0.68)) // #15b583
    // 实色底（玻璃关 / 对比兜底）
    static let panelSolid = Color(uiColor: .systemGroupedBackground)
    static let cardSolid = Color(uiColor: .secondarySystemGroupedBackground)
    // 玻璃底：半透明主题色，alpha 兜住正文对比度（浅白 / 深近黑）——「防瞎眼底色」
    static let glassBase = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.10, green: 0.12, blue: 0.15, alpha: 0.62)
        : UIColor(red: 1, green: 1, blue: 1, alpha: 0.62) })
    // 玻璃面板：背后有可折射的柔和渐变
    static let glassPanel = LinearGradient(
        colors: [dyn(light: (0.85, 0.95, 0.90), dark: (0.05, 0.08, 0.08)),
                 dyn(light: (0.99, 0.99, 0.99), dark: (0.02, 0.04, 0.05))],
        startPoint: .top, endPoint: .bottom)
    // 折射高光（顶部进光）+ 玻璃描边 + 阴影
    static let glassSpec = LinearGradient(colors: [Color.white.opacity(0.55), .clear],
                                          startPoint: .topLeading, endPoint: .bottom)
    static let glassRim = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor.white.withAlphaComponent(0.16)
        : UIColor.white.withAlphaComponent(0.9) })
    static let glassShadow = Color(red: 0.05, green: 0.12, blue: 0.12).opacity(0.22)
    // 卡片 / 面板底色：玻璃开 → 半透明 + 折射，关 → 实色（无需改调用点）
    static var card: Color { glass ? glassBase : cardSolid }
    static var panel: AnyShapeStyle { glass ? AnyShapeStyle(glassPanel) : AnyShapeStyle(panelSolid) }
    static let line = Color(uiColor: .separator).opacity(0.4)
    /// 深色模式下改用浅色，否则落在深灰卡片上看不清
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.92, green: 0.95, blue: 0.94, alpha: 1)
        : UIColor(red: 0.08, green: 0.17, blue: 0.14, alpha: 1) })
    static let sub = Color(uiColor: .tertiaryLabel)
    static let amber = dyn(light: (0.91, 0.57, 0.16), dark: (1.0, 0.70, 0.30))
    static let red = dyn(light: (0.85, 0.33, 0.29), dark: (1.0, 0.45, 0.42))

    /// 亮/暗两套 RGB 的 UIColor 动态色
    private static func dyn(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1)
            : UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1) })
    }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentSoft], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 在库状态 → 颜色
enum StatusColor {
    static func color(_ s: String) -> Color {
        switch s {
        case "在库": return Theme.accent
        case "已结清": return Theme.sub
        case "解约", "解约或贷后": return Theme.red
        case "贷后", "已转贷后": return Theme.amber
        default: return Theme.sub
        }
    }
}

extension View {
    func card(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .glassSurface(radius: 12)
    }
}

// MARK: - 液态玻璃表面

/// 液态玻璃表面：折射 material + 半透明主题底（防瞎眼底色）+ 顶部进光 + 描边 + 阴影；
/// 玻璃关 → 退回实色卡片（带细线描边）。
struct GlassSurface: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        if Theme.glass {
            content
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.glassBase))
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.glassSpec).allowsHitTesting(false))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.glassRim, lineWidth: 1))
                .compositingGroup()
                .shadow(color: Theme.glassShadow, radius: 8, y: 4)
        } else {
            content
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.cardSolid))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
    }
}
extension View {
    /// 玻璃表面（玻璃关 → 实色卡片）
    func glassSurface(radius: CGFloat = 12) -> some View { modifier(GlassSurface(radius: radius)) }
    /// 只在玻璃开时叠加折射高光 / 描边 / 阴影（玻璃关时是 identity，可放心到处贴）
    @ViewBuilder
    func glassTrim(radius: CGFloat = 12) -> some View {
        if Theme.glass {
            self
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.glassSpec).allowsHitTesting(false))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.glassRim, lineWidth: 1))
                .compositingGroup()
                .shadow(color: Theme.glassShadow, radius: 8, y: 4)
        } else {
            self
        }
    }

    /// 列表行专用表面：只保留底色 + 描边，**不叠 material / compositingGroup / shadow**。
    ///
    /// 列表里每一行都挂 `.ultraThinMaterial`（对背景做实时模糊采样）+
    /// `.compositingGroup()`（强制离屏合成）+ `.shadow`（再一层离屏模糊），
    /// 是最典型的 iOS 滚动掉帧写法 —— 行数随数据增长，而一屏就有十几行。
    /// 真正的玻璃留给顶栏、统计条、详情 hero 这些数量固定、不随滚动复制的元素。
    ///
    /// 玻璃关闭时，本方法与 `glassSurface` 的实色分支完全等价。
    func rowSurface(radius: CGFloat = 16) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.glass ? Theme.glassRim : Theme.line, lineWidth: 1))
    }
}

// MARK: - 状态点 / 快筛 chips

struct StatusDot: View {
    let status: String
    var body: some View {
        Circle().fill(StatusColor.color(status)).frame(width: 8, height: 8)
    }
}

struct FilterChips: View {
    @EnvironmentObject var store: Store

    var body: some View {
        // 只有 4 个 chip，不用横向滚动 —— 放在 ScrollView 里会导致「第一下点击被滚动吃掉」
        HStack(spacing: 7) {
            chip("全部", n: store.dataset.records.count, on: !store.isFiltering && store.query.isEmpty) {
                store.clearFilters()
            }
            statusChip("在库")
            statusChip("已结清")
            chip("异常", n: store.anomalyCount, on: store.onlyAnomaly) { store.onlyAnomaly.toggle() }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private func statusChip(_ s: String) -> some View {
        let on = store.statusFilter.contains(s)
        let n = store.statusCounts.first { $0.0 == s }?.1 ?? 0
        return chip(s, n: n, on: on) {
            if on { store.statusFilter.remove(s) } else { store.statusFilter.insert(s) }
        }
    }

    private func chip(_ label: String, n: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label).font(.footnote.weight(on ? .semibold : .regular))
                Text("\(n)").font(.caption2).opacity(0.6)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .frame(minHeight: 38)
            .background(on ? Theme.accent : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(on ? .white : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 统计条

struct StatStrip: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 0) {
            cell("在库", "\(store.inStockCount)", Theme.accent)
            divider
            cell("已结清", "\(store.closedCount)", Theme.sub)
            divider
            cell("材料异常", "\(store.anomalyCount)", Theme.amber)
        }
        .glassSurface(radius: 12)
    }

    private var divider: some View { Rectangle().fill(Theme.line).frame(width: 1, height: 30) }

    private func cell(_ k: String, _ v: String, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.title3.weight(.bold)).foregroundStyle(c).monospacedDigit()
            Text(k).font(.caption2).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
}

// MARK: - 清单行

struct FeedRow: View {
    let record: Record

    /// 全部预计算，滚动时零扫描
    private var anomaly: Int { record.anomalyCount }
    private var lineContract: String { record.lineContract }
    private var line2: String { record.line2 }
    private var line3: String { record.line3 }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(record.name).font(.subheadline.weight(.semibold))
                    Text(record.stockStatus)
                        .font(.caption2).fontWeight(.semibold)
                        .foregroundStyle(StatusColor.color(record.stockStatus))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(
                            StatusColor.color(record.stockStatus).opacity(0.12),
                            in: Capsule()
                        )
                }
                if !lineContract.isEmpty {
                    Text(lineContract).font(.caption2).foregroundStyle(Theme.sub).lineLimit(1)
                }
                if !line2.isEmpty {
                    Text(line2).font(.caption2).foregroundStyle(Theme.sub).lineLimit(1)
                }
                if !line3.isEmpty {
                    Text(line3).font(.caption2).foregroundStyle(Theme.sub).lineLimit(1)
                }
            }
            Spacer()
            if anomaly > 0 {
                Text("异常 \(anomaly)")
                    .font(.caption2).fontWeight(.semibold)
                    .foregroundStyle(Theme.red)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.red.opacity(0.10), in: Capsule())
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .rowSurface(radius: 16)
    }
}

// MARK: - 环形图

struct Donut: View {
    let colors: [Color]
    let values: [Int]
    var lineWidth: CGFloat = 14

    private var total: Int { max(1, values.reduce(0, +)) }

    private var arcs: [(Color, Double, Double)] {
        var out: [(Color, Double, Double)] = []
        var acc = 0.0
        for i in colors.indices {
            let start = acc / Double(total)
            acc += Double(values[i])
            out.append((colors[i], start, acc / Double(total)))
        }
        return out
    }

    var body: some View {
        ZStack {
            ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                if a.2 - a.1 > 0 {
                    Circle()
                        .trim(from: a.1, to: a.2)
                        .stroke(a.0, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
            Text("\(total)").font(.title3.weight(.bold)).foregroundStyle(Theme.ink)
            Text("共").font(.caption2).foregroundStyle(Theme.sub).offset(y: 16)
        }
    }
}

// MARK: - 排名条

struct RankRow: View {
    let label: String
    let value: Int
    let maxValue: Int
    var action: (() -> Void)? = nil

    private var fill: Double { maxValue > 0 ? Double(value) / Double(maxValue) : 0 }

    var body: some View {
        HStack(spacing: 9) {
            Text(label).font(.subheadline.weight(.semibold)).frame(width: 52, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line.opacity(0.5))
                    Capsule().fill(Theme.accentGradient).frame(width: max(4, g.size.width * fill))
                }
            }
            .frame(height: 9)
            Text("\(value)").font(.caption.weight(.semibold)).foregroundStyle(Theme.sub)
                .frame(width: 36, alignment: .trailing).monospacedDigit()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { action?() }
        .opacity(action == nil ? 1 : 1)
    }
}

// MARK: - 详情 hero / 缺件 / 信息网格

struct RecordHeaderCard: View {
    let record: Record
    /// 网格字段（不含档案状态）
    let items: [(String, String)]
    /// 底部整行的档案状态
    var fileStatus: String = ""

    var body: some View {
        VStack(spacing: 0) {
            // 第一层：姓名 + 在库状态（状态靠右）
            HStack(alignment: .center, spacing: 8) {
                Text(record.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if !record.stockStatus.isEmpty {
                    Text(record.stockStatus)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(.white)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 14).padding(.top, 12)

            // 第二层：档案编号 + 柜（跟随姓名这一信息组）
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                if !record.seq.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("档案编号").font(.system(size: 12)).foregroundStyle(.white.opacity(0.78))
                        Text(record.seq).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                }
                if !record.cabinet.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("柜").font(.system(size: 12)).foregroundStyle(.white.opacity(0.78))
                        Text(record.cabinet).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 11)

            Rectangle()
                .fill(.white.opacity(0.18))
                .frame(height: 1)
                .padding(.horizontal, 14)

            // 2×2 网格：区域 / 按揭员 / 区域总 / 进件时间
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14),
                                GridItem(.flexible(), spacing: 14)],
                      alignment: .leading, spacing: 9) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(it.0)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.88))
                        Text(it.1.isEmpty ? "—" : it.1)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)

            // 末行整行：档案状态
            if !fileStatus.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("档案状态")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.88))
                    Text(fileStatus)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.top, 7).padding(.bottom, 11)
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 14)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(heroBackground)
    }

    /// 玻璃开：材质折射垫在墨绿渐变下；关：实色渐变（原样）
    @ViewBuilder
    private var heroBackground: some View {
        if Theme.glass {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.accent.opacity(0.92), Theme.accentSoft.opacity(0.86)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .allowsHitTesting(false)
                )
                .glassTrim(radius: 12)
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.accentGradient)
        }
    }
}

// MARK: - 空状态

struct EmptyHint: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.accentSoft.opacity(0.7))
            Text(title).font(.headline)
            Text(message)
                .font(.footnote).foregroundStyle(Theme.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 24)
    }
}
