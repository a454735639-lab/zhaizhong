import SwiftUI
import UniformTypeIdentifiers

/// 用 UIDocumentPickerViewController 代替 SwiftUI 的 .fileImporter。
/// asCopy: true —— 系统直接把文件复制进 App 沙盒再给 URL，
/// 不需要 startAccessingSecurityScopedResource，绕开 iOS 16 fileImporter 的作用域坑。
struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    /// 不用 UTType(filenameExtension:) —— 未知扩展名会得到 dyn.* 动态类型，选择器里会把真实文件全部置灰。
    /// 带上 .data 兜底：即使某台设备上 xlsx 的 UTI 解析异常，也不会有文件被置灰。
    static var types: [UTType] {
        var t: [UTType] = [.spreadsheet]
        if let a = UTType("org.openxmlformats.spreadsheetml.sheet") { t.append(a) }
        if let b = UTType("com.microsoft.excel.xlsx") { t.append(b) }
        t.append(.data)
        return t
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: Self.types, asCopy: true)
        vc.allowsMultipleSelection = false
        vc.shouldShowFileExtensions = true
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let parent: DocumentPicker
        init(_ parent: DocumentPicker) { self.parent = parent }

        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let u = urls.first {
                parent.onPick(u)
            } else {
                parent.onCancel()
            }
        }

        func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
