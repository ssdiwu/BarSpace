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
        let widths = buttons(host).map { $0.bounds.width }
        print("Pair widths", widths)
        try #require(widths.count == 14)
        let spread = try #require(widths.max()) - #require(widths.min())
        #expect(spread <= 1)
        model.change {
            $0.rightReadings = [.init(.cpu), .init(.memory)]
        }
        try await Task.sleep(for: .milliseconds(120))
        host.layoutSubtreeIfNeeded()
        let noUnits = buttons(host).map { $0.bounds.width }
        try #require(noUnits.count == 12)
        let minimum = try #require(noUnits.min())
        let maximum = try #require(noUnits.max())
        #expect(maximum - minimum <= 1 && minimum > widths[0])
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

    @Test func shortMenuSelectionsShareTheNarrowRow() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change {
            $0.pairs = [Pair(.cpu, .memory)]
            $0.lines[.cpu] = LineStyle(id: .cpu)
            var memory = LineStyle(id: .memory)
            memory.field = .swap
            $0.lines[.memory] = memory
        }
        let rect = CGRect(x: 0, y: 0, width: 544, height: 480)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let editor = PairEditor(model: model, draft: .constant(nil))
        let host = NSHostingView(rootView: editor)
        host.sizingOptions = []
        window.contentView = host
        host.frame = rect
        try await Task.sleep(for: .milliseconds(110))
        host.layoutSubtreeIfNeeded()
        let cells = buttons(host)
        try #require(cells.count == 7)
        #expect(cells.filter { $0.title == Mark.icon.title }.count == 2)
        #expect(cells.contains { $0.title == Field.swap.title })
        print("Short menu widths", cells.map { $0.bounds.width })
        for cell in cells { #expect(abs(cell.bounds.width - 100) <= 1) }
        #expect(!window.isVisible)
        try await NativeLayoutTests().draw(editor.background(Color(nsColor: .windowBackgroundColor)),
            as: "MenuShort", size: CGSize(width: 544, height: 300), dark: false)
    }

    @Test func singleAndDraftUseTheSameColumns() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change {
            $0.leftReadings = [.init(.network, field: .upload)]
            $0.rightReadings = []
            $0.pairs = [Pair(.network, .memory)]
            $0.lines[.network]?.field = .download
        }
        let nav = SettingsNavigation()
        nav.islandEditor = .individual
        let rect = CGRect(x: 0, y: 0, width: 638, height: 800)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let single = NSHostingView(rootView: VStack { IslandSettings(model: model, navigation: nav) })
        single.sizingOptions = []
        window.contentView = single
        single.frame = rect
        try await Task.sleep(for: .milliseconds(110))
        single.layoutSubtreeIfNeeded()
        let fields = buttons(single)
        try #require(fields.count == 4)
        let first = fields[0].convert(fields[0].bounds, to: single)
        for button in fields {
            let frame = button.convert(button.bounds, to: single)
            #expect(abs(frame.minX - first.minX) <= 1 && abs(frame.maxX - first.maxX) <= 1)
        }
        let editor = PairEditor(model: model, draft: .constant(PairDraft(first: .cpu)))
        let menu = NSHostingView(rootView: editor)
        menu.sizingOptions = []
        window.contentView = menu
        menu.frame = rect
        try await Task.sleep(for: .milliseconds(110))
        menu.layoutSubtreeIfNeeded()
        let controls = buttons(menu)
        try #require(controls.count == 11)
        let cells = controls.map { $0.convert($0.bounds, to: menu) }
        let start = try #require(cells.map(\.minX).min())
        #expect(cells.filter { abs($0.minX - start) <= 1 }.count == 4)
        for cell in cells {
            #expect(abs(cell.width - cells[0].width) <= 1)
        }
        #expect(!window.isVisible)
    }

    @Test func longestTitlesFitAtMinimumWidth() {
        let cell = CenteredPickerCell(textCell: "", pullsDown: false)
        cell.controlSize = .small
        for id in PluginID.metrics {
            let columns = PairColumns(fields: id.manifest.fields, marks: [nil] + IslandContent.marks(id).map(Optional.some))
            let options: [(CGFloat, [String])] = [
                (PairColumns.item, [id.title]),
                (columns.mark, IslandContent.marks(id).map { $0.title } + [L10n.text("Settings.island.followMenu")]),
                (141, id.manifest.fields.map { $0.title }),
                (columns.reading, id.manifest.fields.map { $0.title }),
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
