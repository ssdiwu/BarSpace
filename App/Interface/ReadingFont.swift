import AppKit
import BarSpaceCore
import SwiftUI

extension ReadingAppearance {
    var fontWeight: NSFont.Weight {
        switch weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }

    func readingFont(_ automaticSize: CGFloat, maxSize: CGFloat = 12) -> NSFont {
        let size = min(maxSize, pointSize.map { CGFloat($0) } ?? automaticSize)
        if face == .monospaced { return .monospacedSystemFont(ofSize: size, weight: fontWeight) }
        let base = monospacedDigits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: fontWeight)
                                    : NSFont.systemFont(ofSize: size, weight: fontWeight)
        guard face == .rounded, let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    func markSize(_ automaticSize: CGFloat, maxSize: CGFloat = 20) -> CGFloat {
        let scale = pointSize.map { CGFloat($0) / 10 } ?? 1
        return min(maxSize, iconSize.map { CGFloat($0) } ?? (automaticSize * scale).rounded())
    }

    var swiftAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}
