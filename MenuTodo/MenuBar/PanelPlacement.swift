import Foundation

/// AppKit screen coordinates, with the origin at the lower left.
enum PanelPlacement {
    static func frame(anchor: CGRect, panelSize: CGSize, visibleScreen: CGRect) -> CGRect {
        let margin: CGFloat = 8
        let gap: CGFloat = 6
        let safeScreen = visibleScreen.insetBy(dx: margin, dy: margin)
        let width = min(panelSize.width, safeScreen.width)
        let height = min(panelSize.height, safeScreen.height)
        let x = min(max(anchor.midX - width / 2, safeScreen.minX), safeScreen.maxX - width)
        let y = min(max(anchor.minY - gap - height, safeScreen.minY), safeScreen.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
