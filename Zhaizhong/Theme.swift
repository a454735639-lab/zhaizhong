import SwiftUI
import UIKit

// MARK: - 配色
//
// 克制的档案管理配色：墨绿单一强调色 + 中性灰阶。
// 视觉层次一律靠「背景色差」建立，不靠描边和阴影 —— 描边多了会显廉价，
// 也会让小字在细线旁显得更碎。
// 彩色只表达状态与风险，不做装饰。全部动态色，视图里不判断 userInterfaceStyle。

enum Theme {
    // 强调色
    // 大面积色块（hero、主按钮）刻意压淡一档：整屏沉稳靠中性灰，
    // 颜色只在需要表达状态的地方出现。小字另有 accentText，保证对比度。
    static let accent     = dyn(light: (0.102, 0.604, 0.439), dark: (0.290, 0.855, 0.639)) // #1A9A70 / #4ADAA3
    static let accentDeep = dyn(light: (0.184, 0.490, 0.384), dark: (0.102, 0.478, 0.329)) // #2F7D62 / #1A7A54
    /// 小字号专用深绿：白底对比 6.5:1，比 accent 更压得住行内文字
    static let accentText = dyn(light: (0.039, 0.420, 0.294), dark: (0.388, 0.875, 0.690)) // #0A6B4B / #63DFB0

    // 中性（面板 / 卡片 / 内嵌 / 分隔）
    static let panel = dyn(light: (0.937, 0.945, 0.941), dark: (0.043, 0.055, 0.051)) // 页面底
    static let card  = dyn(light: (1.000, 1.000, 1.000), dark: (0.086, 0.102, 0.094)) // 卡片 / 行
    static let inset = dyn(light: (0.953, 0.965, 0.961), dark: (0.118, 0.137, 0.126)) // 内嵌块 / 未选中 chip
    static let line  = dyn(light: (0.890, 0.906, 0.898), dark: (0.180, 0.204, 0.192)) // 分隔线
    /// 极淡的卡边：只用来在深色模式里把卡从底上分出来，浅色几乎不可见
    static let edge  = dynA(light: (0, 0, 0, 0.045), dark: (1, 1, 1, 0.075))

    // 文字
    static let ink   = dyn(light: (0.067, 0.106, 0.090), dark: (0.925, 0.949, 0.937)) // 主
    static let sub   = dyn(light: (0.353, 0.400, 0.376), dark: (0.639, 0.678, 0.655)) // 次
    static let faint = dyn(light: (0.549, 0.592, 0.573), dark: (0.420, 0.455, 0.439)) // 三

    // 语义
    static let amber = dyn(light: (0.851, 0.518, 0.078), dark: (1.000, 0.741, 0.361)) // 贷后 / 待办
    static let amberText = dyn(light: (0.663, 0.388, 0.039), dark: (1.000, 0.741, 0.361)) // #A9630A，小字用
    static let red   = dyn(light: (0.796, 0.227, 0.204), dark: (0.976, 0.459, 0.420)) // 解约 / 异常

    private static func dyn(light: (Double, Double, Double),
                            dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1)
            : UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1) })
    }

    private static func dynA(light: (Double, Double, Double, Double),
                             dark: (Double, Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: dark.3)
            : UIColor(red: light.0, green: light.1, blue: light.2, alpha: light.3) })
    }

    /// 白字压得住的那一档（实心按钮、深底 hero 统一用它）
    static var solid: Color { accentDeep }
}

/// 在库状态 → 颜色
enum StatusColor {
    /// 圆点 / 图表用：保持鲜艳，靠面积小不抢戏
    static func color(_ s: String) -> Color {
        switch s {
        case "在库": return Theme.accent
        case "已结清": return Theme.sub
        case "解约", "解约或贷后": return Theme.red
        case "贷后", "已转贷后": return Theme.amber
        default: return Theme.sub
        }
    }

    /// 小字号状态文字用：比圆点深一档，正文尺寸下也能看清
    static func text(_ s: String) -> Color {
        switch s {
        case "在库": return Theme.accentText
        case "已结清": return Theme.sub
        case "解约", "解约或贷后": return Theme.red
        case "贷后", "已转贷后": return Theme.amberText
        default: return Theme.sub
        }
    }
}

// MARK: - 容器

