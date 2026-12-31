import SwiftUI
import BarSpaceCore

extension IslandGeometry {
    // Only grow the drawing surface. Keep both sides symmetric, even if a
    // narrow display leaves less room than the nominal arc radius.
    private func reach(around frame: CGRect) -> CGFloat {
        guard notched else { return 0 }
        return max(0, min(IslandOutline.maximumReach, frame.minX - screen.minX, screen.maxX - frame.maxX))
    }

    // The passive reading window can extend beyond the content. The trigger
    // remains exactly as wide as the camera exclusion, even with one side empty.
    var compactReach: CGFloat { reach(around: compact) }
    var compactSurface: CGRect { compact.insetBy(dx: -compactReach, dy: 0) }

    var shoulderReach: CGFloat {
        guard #available(macOS 26.0, *) else { return 0 }
        return reach(around: expanded)
    }

    var expandedSurface: CGRect { expanded.insetBy(dx: -shoulderReach, dy: 0) }

    // During a resize the live frame may still be narrower than the content.
    func interactionFrame(in frame: CGRect) -> CGRect {
        guard shoulderReach > 0, frame.width > expanded.width else { return frame }
        return frame.insetBy(dx: (frame.width - expanded.width) / 2, dy: 0)
    }
}

/// Use the same top arcs for the compact fill and expanded clip.
/// The native glass itself keeps its standard rounded shape.
struct IslandOutline: Shape {
    static let maximumReach: CGFloat = 9
    let reach: CGFloat
    var bottomRadius: CGFloat = 22
    var roundedBody: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: bottomRadius, bottomTrailingRadius: bottomRadius, style: .continuous)
    }

    func path(in rect: CGRect) -> Path {
        let r = reach
        let body = rect.insetBy(dx: r, dy: 0)
        var p = roundedBody.path(in: body)
        guard r > 0 else { return p }
        let k: CGFloat = 0.5522847498
        for (x, direction) in [(rect.minX, CGFloat(1)), (rect.maxX, CGFloat(-1))] {
            let d = r * direction
            p.move(to: CGPoint(x: x, y: rect.minY))
            p.addCurve(to: CGPoint(x: x + d, y: rect.minY + r),
                       control1: CGPoint(x: x + k * d, y: rect.minY),
                       control2: CGPoint(x: x + d, y: rect.minY + (1 - k) * r))
            p.addLine(to: CGPoint(x: x + d, y: rect.minY))
            p.closeSubpath()
        }
        return p
    }
}

/// Keep the camera opaque. Follow the moving row during entry so only the
/// selected depth of its top edge is shaded, even at the first visible frame.
struct CameraShade: View {
    let width: CGFloat
    let height: CGFloat
    let depth: Int
    let contentOffset: CGFloat
    static let overscan: CGFloat = 4

    // Split at the card edge. Only the gap shrinks during the entrance.
    // The 3 and 6 pt profiles are the reviewed light and soft ramps.
    private struct Profile {
        let gap: [Gradient.Stop]
        let card: [Gradient.Stop]

        init(depth: Int) {
            let range = Preferences.islandFadeDepthRange
            let t = Double(depth - range.lowerBound) / Double(range.upperBound - range.lowerBound)
            func stop(_ x: Double, _ alpha: Double, _ softX: Double, _ softAlpha: Double) -> Gradient.Stop {
                .init(color: .black.opacity(alpha + (softAlpha - alpha) * t),
                      location: x + (softX - x) * t)
            }
            // Locations relative to the 9 pt gap, then to the selected overlap.
            gap = [stop(0, 1, 0, 1),
                   stop(1.2 / 9, 0.96, 1.5 / 9, 0.97),
                   stop(3.0 / 9, 0.77, 3.6 / 9, 0.83),
                   stop(5.4 / 9, 0.43, 6.3 / 9, 0.53),
                   stop(7.44 / 9, 0.20, 7.65 / 9, 0.3875),
                   stop(1, 0.076, 1, 0.245)]
            card = [stop(0, 0.076, 0, 0.245),
                    stop(0.30, 0.044, 0.30, 0.117),
                    stop(0.60, 0.012, 0.60, 0.036),
                    stop(0.85, 0.0045, 0.85, 0.005),
                    stop(1, 0, 1, 0)]
        }
    }

    private static let profiles = Preferences.islandFadeDepthRange.map(Profile.init)

    private var side: LinearGradient {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black.opacity(0.07), location: 0.29),
            .init(color: .black.opacity(0.36), location: 0.57),
            .init(color: .black.opacity(0.85), location: 0.82),
            .init(color: .black, location: 1)
        ], startPoint: .leading, endPoint: .trailing)
    }
    var body: some View {
        let profile = Self.profiles[depth - Preferences.islandFadeDepthRange.lowerBound]
        let gapHeight = IslandMetricLayout.topInset + contentOffset
        HStack(spacing: 0) {
            side
            Color.black.frame(width: width + 2 * Self.overscan)
            side.scaleEffect(x: -1, y: 1)
        }
        .frame(height: height + gapHeight + CGFloat(depth))
        .mask {
            VStack(spacing: 0) {
                Color.black.frame(height: height)
                LinearGradient(stops: profile.gap, startPoint: .top, endPoint: .bottom)
                    .frame(height: gapHeight)
                LinearGradient(stops: profile.card, startPoint: .top, endPoint: .bottom)
                    .frame(height: CGFloat(depth))
            }
        }
        .background(alignment: .top) {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.94), location: 0),
                .init(color: .black.opacity(0.45), location: 0.28),
                .init(color: .black.opacity(0.11), location: 0.66),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom).frame(height: height + min(6, gapHeight))
        }
        .clipped()
    }
}

@available(macOS 26.0, *)
struct NotchedIslandSurface: View {
    let geometry: IslandGeometry
    let opacity: Int
    let frost: Int
    let solid: Bool
    let fadeDepth: Int
    let contentOffset: CGFloat

    var body: some View {
        let outline = IslandOutline(reach: geometry.shoulderReach)
        // The window is rounded to screen points. The camera need not be.
        let offset = geometry.exclusion.midX - geometry.expanded.midX
        Group {
            if solid {
                outline.fill(.black)
            } else {
                outline.roundedBody.islandGlass(opacity: opacity)
                    .background {
                        if frost > 0 {
                            FrostBackground(outline: .island(reach: geometry.shoulderReach), strength: frost)
                        }
                    }
                    .overlay(alignment: .top) {
                        CameraShade(width: geometry.exclusion.width, height: geometry.headerHeight,
                                    depth: fadeDepth, contentOffset: contentOffset)
                            .padding(.horizontal, -abs(offset))
                            .offset(x: offset)
                    }
                    .clipShape(outline)
            }
        }
        .frame(width: geometry.expandedSurface.width)
        .allowsHitTesting(false)
    }
}
