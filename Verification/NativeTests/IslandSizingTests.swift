import AppKit
import BarSpaceCore
import SwiftUI
import Testing

@Suite("灵动岛收起尺寸与读数", .serialized)
@MainActor struct IslandSizingTests {
    private func makeModel() throws -> AppModel {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        var data = Readings()
        data.values = [.cpuLoad: 100, .memoryLoad: 7, .upload: 0, .download: 0, .diskRead: 0]
        model.setBatteryPreview(data, history: History())
        model.change {
            $0.leftReadings = [.init(.cpu)]
            $0.rightReadings = []
        }
        return model
    }

    @Test func defaultsTargetsAndCamera() throws {
        let model = try makeModel()
        defer { model.stop() }
        for notch in [true, false] {
            model.islandHasNotch = notch
            model.change {
                $0.islandSizing = IslandSizing()
                $0.leftReadings = [.init(.cpu)]
                $0.rightReadings = []
            }
            let one = IslandPreview.geometry(for: model)
            let baseline: CGFloat = notch ? 32 : 55
            #expect(one.left == baseline)
            #expect(one.right == 0)
            model.change { $0.leftReadings.append(.init(.memory)) }
            #expect(IslandPreview.geometry(for: model).left == 70)
            model.change {
                $0.islandSizing.leftWidth = 24
                $0.islandSizing.rightWidth = 128
            }
            let tight = IslandPreview.geometry(for: model)
            #expect(tight.left > 24 && tight.left < 70 && tight.right == 0)
            model.change { $0.rightReadings = [.init(.battery, mark: .rings, iconOnly: true)] }
            let equal = IslandPreview.geometry(for: model)
            #expect(equal.left == 128 && equal.right == 128)
            model.change { $0.islandSizing.equalWidth = false }
            let split = IslandPreview.geometry(for: model)
            #expect(split.left == tight.left && split.right == 128)
            #expect(split.compact.width == split.left + split.trigger.width + split.right)
            #expect(split.trigger == one.trigger && split.expanded == one.expanded && split.anchor == one.anchor)
            let zoom = IslandPreview.geometry(for: model, fitting: 248)
            #expect(zoom.left == split.left && zoom.right == split.right && zoom.compactReach == split.compactReach)
            model.change {
                $0.show(.cpu, at: .island, false)
                $0.show(.memory, at: .island, false)
            }
            let hidden = IslandPreview.geometry(for: model)
            #expect(hidden.left == 0 && hidden.right == 128 && hidden.trigger == one.trigger)
            model.change {
                $0.show(.cpu, at: .island, true)
                $0.show(.memory, at: .island, true)
            }
        }
        let edge = IslandGeometry(screen: CGRect(x: -600, y: 0, width: 600, height: 800), topInset: 32,
            leading: CGRect(x: -600, y: 768, width: 49, height: 32),
            trailing: CGRect(x: -375, y: 768, width: 375, height: 32),
            leftCount: 2, rightCount: 1, showMetrics: true)
        let clipped = edge.fittingWings(left: 75, right: 128, equalWidth: true)
        #expect(clipped.left == 49 && clipped.right == 49 && clipped.trigger == edge.trigger)
        #expect(clipped.compactReach == 0 && edge.screen.contains(clipped.compactSurface))
    }

    @Test func missingRuntimeDoesNotResizeTheConfiguredColumn() throws {
        let model = try makeModel()
        defer { model.stop() }
        model.islandHasNotch = false
        model.change {
            $0.leftReadings = [.init(.battery, field: .runtime, mark: .hidden)]
            $0.islandSizing.leftWidth = 24
            $0.islandSizing.networkWidth = .fitted
        }
        let missing = IslandPreview.geometry(for: model)
        var data = model.readings
        data.battery.runtimeMinutes = 632
        model.setBatteryPreview(data, history: History())
        #expect(IslandPreview.geometry(for: model) == missing)
    }

