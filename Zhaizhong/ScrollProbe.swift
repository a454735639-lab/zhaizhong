import SwiftUI
import UIKit

/// 用 UIKit 监听所属 UIScrollView 的 contentOffset，把「本视图底边距可视区顶部的距离」回调出去。
///
/// 为什么不走 SwiftUI：`GeometryReader` / `PreferenceKey` / `onChange(of: frame)` 在滚动过程中
/// 多次实测拿不到更新（坐标空间、List、ScrollView 三种组合都试过）。UIKit 的 KVO 是确定性路径。
///
/// 回调值 `dist` 含义：本标记（绿卡）底边相对滚动视图**可视区顶部**的位置，单位 pt。
/// - `dist > 0`：绿卡底边还在可视区顶部之下 → 卡片仍可见
/// - `dist < 0`：绿卡底边已越过可视区顶部 → 整张卡片划出屏幕
struct ScrollProbe: UIViewRepresentable {
    /// 滚动时回调（主线程）
    let onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        context.coordinator.view = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.attach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    final class Coordinator: NSObject {
        weak var view: UIView?
        private weak var scrollView: UIScrollView?
        var onChange: (CGFloat) -> Void
        private var obs: NSKeyValueObservation?

        init(onChange: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
        }

        /// 找到宿主 UIScrollView 并挂上 KVO。视图还没进层级时延后到下一个 runloop 再试。
        func attach() {
            guard obs == nil, view != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let v = self.view else { return }
                guard let sv = Self.findScrollView(from: v) else { return }
                self.scrollView = sv
                self.obs = sv.observe(\.contentOffset, options: [.new, .initial]) { [weak self] _, _ in
                    self?.report()
                }
            }
        }

        private func report() {
            guard let v = view, let sv = scrollView else { return }
            // convert 到 scrollView 坐标系 = 内容坐标系（bounds.origin 就是 contentOffset）
            let f = v.convert(v.bounds, to: sv)
            let visibleTop = sv.contentOffset.y + sv.adjustedContentInset.top
            onChange(f.maxY - visibleTop)
        }

        private static func findScrollView(from v: UIView) -> UIScrollView? {
            var cur: UIView? = v
            while let c = cur {
                if let sv = c as? UIScrollView { return sv }
                cur = c.superview
            }
            return nil
        }
    }
}
