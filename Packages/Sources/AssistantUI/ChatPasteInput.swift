import DesignSystem
import SwiftUI

#if os(iOS)
import UIKit
import UniformTypeIdentifiers

/// Lets UIKit offer Paste for images while keeping them out of the text draft.
struct ChatPasteTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let onImagePaste: ([NSItemProvider]) -> Void

    @Environment(\.isEnabled) private var isEnabled

    func makeUIView(context: Context) -> PasteView {
        let view = PasteView()
        view.backgroundColor = .clear
        let base = UIFont.systemFont(ofSize: 16)
        let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        view.font = UIFont(descriptor: descriptor, size: base.pointSize)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: PasteView, context: Context) {
        context.coordinator.input = self
        view.onImagePaste = onImagePaste
        if view.text != text { view.text = text }
        if !isFocused, view.isFirstResponder { view.resignFirstResponder() }
        view.isEditable = isEnabled
        view.isSelectable = isEnabled
        view.textColor = UIColor(Color.textPrimary.opacity(isEnabled ? 1 : 0.5))
        view.tintColor = UIColor(Color.accent)
        view.accessibilityLabel = placeholder
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PasteView, context: Context) -> CGSize? {
        guard let width = proposal.width, let font = uiView.font else { return nil }
        let lineHeight = ceil(font.lineHeight)
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(max(height, lineHeight), lineHeight * 6))
    }

    func makeCoordinator() -> Coordinator { Coordinator(input: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var input: ChatPasteTextView

        init(input: ChatPasteTextView) {
            self.input = input
        }

        func textViewDidChange(_ textView: UITextView) {
            input.text = textView.text
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            input.isFocused = true
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if input.isFocused { input.isFocused = false }
        }
    }

    final class PasteView: UITextView {
        var onImagePaste: (([NSItemProvider]) -> Void)?

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            if action == #selector(paste(_:)), isEditable, UIPasteboard.general.hasImages { return true }
            return super.canPerformAction(action, withSender: sender)
        }

        override func paste(_ sender: Any?) {
            guard isEditable else { return }
            let pasteboard = UIPasteboard.general
            if pasteboard.hasImages {
                let images = pasteboard.itemProviders.filter {
                    $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
                }
                if !images.isEmpty {
                    onImagePaste?(images)
                    return
                }
            }
            super.paste(sender)
        }
    }
}

#elseif os(macOS)
import AppKit

/// Handles Cmd-V for images before the field editor handles the system Paste command.
struct ChatPasteShortcut: NSViewRepresentable {
    let onPaste: () -> Bool

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.onPaste = onPaste
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class MonitorView: NSView {
        var onPaste: (() -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard let self, let window = self.window, event.window === window,
                      modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "v",
                      self.onPaste?() == true else { return event }
                return nil
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
#endif
