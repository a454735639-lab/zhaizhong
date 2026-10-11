import SwiftUI
import UIKit

/// 全局视觉：卡片、徽章、统计块
enum Theme {
    static let brand = Color(red: 0.16, green: 0.36, blue: 0.72)
    static let brandSoft = Color(red: 0.35, green: 0.58, blue: 0.92)
    static let cardRadius: CGFloat = 14

    static var brandGradient: LinearGradient {
        LinearGradient(colors: [brand, brandSoft],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension View {
    /// 圆角卡片外观
    func card(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }
}

/// 小胶囊标签
struct Chip: View {
    let text: String
    var color: Color = .secondary
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let s = systemImage {
                Image(systemName: s).font(.system(size: 9, weight: .semibold))
            }
            Text(text)
        }
        .font(.caption2)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(color.opacity(0.13), in: Capsule())
        .foregroundStyle(color)
    }
}

/// 顶部统计块
struct StatTile: View {
    let value: String
    let label: String
    let color: Color
    var systemImage: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let s = systemImage {
                    Image(systemName: s).font(.system(size: 10, weight: .semibold))
                }
                Text(label).font(.caption2)
            }
            .foregroundStyle(color.opacity(0.9))

            Text(value)
                .font(.title3).fontWeight(.semibold)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// 横向占比条
struct RatioBar: View {
    let segments: [(value: Int, color: Color)]
    var height: CGFloat = 7

    private var total: Int { max(1, segments.reduce(0) { $0 + $1.value }) }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(Array(segments.enumerated()), id: \.offset) { pair in
                    if pair.element.value > 0 {
                        pair.element.color
                            .frame(width: max(2, geo.size.width * CGFloat(pair.element.value) / CGFloat(total)))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

/// 空状态
struct EmptyHint: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.brandSoft.opacity(0.7))
            Text(title).font(.headline)
            Text(message)
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 24)
    }
}