extension View {
    /// 卡片：留白 + 背景 + 一道几乎看不见的边。不要加重阴影。
    func card(padding: CGFloat = 16, radius: CGFloat = 14) -> some View {
        self
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.edge, lineWidth: 0.5)
            )
    }

    /// 行内分隔线（左侧缩进，避开左内边距）
    func rowDivider(leading: CGFloat = 16) -> some View {
        self.overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 0.5)
                .padding(.leading, leading)
        }
    }
}

// MARK: - 小件

/// 小节标题。用系统分组列表的规格：13pt 半粗、副色，不加竖条、不加字距
/// （中文没有大小写，textCase + kerning 只会让字距看着发虚）。
struct SectionLabel: View {
    let text: String
    var count: String? = nil
    var warn: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(warn ? Theme.red : Theme.sub)
            if let count {
                Text(count)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }
}

/// 三段指标：数字在上、标签在下，中间用发丝线分栏。不使用独立小卡片。
struct StatBar: View {
    let items: [(label: String, value: String, tint: Color)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                VStack(spacing: 2) {
                    Text(it.value)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(it.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(it.label)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)

                if i < items.count - 1 {
                    Rectangle()
                        .fill(Theme.line)
                        .frame(width: 1, height: 28)
                }
            }
        }
        .padding(.vertical, 13)
    }
}

/// 胶囊标签：仅用于详情等低频场景，列表里不用（列表用「色点 + 文字」即可）
struct Pill: View {
    let text: String
    var fg: Color = Theme.sub
    var dot: Bool = false
    var size: CGFloat = 11.5

    var body: some View {
        HStack(spacing: 4) {
            if dot { Circle().fill(fg).frame(width: 5, height: 5) }
            Text(text).font(.system(size: size, weight: .semibold))
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(fg.opacity(0.11), in: Capsule())
        .fixedSize()
    }
}

/// 横向堆叠占比条
struct StackedBar: View {
    let segments: [(Color, Int)]
    var height: CGFloat = 7

    private var total: Int { max(1, segments.reduce(0) { $0 + $1.1 }) }

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, s in
                    if s.1 > 0 {
                        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                            .fill(s.0)
                            .frame(width: max(3, g.size.width * CGFloat(s.1) / CGFloat(total)))
                    }
                }
            }
        }
        .frame(height: height)
    }
}

struct StatusDot: View {
    let status: String
    var body: some View {
        Circle().fill(StatusColor.color(status)).frame(width: 7, height: 7)
    }
}

// MARK: - 快筛 chips

struct FilterChips: View {
    @EnvironmentObject var store: Store

