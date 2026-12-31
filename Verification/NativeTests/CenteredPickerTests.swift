import AppKit
import BarSpaceCore
import SwiftUI
import Testing

@Suite("下拉选择与合排对齐", .serialized)
@MainActor struct CenteredPickerTests {
    @Test func islandColumns() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let nav = SettingsNavigation()
        nav.islandEditor = .pairs
        model.change {
            $0.leftReadings = [.init(.cpu, field: .cpuLoad), .init(.memory, field: .memoryLoad)]
            $0.rightReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
        }
        let bounds = CGRect(x: 0, y: 0, width: 544, height: 800)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let host = NSHostingView(rootView: VStack { IslandSettings(model: model, navigation: nav) }
            .environment(\.accessibilityEnabled, true))
        host.sizingOptions = []
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(110))
        let nodes = (host.accessibilityChildren() ?? []).map { $0 as AnyObject }
        for key in ["Settings.itemAt", "Settings.markAt", "Settings.readingAt"] {
            let frames = try IslandSide.allCases.flatMap { side in
                try (1...2).map { i in
                    let label = L10n.format(key, side.title + " " + String(i))
                    let node = try #require(nodes.first { $0.accessibilityLabel?() == label })
                    return try #require(node.accessibilityFrame?())
                }
            }
            let header = ["Settings.itemAt": "Header.pair.item", "Settings.markAt": "Header.mark",
                          "Settings.readingAt": "Header.pair.reading"]
            let identifier = try #require(header[key])
            let headers = nodes.filter { $0.accessibilityIdentifier?() == identifier }
            #expect(headers.count == 2)
            for node in headers {
                let box = try #require(node.accessibilityFrame?())
                #expect(abs(box.midX - frames[0].midX) <= 1)
            }
            print(key, frames)
            for frame in frames.dropFirst() {
                #expect(abs(frame.midX - frames[0].midX) <= 1)
                #expect(abs(frame.width - frames[0].width) <= 1)
            }
        }
        #expect(!window.isVisible)
    }

    private func buttons(_ view: NSView) -> [NSPopUpButton] {
        if let button = view as? NSPopUpButton { return [button] }
        return view.subviews.flatMap { buttons($0) }
    }

    @Test func nativeSelectionAndDisabledChoices() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change {
            $0.leftReadings = [.init(.cpu, mark: .hidden)]
            $0.rightReadings = []
        }
        let nav = SettingsNavigation()
        nav.islandEditor = .pairs
        let bounds = CGRect(x: 0, y: 0, width: 544, height: 600)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let host = NSHostingView(rootView: VStack {
            TemperaturePicker(source: model.binding(\.cpuTemperatureSource)).frame(width: 166)
            IslandSettings(model: model, navigation: nav)
        }.environment(\.accessibilityEnabled, true))
        host.sizingOptions = []
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(110))
        let pickers = buttons(host)
        func popup(_ label: String) throws -> NSPopUpButton {
            let item = try #require(pickers.first { $0.accessibilityLabel() == label }, "Missing \(label)")
            #expect(item.cell is CenteredPickerCell)
            let nodes = (host.accessibilityChildren() ?? []).map { $0 as AnyObject }
            #expect(nodes.contains { $0.accessibilityLabel?() == label && $0.accessibilityRole?() == .popUpButton })
            #expect(item.isEnabled)
            return item
        }
        let cpu = try popup(L10n.text("UI.cpu.source"))
        #expect(cpu.title == model.prefs.cpuTemperatureSource.title)
        #expect(window.makeFirstResponder(cpu))
        for source in TemperatureSource.allCases {
            cpu.selectItem(withTitle: source.title)
            #expect(cpu.sendAction(cpu.action, to: cpu.target))
            #expect(model.prefs.cpuTemperatureSource == source)
        }
        let side = IslandSide.left.title
        let reading = try popup(L10n.format("Settings.readingAt", side))
        #expect(reading.itemArray.first?.isEnabled == false)
        #expect(reading.itemArray[1].isSeparatorItem)
        let mark = try popup(L10n.format("Settings.markAt", side))
        mark.selectItem(at: 0)
        #expect(mark.sendAction(mark.action, to: mark.target))
        #expect(model.prefs.leftReadings.first?.mark == nil)
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()
        #expect(reading.itemArray[0].isEnabled)
        reading.selectItem(at: 0)
        #expect(reading.sendAction(reading.action, to: reading.target))
        #expect(model.prefs.leftReadings.first?.iconOnly == true)
        #expect(!window.isVisible)
    }

    @Test func menuAndIslandPairLayouts() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let nav = SettingsNavigation()
        nav.islandEditor = .pairs
        model.change {
            $0.leftReadings = [.init(.cpu, field: .cpuLoad), .init(.memory, field: .memoryLoad)]
            $0.rightReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
            $0.pairs = [Pair(.cpu, .memory), Pair(.network, .battery)]
            $0.lines[.battery]?.field = .duration
        }
        let locale = PluginID.memory.title
        let views = NativeLayoutTests()
        try await views.draw(VStack { IslandSettings(model: model, navigation: nav) }
            .background(Color(nsColor: .windowBackgroundColor)), as: "PickerIsland-" + locale,
            size: CGSize(width: 544, height: 430), dark: false)
        try await views.draw(PairEditor(model: model, draft: .constant(nil))
            .background(Color(nsColor: .windowBackgroundColor)), as: "PickerMenu-" + locale,
            size: CGSize(width: 544, height: 450))
    }

    @Test func longestTitlesFitAtMinimumWidth() {
        let cell = CenteredPickerCell(textCell: "", pullsDown: false)
        cell.controlSize = .small
        for id in PluginID.metrics {
            let options: [(CGFloat, [String])] = [
                (PairColumns.item, [id.title]),
                (PairColumns.mark, IslandContent.marks(id).map { $0.title }),
                (141, id.manifest.fields.map { $0.title }),
                (166, TemperatureSource.allCases.map { $0.title })
            ]
            for (width, titles) in options {
                for title in titles {
                    let text = cell.fittedTitle(NSAttributedString(string: title), width: width)
                    #expect(text.size().width <= width - 32, "Overflow: \(title)")
                }
            }
        }
    }

    @Test func selectionControlsUseTheSharedPopup() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fm = FileManager.default
        for directory in ["App", "Share"] {
            let base = root.appendingPathComponent(directory)
            let files = try #require(fm.enumerator(at: base, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                let source = try String(contentsOf: file, encoding: .utf8)
                let bare = source.ranges(of: /\bPicker\s*[(\{]/).count
                let segmented = source.ranges(of: /\.pickerStyle\s*\(\s*\.segmented\s*\)/).count
                #expect(bare == segmented, "Use CenteredPicker for dropdowns in \(file.lastPathComponent)")
                if file.lastPathComponent != "CenteredPicker.swift" {
                    #expect(!source.contains(/\b(NSPopUpButton|NSComboBox)\s*[(]/),
                            "Unstyled native popup in \(file.lastPathComponent)")
                }
            }
        }
    }
}
