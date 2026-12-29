import Foundation
import CoreGraphics

/// All coordinates are logical screen points. The camera stays inside the
/// centre exclusion area even when only one side has a reading.
public struct IslandGeometry: Sendable, Equatable {
    /// Space below the last row when the island finishes expanding.
    public static let expandedBottomInset: CGFloat = 5

    public let screen: CGRect
    public let exclusion: CGRect
    public let notched: Bool
    public let headerHeight: CGFloat
    public let left: CGFloat
    public let right: CGFloat
    public let compact: CGRect
    public let trigger: CGRect
    public let expanded: CGRect
    public let message: CGRect
    public let anchor: CGRect

    public init(screen: CGRect, topInset: CGFloat, leading: CGRect?, trailing: CGRect?,
                showLeft: Bool, showRight: Bool, showMetrics: Bool, showActions: Bool = true,
                menuBarBottom: CGFloat? = nil) {
        self.screen = screen
        let hasCamera = topInset >= 24 && (leading?.width ?? 0) > 0 && (trailing?.width ?? 0) > 0 &&
            (trailing?.minX ?? 0) - (leading?.maxX ?? 0) > 48
        notched = hasCamera
        let head = hasCamera ? topInset : 24
        headerHeight = head
        let middle: CGFloat, safeWidth: CGFloat
        if hasCamera, let leading, let trailing {
            safeWidth = trailing.minX - leading.maxX
            middle = (leading.maxX + trailing.minX) / 2
        } else {
            safeWidth = 38
            middle = screen.midX
        }
        // A display with no camera has usable menu items all the way across.
        // Keep every interactive phase below its real visible-frame boundary.
        let menuEdge = menuBarBottom ?? (screen.maxY - max(24, topInset))
        let top = hasCamera ? screen.maxY : min(menuEdge, screen.maxY)
        exclusion = CGRect(x: middle - safeWidth / 2, y: top - head, width: safeWidth, height: head)
        let side: CGFloat = hasCamera ? 32 : 55
        left = showLeft ? side : hasCamera ? 1 : 0
        right = showRight ? side : hasCamera ? 1 : 0
        compact = CGRect(x: exclusion.minX - left, y: top - head - (hasCamera ? 2 : 0),
                         width: safeWidth + left + right, height: head + (hasCamera ? 2 : 0))
        // The side readings stay in a passive window on either kind of display.
        trigger = CGRect(x: exclusion.minX, y: compact.minY, width: exclusion.width,
                         height: compact.height)
        // Leave 116 pt per wing on a notched display. Keep the floating
        // layout and notice widths independent of the expanded camera surface.
        let room = hasCamera ? min(476, max(402, safeWidth + 232)) : 346
        let width = min(screen.width - 12, room)
        let height = head + (showMetrics ? 86 : 0) + (showActions ? 46 : 0) + Self.expandedBottomInset
        expanded = CGRect(x: (middle - width / 2).rounded(), y: top - height,
                          width: width, height: height)
        let messageWidth = min(420, width, max(254, safeWidth + 71))
        let messageHeight: CGFloat = hasCamera ? head + 43 : 45
        message = CGRect(x: (middle - messageWidth / 2).rounded(), y: top - messageHeight,
                         width: messageWidth, height: messageHeight)
        anchor = CGRect(x: middle - 12, y: compact.minY, width: 24, height: head)
    }
}
