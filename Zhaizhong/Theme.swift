import SwiftUI
import UIKit

// MARK: - 配色
//
// 一套克制的「档案管理」配色：墨绿主色 + 中性冷灰底 + 高对比文字。
// 全部是动态色，深浅模式各一套，视图里不需要判断 userInterfaceStyle。
// 主色保持墨绿（v2 已确立的品牌识别），只把层级和对比度做扎实。

enum Theme {
    // 主色
    static let accent     = dyn(light: (0.043, 0.545, 0.369), dark: (0.235, 0.847, 0.616)) // #0B8B5E / #3CD89D
    static let accentDeep = dyn(light: (0.016, 0.376, 0.255), dark: (0.129, 0.588, 0.412)) // #045F41 / #219669
    static let accentSoft = dyn(light: (0.086, 0.710, 0.514), dark: (0.325, 0.894, 0.702)) // #16B583 / #53E4B3

    // 中性
    static let panel = dyn(light: (0.949, 0.961, 0.957), dark: (0.043, 0.055, 0.051))      // 页面底
    static let card  = dyn(light: (1.000, 1.000, 1.000), dark: (0.078, 0.094, 0.086))      // 卡片
    static let inset = dyn(light: (0.965, 0.976, 0.971), dark: (0.106, 0.125, 0.114))      // 卡内嵌块
    static let line  = dyn(light: (0.878, 0.898, 0.886), dark: (0.157, 0.180, 0.169))      // 描边 / 分隔
    static let ink   = dyn(light: (0.075, 0.114, 0.098), dark: (0.918, 0.941, 0.929))      // 主文字
    static let sub   = dyn(light: (0.361, 0.408, 0.384), dark: (0.616, 0.659, 0.635))      // 次文字
    static let faint = dyn(light: (0.545, 0.588, 0.567), dark: (0.400, 0.435, 0.420))      // 三级文字

    // 语义
    static let amber = dyn(light: (0.878, 0.549, 0.102), dark: (1.000, 0.722, 0.318))      // 贷后 / 待处理
    static let red   = dyn(light: (0.804, 0.239, 0.216), dark: (0.980, 0.443, 0.400))      // 解约 / 异常

