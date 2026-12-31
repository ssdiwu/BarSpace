import AppKit
import BarSpaceCore
import SwiftUI
import Testing

@Suite("字体与宽度控件", .serialized)
@MainActor struct ReadingSettingsTests {
    private func sample() throws -> AppModel {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        model.islandInfo = L10n.text("UI.island.notched")
        var data = Readings()
        data.values = [.cpuLoad: 52, .memoryLoad: 78, .upload: 17_000, .download: 67_000, .level: 100]
        data.battery.present = true
        data.battery.state = .reportedCharging
        model.setBatteryPreview(data, history: History())
        model.change {
            $0.leftReadings = [.init(.cpu), .init(.memory)]
            $0.rightReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
        }
        return model
    }

    @Test func fontAndWidthControlsChangeOnlyTheirOwnSurface() async throws {
        let model = try sample()
        defer { model.stop() }
        let rect = CGRect(x: 0, y: 0, width: 544, height: 1100)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        for island in [false, true] {
            let view = NSHostingView(rootView: VStack {
                if island { IslandWidthSettings(model: model) }
                ReadingAppearanceSettings(model: model, island: island)
            }.environment(\.accessibilityEnabled, true))
            view.sizingOptions = []
            window.contentView = view
            view.frame = rect
            func settle() async throws {
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(80))
                view.layoutSubtreeIfNeeded()
            }
            func control(_ key: String) throws -> AnyObject {
                let label = L10n.text("Settings.reading." + key)
                let nodes = (view.accessibilityChildren() ?? []).map { $0 as AnyObject }
                return try #require(nodes.first { $0.accessibilityLabel?() == label &&
                    $0.accessibilityRole?() != .staticText }, "Missing \(label)")
            }
            try await settle()
            let size = try control("size")
            #expect(size.accessibilityRole?() == .slider)
            _ = size.accessibilityPerformIncrement?()
            try await settle()
            let style = island ? model.prefs.islandAppearance : model.prefs.menuAppearance
            #expect((style.pointSize ?? 0) > 10)
            #expect(island ? model.prefs.menuAppearance == .menu : model.prefs.islandAppearance == .island)
            _ = try control("icon").accessibilityPerformDecrement?()
            try await settle()
            #expect((island ? model.prefs.islandAppearance : model.prefs.menuAppearance).iconSize != nil)
            _ = try control("original").accessibilityPerformPress?()
            try await settle()
            #expect(model.prefs.menuAppearance == .menu && model.prefs.islandAppearance == .island)
            if island {
                _ = try control("each").accessibilityPerformIncrement?()
                try await settle()
                let widths = model.prefs.islandSizing
                #expect(widths.leftWidth != nil && widths.leftWidth == widths.rightWidth)
                _ = try control("equal").accessibilityPerformPress?()
                try await settle()
                #expect(!model.prefs.islandSizing.equalWidth)
                _ = try control("right").accessibilityPerformIncrement?()
                try await settle()
                #expect(model.prefs.islandSizing.rightWidth != widths.rightWidth)
                #expect(model.prefs.islandSizing.leftWidth == widths.leftWidth)
                _ = try control("widthCompact").accessibilityPerformPress?()
                try await settle()
                #expect(model.prefs.islandSizing.leftWidth == 24 && model.prefs.islandSizing.rightWidth == 24)
                _ = try control("widthReset").accessibilityPerformPress?()
                try await settle()
                #expect(model.prefs.islandSizing == IslandSizing())
            }
            #expect(!window.isVisible)
        }
    }

    @Test func renderSamplesAtThreeWidths() async throws {
        let model = try sample()
        defer { model.stop() }
        let views = NativeLayoutTests()
        model.change {
            $0.menuAppearance.face = .rounded
            $0.menuAppearance.pointSize = 9.5
            $0.islandAppearance.weight = .medium
            $0.islandAppearance.pointSize = 11
            $0.islandSizing.equalWidth = false
            $0.islandSizing.leftWidth = 60
            $0.islandSizing.rightWidth = 76
        }
        for width: CGFloat in [480, 638, 790] {
            let dark = width != 638
            for island in [false, true] {
                let name = (island ? "IslandFonts" : "MenuFonts") + String(Int(width))
                let face = VStack(spacing: 16) {
                    if island { IslandPreview(model: model, zoom: .constant(1)) }
                    else { MenuPreview(model: model, zoom: .constant(1)) }
                    ReadingAppearanceSettings(model: model, island: island)
                }.padding(12).background(Color(nsColor: .windowBackgroundColor))
                try await views.draw(face, as: name, size: CGSize(width: width + 24, height: 570), dark: dark)
            }
            let layout = VStack(spacing: 16) {
                IslandPreview(model: model, zoom: .constant(1))
                IslandWidthSettings(model: model)
            }.padding(12).background(Color(nsColor: .windowBackgroundColor))
            try await views.draw(layout, as: "IslandWidth" + String(Int(width)),
                                 size: CGSize(width: width + 24, height: 538), dark: dark)
        }
    }
}