    @Test func rateResizeMovesHitAreaAndAnchor() throws {
        let model = try makeModel()
        let controller = IslandController(model)
        defer { controller.stop(); model.stop() }
        model.change {
            $0.leftReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
            $0.rightReadings = [.init(.disk, field: .diskRead), .init(.network, field: .uploaded)]
            $0.islandSizing.equalWidth = false
        }
        let reserved = IslandPreview.geometry(for: model)
        #expect(reserved.left == 70 && reserved.right == 70)
        model.change { $0.islandSizing.networkWidth = .fitted }
        let small = IslandPreview.geometry(for: model)
        #expect(small.left < reserved.left && small.right == reserved.right)
        let panel = controller.preparePanel()
        let host = try #require(panel.contentView as? IslandTrackingView)
        let state = host.rootView.state
        state.left = model.prefs.leftReadings
        state.right = model.prefs.rightReadings
        state.geometry = small
        let windows = controller.prepareWings(at: .zero)
        try #require(windows.count == 3)
        let target = windows[1]
        let view = try #require(target.contentView)
        let lower = try #require(view.hitTest(CGPoint(x: 2, y: 4)) as? IslandWingButton)
        var anchor: CGRect?
        state.jump = { [weak state] _ in anchor = state?.wingAnchor }
        var data = model.readings
        data.values = [.upload: 0, .download: 999_000_000, .diskRead: 999_000_000, .uploaded: 999_000_000]
        model.setBatteryPreview(data, history: History())
        let large = IslandPreview.geometry(for: model)
        #expect(large.left > small.left && large.right == small.right && large.trigger == small.trigger)
        let resized = controller.prepareWings(at: .zero)
        #expect(resized.allSatisfy { !$0.isVisible })
        #expect(state.geometry == large && resized.first?.frame == large.compactSurface)
        #expect(resized[1] === target && target.frame.width == large.left && target.frame.maxX == large.trigger.minX)
        #expect(view.hitTest(CGPoint(x: large.left - 1, y: 4)) === lower)
        #expect(lower.accessibilityPerformPress() && anchor == target.frame)
        model.setBatteryPreview(Readings(), history: History())
        _ = controller.prepareWings(at: .zero)
        #expect(state.geometry == IslandPreview.geometry(for: model))
        #expect(target.frame.width < large.left && lower.frame.width == target.frame.width)
        model.change { $0.islandSizing.networkWidth = .reserved }
        _ = controller.prepareWings(at: .zero)
        #expect(state.geometry == reserved)
    }

    @Test func singleSymbolAlwaysCentresEvenWithAsymmetricTextAlignment() async throws {
        let model = try makeModel()
        defer { model.stop() }
        model.change {
            $0.leftReadings = [.init(.battery, mark: .rings, iconOnly: true)]
            $0.islandSizing.leftWidth = 94
        }
        for edge in [ReadingAlignment.leading, .center, .trailing] {
            model.change { $0.islandAppearance.alignment = edge }
            let plan = IslandPreview.geometry(for: model)
            let view = IslandWings(model: model, left: model.prefs.leftReadings, right: [], geometry: plan)
            let image = try await NativeLayoutTests().draw(view, as: "CentredIcon-" + edge.rawValue,
                                                           size: plan.compactSurface.size)
            let scale = CGFloat(image.pixelsWide) / plan.compactSurface.width
            let start = Int(plan.compactReach * scale)
            let end = start + Int(plan.left * scale)
            let ink = (start..<end).filter { x in
                (0..<image.pixelsHigh).contains { y in
                    guard let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                    return c.alphaComponent > 0.5 && c.greenComponent > 0.25
                }
            }
            let first = try #require(ink.first)
            let last = try #require(ink.last)
            #expect(abs((first - start) - (end - 1 - last)) <= 1)
        }
    }

    @Test func largeFullUnitsAndAlignedInk() async throws {
        let model = try makeModel()
        defer { model.stop() }
        var data = model.readings
        data[.upload] = 88_800_000
        data[.download] = 999_000_000
        model.setBatteryPreview(data, history: History())
        model.change {
            $0.leftReadings = [.init(.network, field: .upload, mark: .arrows, unit: .full),
                               .init(.network, field: .download, mark: .arrows, unit: .full)]
            $0.islandAppearance.pointSize = 12
            $0.islandAppearance.face = .monospaced
            $0.islandAppearance.weight = .bold
            $0.islandAppearance.iconSize = 20
            $0.islandAppearance.lineGap = 4
            $0.islandSizing.leftWidth = 24
            $0.islandSizing.markGap = 8
        }
        for notch in [true, false] {
            model.islandHasNotch = notch
            model.change { $0.islandSizing.leftWidth = 24 }
            let tight = IslandPreview.geometry(for: model)
            #expect(tight.left > 70 && tight.right == 0)
            var starts: [Int] = []
            for alignment in [ReadingAlignment.leading, .center, .trailing] {
                model.change {
                    $0.islandSizing.leftWidth = 128
                    $0.islandAppearance.alignment = alignment
                }
                let plan = IslandPreview.geometry(for: model)
                let view = IslandWings(model: model, left: model.prefs.leftReadings, right: [], geometry: plan)
                let image = try await NativeLayoutTests().draw(view, as: "Sized-\(notch)-\(alignment.rawValue)",
                    size: plan.compactSurface.size, dark: notch)
                let scale = CGFloat(image.pixelsWide) / plan.compactSurface.width
                let start = Int(plan.compactReach * scale)
                let end = start + Int(plan.left * scale)
                for row in 0...1 {
                    let half = image.pixelsHigh / 2
                    let ink = (start..<image.pixelsWide).filter { x in
                        (row * half..<(row + 1) * half).contains { y in
                            guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                            return color.alphaComponent > 0.5 && color.greenComponent > 0.25
                        }
                    }
                    let first = try #require(ink.first)
                    #expect(first > start)
                    if notch { #expect((ink.last ?? end) < end) }
                    if row == 0 { starts.append(first) }
                }
            }
            #expect(starts[0] < starts[1] && starts[1] < starts[2])
        }
    }
}
