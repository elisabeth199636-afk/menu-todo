import XCTest

final class HoverAndPlacementTests: XCTestCase {
    func testHoverRequires150Milliseconds() {
        var state = HoverState()
        state.enterIcon(at: 0)
        state.advance(to: 0.149, insideIcon: true, insidePanel: false)
        XCTAssertFalse(state.isVisible)
        state.advance(to: 0.150, insideIcon: true, insidePanel: false)
        XCTAssertTrue(state.isVisible)
    }

    func testLeavingBeforeOpenCancelsIt() {
        var state = HoverState()
        state.enterIcon(at: 0)
        state.leaveRegion(at: 0.1)
        state.advance(to: 1, insideIcon: false, insidePanel: false)
        XCTAssertFalse(state.isVisible)
        XCTAssertNil(state.pending)
    }

    func testCrossingGapIntoPanelCancelsClose() {
        var state = HoverState()
        state.toggle()
        state.leaveRegion(at: 1)
        state.advance(to: 1.2, insideIcon: false, insidePanel: false)
        XCTAssertTrue(state.isVisible)
        state.enterPanel()
        state.advance(to: 2, insideIcon: false, insidePanel: true)
        XCTAssertTrue(state.isVisible)
        XCTAssertNil(state.pending)
    }

    func testCloseRequires350Milliseconds() {
        var state = HoverState()
        state.toggle()
        state.leaveRegion(at: 0)
        state.advance(to: 0.349, insideIcon: false, insidePanel: false)
        XCTAssertTrue(state.isVisible)
        state.advance(to: 0.350, insideIcon: false, insidePanel: false)
        XCTAssertFalse(state.isVisible)
    }

    func testCloseRechecksActualPointerPosition() {
        for location in [(true, false), (false, true)] {
            var state = HoverState()
            state.toggle()
            state.leaveRegion(at: 0)
            state.advance(to: 1, insideIcon: location.0, insidePanel: location.1)
            XCTAssertTrue(state.isVisible)
        }
    }

    func testClickCloseCancelsPendingHover() {
        var state = HoverState()
        state.enterIcon(at: 0)
        state.toggle()
        XCTAssertTrue(state.isVisible)
        state.toggle()
        state.advance(to: 1, insideIcon: true, insidePanel: false)
        XCTAssertFalse(state.isVisible)
        XCTAssertNil(state.pending)
    }

    func testOutsideClickCancelsPendingTransition() {
        var state = HoverState()
        state.toggle()
        state.leaveRegion(at: 0)
        state.close()
        state.advance(to: 1, insideIcon: false, insidePanel: false)
        XCTAssertFalse(state.isVisible)
        XCTAssertNil(state.pending)
    }

    func testTwentyHoverCycles() {
        var state = HoverState()
        for index in 0..<20 {
            let time = Double(index) * 2
            state.enterIcon(at: time)
            state.advance(to: time + 0.2, insideIcon: true, insidePanel: false)
            XCTAssertTrue(state.isVisible)
            state.leaveRegion(at: time + 0.3)
            state.enterPanel()
            state.advance(to: time + 0.7, insideIcon: false, insidePanel: true)
            XCTAssertTrue(state.isVisible)
            state.leaveRegion(at: time + 0.8)
            state.advance(to: time + 1.2, insideIcon: false, insidePanel: false)
            XCTAssertFalse(state.isVisible)
        }
    }

    func testPanelClampsToBothScreenEdges() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        for x: CGFloat in [0, 1430] {
            let frame = PanelPlacement.frame(anchor: CGRect(x: x, y: 875, width: 24, height: 25),
                                             panelSize: CGSize(width: 320, height: 200), visibleScreen: screen)
            XCTAssertTrue(screen.contains(frame))
            XCTAssertEqual(frame.width, 320)
            XCTAssertLessThanOrEqual(frame.maxY, 867)
        }
    }

    func testPanelHandlesNegativeDisplayCoordinates() {
        let screen = CGRect(x: -1920, y: -200, width: 1920, height: 1055)
        let frame = PanelPlacement.frame(anchor: CGRect(x: -35, y: 855, width: 24, height: 25),
                                         panelSize: CGSize(width: 320, height: 200), visibleScreen: screen)
        XCTAssertTrue(screen.contains(frame))
        XCTAssertEqual(frame.maxX, -8)
    }
}