    var body: some View {
        // 只有 4 个 chip，不用横向滚动 —— 放在 ScrollView 里会吃掉第一次点击。
        // 尺寸按最窄机型（375pt，可用 343pt）算过：4 个 chip 合计约 312pt，留 30pt 余量。
        HStack(spacing: 6) {
            chip("全部", n: store.dataset.records.count,
                 on: !store.isFiltering && store.query.isEmpty) {
                store.clearFilters()
            }
            statusChip("在库")
            statusChip("已结清")
            anomalyChip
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

    /// 异常 chip 走 onlyAnomaly，不读 statusFilter。
    /// 文案压到两字：四个 chip 里它最长，用「材料异常」会把第四个挤出屏幕。
    private var anomalyChip: some View {
        chip("异常", n: store.anomalyCount, on: store.onlyAnomaly, warn: true) {
            store.onlyAnomaly.toggle()
        }
    }

    private func chip(_ label: String, n: Int, on: Bool,
                      warn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                    .lineLimit(1)
                Text("\(n)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .opacity(0.55)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 33)
            .background(
                on ? (warn ? Theme.red : Theme.accentDeep) : Theme.inset,
                in: Capsule()
            )
            .foregroundStyle(on ? Color.white : (warn ? Theme.red : Theme.ink))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 清单行

/// 列表行：三段信息，无头像、无胶囊底、无描边。
/// 头像方框在中文长姓名下并不提升识别度，反而和文字抢注意力。
struct FeedRow: View {
    let record: Record

    private var anomaly: Int { record.anomalyCount }

    /// 区域 · 按揭员
    private var meta: String { record.line2 }

    /// 档案编号 · 柜 · 进件日期（Models 里已预拼接，滚动时零拼接开销）
    private var detail: String { record.line3 }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(record.name)
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)

                    if !record.stockStatus.isEmpty {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(StatusColor.color(record.stockStatus))
                                .frame(width: 5.5, height: 5.5)
                            Text(record.stockStatus)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(StatusColor.text(record.stockStatus))
                        }
                        .fixedSize()
                    }

                    Spacer(minLength: 4)
                }

                if !record.lineContract.isEmpty {
                    Text(record.lineContract)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }

                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }

                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.sub.opacity(0.82))
                        .lineLimit(1)
                        // 编号偏长时整体缩放而不是截断，保证「进件日期」始终可见
                        .minimumScaleFactor(0.85)
                }
            }

            if anomaly > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12.5))
                    Text("\(anomaly)")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(Theme.red)
                .fixedSize()
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.faint.opacity(0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - 环形图

/// 环形占比图。中心默认不放数字：小尺寸环的内径装不下 4~5 位数，
/// 且总量在卡片左侧已有更大的字号。
struct Donut: View {
    let colors: [Color]
    let values: [Int]
    var lineWidth: CGFloat = 11
    /// 仅在 ≤3 个字符时使用
    var center: String? = nil

    private var total: Int { max(1, values.reduce(0, +)) }

    private var arcs: [(Color, Double, Double)] {
        var out: [(Color, Double, Double)] = []
        var acc = 0.0
        for i in colors.indices where i < values.count {
            let start = acc / Double(total)
            acc += Double(values[i])
            out.append((colors[i], start, acc / Double(total)))
        }
        return out
    }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.line.opacity(0.45), lineWidth: lineWidth)
            ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                if a.2 - a.1 > 0 {
                    Circle()
                        .trim(from: a.1, to: max(a.1, a.2 - 0.004))
                        .stroke(a.0, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
            if let center {
                Text(center)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
        }
    }
}

// MARK: - 排名条

/// 排行：序号 + 名称 + 数值 + 一条长度条。序号不用彩色徽章，
/// 色彩只留给条形本身，避免一屏出现十几个小色块。
struct RankRow: View {
    let rank: Int
    let label: String
    let value: Int
    let maxValue: Int
    var percent: Double = 0
    var action: (() -> Void)? = nil

    private var fill: Double { maxValue > 0 ? Double(value) / Double(maxValue) : 0 }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Text("\(rank)")
                    .font(.system(size: 11.5, weight: rank == 1 ? .bold : .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(rank == 1 ? Theme.accentText : Theme.faint)
                    // 宽度必须容得下两位数，否则「10」会被折成上下两行
                    .lineLimit(1)
                    .frame(width: 19, alignment: .trailing)

                Text(label)
                    .font(.system(size: 14, weight: rank == 1 ? .semibold : .regular))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text("\(value)")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)

                Text(String(format: "%.1f%%", percent * 100))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .frame(width: 40, alignment: .trailing)
            }

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line.opacity(0.5))
                    Capsule()
                        .fill(Theme.accent.opacity(rank == 1 ? 1 : 0.65))
                        .frame(width: max(3, g.size.width * fill))
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { action?() }
    }
}

// MARK: - 详情 hero

struct RecordHeaderCard: View {
    let record: Record
    let items: [(String, String)]
    var fileStatus: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(record.name)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if !record.stockStatus.isEmpty {
                    Text(record.stockStatus)
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(.white.opacity(0.18), in: Capsule())
                        .foregroundStyle(.white)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 16).padding(.top, 16)

            HStack(alignment: .firstTextBaseline, spacing: 16) {
                if !record.seq.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("档案编号").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.72))
                        Text(record.seq)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }
                if !record.cabinet.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("柜").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.72))
                        Text(record.cabinet)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 5).padding(.bottom, 13)

            Rectangle()
                .fill(.white.opacity(0.14))
                .frame(height: 0.5)
                .padding(.horizontal, 16)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14),
                                GridItem(.flexible(), spacing: 14)],
                      alignment: .leading, spacing: 11) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.0)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.68))
                        Text(it.1.isEmpty ? "—" : it.1)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)

            if !fileStatus.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("档案状态")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.72))
                    Text(fileStatus)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.top, 9).padding(.bottom, 13)
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5).padding(.horizontal, 16)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.solid, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.faint)
                .frame(width: 54, height: 54)
                .background(Theme.inset, in: Circle())
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 28)
    }
}