    /// 亮/暗两套 RGB 的 UIColor 动态色
    private static func dyn(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1)
            : UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1) })
    }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accentDeep, accent],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Hero 卡用的更深一档渐变，白字压得住
    static var heroGradient: LinearGradient {
        LinearGradient(colors: [accentDeep.opacity(0.96), accent.opacity(0.92)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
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

// MARK: - 卡片容器

extension View {
    func card(padding: CGFloat = 14, radius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: - 通用小件

/// 胶囊标签：状态 / 计数 / 提示
struct Pill: View {
    let text: String
    var fg: Color = Theme.sub
    var bg: Color? = nil
    var dot: Bool = false
    var size: CGFloat = 11.5

    var body: some View {
        HStack(spacing: 4) {
            if dot { Circle().fill(fg).frame(width: 5, height: 5) }
            Text(text).font(.system(size: size, weight: .semibold))
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((bg ?? fg.opacity(0.12)), in: Capsule())
        .fixedSize()
    }
}

/// 小节标题（左侧竖色条 + 文案 + 右侧可选计数）
struct SectionLabel: View {
    let text: String
    var count: String? = nil
    var warn: Bool = false
    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(warn ? Theme.red : Theme.accent.opacity(0.55))
                .frame(width: 3, height: 12)
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(warn ? Theme.red : Theme.sub)
                .textCase(.uppercase)
                .kerning(0.4)
            if let count {
                Text(count).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
            if warn {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10)).foregroundStyle(Theme.red)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 7)
    }
}

/// 指标块：小标题 + 大号等宽数字
struct MetricTile: View {
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint).frame(width: 5, height: 5)
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.faint)
            }
            Text(value)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// 横向堆叠占比条
struct StackedBar: View {
    let segments: [(Color, Int)]
    var height: CGFloat = 8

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
        HStack(spacing: 6) {
            chip("全部", n: store.dataset.records.count, on: !store.isFiltering && store.query.isEmpty) {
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

    /// 异常 chip 单独一条路径：它读的是 onlyAnomaly 而不是 statusFilter
    private var anomalyChip: some View {
        let on = store.onlyAnomaly
        let n = store.anomalyCount
        return Button {
            store.onlyAnomaly.toggle()
        } label: {
            HStack(spacing: 4) {
                if n > 0 { Circle().fill(on ? .white : Theme.red).frame(width: 5, height: 5) }
                Text("材料异常").font(.system(size: 12.5, weight: on ? .semibold : .regular))
                Text("\(n)").font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(0.6)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(on ? Theme.red : Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.line, lineWidth: 1))
            .foregroundStyle(on ? .white : Theme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chip(_ label: String, n: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 12.5, weight: on ? .semibold : .regular))
                Text("\(n)").font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(0.6)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(on ? Theme.accent : Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.line, lineWidth: 1))
            .foregroundStyle(on ? .white : Theme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 统计条

struct StatStrip: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 9) {
            MetricTile(label: "在库", value: "\(store.inStockCount)", tint: Theme.accent)
            MetricTile(label: "已结清", value: "\(store.closedCount)", tint: Theme.sub)
            MetricTile(label: "材料异常", value: "\(store.anomalyCount)",
                       tint: store.anomalyCount > 0 ? Theme.red : Theme.faint)
        }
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

    /// 姓名首字，作为视觉锚点
    private var initial: String {
        let n = record.name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "?" : String(n.prefix(1))
    }

    var body: some View {
        HStack(spacing: 11) {
            // 首字头像
            Text(initial)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.16), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.name)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(record.stockStatus)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(StatusColor.color(record.stockStatus))
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(StatusColor.color(record.stockStatus).opacity(0.13), in: Capsule())
                        .fixedSize()
                }
                if !lineContract.isEmpty {
                    Text(lineContract)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }
                if !line2.isEmpty {
                    Text(line2)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(1)
                }
                if !line3.isEmpty {
                    Text(line3)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            if anomaly > 0 {
                Text("\(anomaly)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.red)
                    .frame(minWidth: 22, minHeight: 22)
                    .padding(.horizontal, 4)
                    .background(Theme.red.opacity(0.10), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.red.opacity(0.22), lineWidth: 1))
                    .fixedSize()
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: - 环形图（详情 / 统计备用）

/// 环形占比图。
/// 中心默认不放数字：小尺寸环的内径装不下 4~5 位数，且总量在卡片左侧已经有更大的字号。
struct Donut: View {
    let colors: [Color]
    let values: [Int]
    var lineWidth: CGFloat = 14
    /// 需要时才给中心文字，且仅适合 ≤3 个字符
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
            Circle().stroke(Theme.line.opacity(0.5), lineWidth: lineWidth)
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

struct RankRow: View {
    let rank: Int
    let label: String
    let value: Int
    let maxValue: Int
    /// 占总量的比例（0…1）
    var percent: Double = 0
    var action: (() -> Void)? = nil

    private var fill: Double { maxValue > 0 ? Double(value) / Double(maxValue) : 0 }

    private var rankBadge: some View {
        Text("\(rank)")
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(rank <= 3 ? .white : Theme.faint)
            .frame(width: 17, height: 17)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(rank <= 3 ? Theme.accent.opacity(rank == 1 ? 1 : 0.62) : Theme.inset)
            )
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                rankBadge
                Text(label)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text("\(value)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(String(format: "%.1f%%", percent * 100))
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .frame(width: 42, alignment: .trailing)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line.opacity(0.45))
                    Capsule()
                        .fill(Theme.accentGradient)
                        .frame(width: max(3, g.size.width * fill))
                }
            }
            .frame(height: 7)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { action?() }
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
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if !record.stockStatus.isEmpty {
                    Text(record.stockStatus)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.22), in: Capsule())
                        .foregroundStyle(.white)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 15).padding(.top, 14)

            // 第二层：档案编号 + 柜（跟随姓名这一信息组）
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                if !record.seq.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("档案编号").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.75))
                        Text(record.seq)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }
                if !record.cabinet.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("柜").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.75))
                        Text(record.cabinet)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15).padding(.top, 5).padding(.bottom, 12)

            Rectangle()
                .fill(.white.opacity(0.18))
                .frame(height: 1)
                .padding(.horizontal, 15)

            // 2×2 网格：区域 / 按揭员 / 区域总 / 进件时间
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14),
                                GridItem(.flexible(), spacing: 14)],
                      alignment: .leading, spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.0)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.7))
                        Text(it.1.isEmpty ? "—" : it.1)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 15).padding(.top, 11).padding(.bottom, 9)

            // 末行整行：档案状态
            if !fileStatus.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("档案状态")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.75))
                    Text(fileStatus)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15).padding(.top, 8).padding(.bottom, 12)
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 15)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - 空状态

struct EmptyHint: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Theme.accent.opacity(0.55))
                .frame(width: 62, height: 62)
                .background(Theme.accent.opacity(0.07), in: Circle())
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 28)
    }
}
