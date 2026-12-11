import AppKit
import SwiftUI

@MainActor
final class TaskTextView: NSTextView {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    private var beganKeyWithMarkedText = false
    override var needsPanelToBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.contains(.command), !modifiers.contains(.option), !modifiers.contains(.control) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": selectAll(nil)
        case "c": copy(nil)
        case "x": cut(nil)
        case "v": pasteAsPlainText(nil)
        case "z":
            if modifiers.contains(.shift) { if undoManager?.canRedo == true { undoManager?.redo() } }
            else if undoManager?.canUndo == true { undoManager?.undo() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        beganKeyWithMarkedText = hasMarkedText()
        defer { beganKeyWithMarkedText = false }
        super.keyDown(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        // The Enter that confirms an IME candidate must never submit the task.
        guard !hasMarkedText(), !beganKeyWithMarkedText else { return }
        onCommit?()
    }

    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() || beganKeyWithMarkedText { super.cancelOperation(sender) }
        else { onCancel?() }
    }
}

struct InlineTaskEditor: NSViewRepresentable {
    @Binding var text: String
    let onCommit: () -> Void
    let onCancel: () -> Void
    var accessibilityID = "taskEditor"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        let editor = TaskTextView(frame: NSRect(x: 0, y: 0, width: 260, height: 44))
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.font = .systemFont(ofSize: 13)
        editor.textColor = .labelColor
        editor.backgroundColor = .textBackgroundColor
        editor.textContainerInset = NSSize(width: 3, height: 4)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 260, height: CGFloat.greatestFiniteMagnitude)
        editor.delegate = context.coordinator
        editor.string = text
        editor.setAccessibilityLabel(accessibilityID == "groupNameEditor" ? "分组名称" : "任务内容")
        editor.setAccessibilityIdentifier(accessibilityID)
        editor.onCommit = { [weak coordinator = context.coordinator] in coordinator?.parent.onCommit() }
        editor.onCancel = { [weak coordinator = context.coordinator] in coordinator?.parent.onCancel() }
        scroll.documentView = editor
        DispatchQueue.main.async { [weak editor] in
            guard let editor, let window = editor.window else { return }
            window.makeKey()
            window.makeFirstResponder(editor)
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? TaskTextView else { return }
        if editor.string != text && !editor.hasMarkedText() { editor.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: InlineTaskEditor
        init(_ parent: InlineTaskEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            parent.text = editor.string
        }
    }
}
