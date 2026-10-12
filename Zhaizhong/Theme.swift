import SwiftUI
import UIKit

// MARK: - 配色（第二版：深底 + 墨绿）

enum Theme {
    static let accent = Color(red: 0.055, green: 0.624, blue: 0.431)   // #0e9f6e
    static let accentSoft = Color(red: 0.086, green: 0.71, blue: 0.514) // #15b583
    static let panel = Color(uiColor: .secondarySystemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let line = Color(uiColor: .separator).opacity(0.4)
    static let ink = Color(red: 0.08, green: 0.17, blue: 0.14)
    static let sub = Color(uiColor: .tertiaryLabel)
    static let amber = Color(red: 0.91, green: 0.57, blue: 0.16)
    static let red = Color(red: 0.85, green: 0.33, blue: 0.29)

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
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                chip("全部", n: store.dataset.records.count, on: !store.isFiltering && store.query.isEmpty) {
                    store.clearFilters()
                }
                statusChip("在库")
                statusChip("已结清")
                chip("异常", n: store.anomalyCount, on: store.onlyAnomaly) { store.onlyAnomaly.toggle() }
            }
            .padding(.horizontal, 16)
        }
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
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(on ? Theme.accent : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(on ? .white : .primary)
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
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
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

    private var filed: Int {
        record.docs.filter { DocCatalog.isFiled($0) && !DocCatalog.isAnomaly($0) }.count
    }
    private var unfiled: Int { max(0, record.docs.count - filed) }

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(status: record.stockStatus)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(record.name).font(.subheadline.weight(.semibold))
                    if !record.seq.isEmpty {
                        Text("#\(record.seq)").font(.caption2).foregroundStyle(Theme.sub)
                    }
                }
                if !record.region.isEmpty || !record.agent.isEmpty || !record.cabinet.isEmpty {
                    Text([record.region, record.agent, record.cabinet].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Theme.sub).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text("归档 \(filed)/\(record.docs.count)")
                    .font(.caption2).fontWeight(.semibold)
                    .foregroundStyle(unfiled > 0 ? Theme.amber : Theme.accent)
                if unfiled > 0 {
                    Text("缺 \(unfiled)").font(.caption2).foregroundStyle(Theme.red)
                } else {
                    Text("完整").font(.caption2).foregroundStyle(Theme.sub)
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Theme.card)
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

struct DetailHero: View {
    let record: Record

    private var filed: Int {
        record.docs.filter { DocCatalog.isFiled($0) && !DocCatalog.isAnomaly($0) }.count
    }
    private var pct: Int { record.docs.isEmpty ? 0 : filed * 100 / record.docs.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.name).font(.title2.weight(.bold)).foregroundStyle(.white)
                if !record.seq.isEmpty {
                    Text("#\(record.seq)").font(.caption).foregroundStyle(.white.opacity(0.85))
                }
                Text(StatusColor.color(record.stockStatus) == Theme.sub ? record.stockStatus : record.stockStatus)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.white.opacity(0.22), in: Capsule())
                    .foregroundStyle(.white)
            }
            if !record.region.isEmpty || !record.agent.isEmpty || !record.cabinet.isEmpty {
                Text([record.region, "按揭员 " + record.agent, "区域总 " + record.regionHead, record.cabinet]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.white.opacity(0.9))
            }
            HStack(spacing: 8) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.28))
                        Capsule().fill(.white).frame(width: g.size.width * CGFloat(pct) / 100)
                    }
                }
                .frame(height: 6)
                Text("\(pct)%").font(.caption2.weight(.semibold)).foregroundStyle(.white)
            }
            Text("材料归档 \(filed)/\(record.docs.count)" + (record.intakeDate.isEmpty ? "" : " · 进件 \(record.intakeDate)"))
                .font(.caption2).foregroundStyle(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct MissingBlock: View {
    let items: [(name: String, value: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("缺件 / 异常 \(items.count) 项", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.bold)).foregroundStyle(Theme.red)
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack {
                    Text(it.name).font(.caption)
                    Spacer()
                    Text(it.value.isEmpty ? "未归档" : it.value)
                        .font(.caption).fontWeight(.medium).foregroundStyle(Theme.red)
                }
                .foregroundStyle(Color(red: 0.4, green: 0.24, blue: 0.22))
            }
        }
        .padding(11)
        .background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.red.opacity(0.2), lineWidth: 1))
    }
}

struct InfoGrid: View {
    let items: [(String, String)]
    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                VStack(alignment: .leading, spacing: 1) {
                    Text(it.0).font(.caption2).foregroundStyle(Theme.sub).textCase(.uppercase)
                    Text(it.1.isEmpty ? "—" : it.1).font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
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
