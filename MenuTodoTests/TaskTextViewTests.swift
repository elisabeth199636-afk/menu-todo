import XCTest
import AppKit

@MainActor
final class TaskTextViewTests: XCTestCase {
    func testMarkedChineseTextDoesNotSubmitUntilNextEnter() async {
        _ = NSApplication.shared
        let editor = TaskTextView(frame: NSRect(x: 0, y: 0, width: 260, height: 48))
        var commits = 0
        editor.onCommit = { commits += 1 }
        editor.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        editor.insertNewline(nil)
        XCTAssertEqual(commits, 0)
        XCTAssertEqual(editor.string, "中文")
        editor.unmarkText()
        editor.insertNewline(nil)
        XCTAssertEqual(commits, 1)
    }

    func testEscapeCancelsPlainEditorAndOutsideUnmarkKeepsDisplayedText() async {
        _ = NSApplication.shared
        let editor = TaskTextView(frame: .zero)
        var cancels = 0
        editor.onCancel = { cancels += 1 }
        editor.cancelOperation(nil)
        XCTAssertEqual(cancels, 1)
        editor.setMarkedText("候选文字", selectedRange: NSRange(location: 4, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.unmarkText()
        XCTAssertEqual(editor.string, "候选文字")
        XCTAssertFalse(editor.hasMarkedText())
    }
}
