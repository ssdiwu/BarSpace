import Foundation

public enum NetworkWidth: String, Codable, CaseIterable, Sendable {
    case reserved, fitted
    public var title: String {
        switch self {
        case .reserved: L10n.text("Core.networkWidth.reserved")
        case .fitted: L10n.text("Core.networkWidth.fitted")
        }
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    public var appearance = Appearance.system
    /// Percentages affect background materials only. Keep the legacy panel key.
    public static let panelOpacityRange = 0...100
    public var panelOpacity = 100
    public var islandOpacity = 100
    public var panelFrost = 0
    public var islandFrost = 0
    /// How far the notch fade reaches into the cards, in logical points.
    /// Keep it top-level so older v1 readers preserve it on save.
    public static let islandFadeDepthRange = 3...6
    public var islandFadeDepth = Self.islandFadeDepthRange.lowerBound
    // Keep these outside the strictly validated v1 island object for rollback.
    public var islandAvoidsMenu = false
    public var cpuTemperatureSource: TemperatureSource = .cpuMean
    public var cpuTrendTemperature = false
    public var dock = false
    public var plugins = Dictionary(uniqueKeysWithValues: PluginID.allCases.map { ($0, PluginPreferences($0)) })
    public var order = PluginID.metrics
    public var pairs = [Pair(.cpu, .memory)]
    public var singles = Dictionary(uniqueKeysWithValues: PluginID.metrics.map { ($0, SingleStyle(id: $0)) })
    public var lines = Dictionary(uniqueKeysWithValues: PluginID.metrics.map { ($0, LineStyle(id: $0)) })
    public var menuAppearance = ReadingAppearance.menu
    public var islandAppearance = ReadingAppearance.island
    public var islandSizing = IslandSizing()
    public var gap = 3
    public var markGap = 2
    public var usagePeriod = UsagePeriod.today
    public var networkWidth: NetworkWidth = .reserved
    /// Padding above the minimum width. A zero value always fits tightly.
    public var extraWidth = 0
    public var island = IslandPreferences()
    // Older releases validate the nested island object strictly. Unknown top-level
    // preferences survive their read/modify/write cycle, so keep extra slots here.
    private var leftExtra: [IslandContent]?
    private var rightExtra: [IslandContent]?

    public var leftReadings: [IslandContent] {
        get { [island.left, leftExtra?.first].compactMap { $0 } }
        set { island.left = newValue.first; leftExtra = Self.extra(newValue, previous: leftExtra) }
    }

    public var rightReadings: [IslandContent] {
        get { [island.right, rightExtra?.first].compactMap { $0 } }
        set { island.right = newValue.first; rightExtra = Self.extra(newValue, previous: rightExtra) }
    }

    public mutating func swapIslandSides() {
        // Move legacy slots intact. Reordering is not an explicit removal.
        (island.left, island.right) = (island.right, island.left)
        (leftExtra, rightExtra) = (rightExtra, leftExtra)
    }

    // Daily 25 saved a third slot. Keep it for rollback without promoting
    // it when a visible plugin is disabled. Explicit removal clears extras.
    private static func extra(_ items: [IslandContent], previous: [IslandContent]?) -> [IslandContent]? {
        guard items.count >= 2 else { return nil }
        var extra = [items[1]]
        if let previous, previous.count == 2 { extra.append(previous[1]) }
        return extra
    }

    private static func normalizeWing(_ first: inout IslandContent?, _ extra: inout [IslandContent]?) {
        guard let saved = extra else { return }
        var valid = saved.prefix(2).compactMap(IslandPreferences.valid)
        if first == nil && !valid.isEmpty { first = valid.removeFirst() }
        extra = valid.isEmpty ? nil : valid
    }

    // Daily 26 preserves this top-level object but may edit or remove the original
    // readings. A slot can only regain its style if the same reading is still there.
    private struct WingStyle: Codable {
        let plugin: PluginID
        let field: Field
        let mark: Mark?
        let iconOnly: Bool?
        let unit: UnitStyle?

        init?(_ item: IslandContent?) {
            guard let item, item.mark != nil || item.iconOnly || item.unit != .compact else { return nil }
            plugin = item.plugin
            field = item.field
            mark = item.mark
            iconOnly = item.iconOnly ? true : nil
            unit = item.unit == .compact ? nil : item.unit
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            plugin = try c.decode(PluginID.self, forKey: .plugin)
            field = try c.decode(Field.self, forKey: .field)
            mark = c.contains(.mark) ? try c.decode(Mark.self, forKey: .mark) : nil
            iconOnly = c.contains(.iconOnly) ? try c.decode(Bool.self, forKey: .iconOnly) : nil
            unit = c.contains(.unit) ? try c.decode(UnitStyle.self, forKey: .unit) : nil
            guard plugin.isMetric, plugin.manifest.fields.contains(field),
                  mark.map(IslandContent.marks(plugin).contains) ?? true else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
        }

        func restored(_ item: IslandContent?) -> IslandContent? {
            guard item?.plugin == plugin, item?.field == field else { return nil }
            return IslandContent(plugin, field: field, mark: mark, iconOnly: iconOnly ?? false, unit: unit ?? .compact)
        }
    }

    public var cableNotices = false
    public var wipeDuration = WipeDuration.minute
    public var awakeMode = AwakeMode.system
    /// Only an explicit zero means until stopped manually. Preserve out-of-range
    /// input to require correction in the sleep editor, never coerce it to zero.
    public var awakeMinutes = 0
    public var hasValidAwakeDuration: Bool { AwakeMode.durationRange.contains(awakeMinutes) }
    /// nil means no decision, including upgrades from manual-only versions.
    public var clipboardRecording: Bool?
    public var retention = Retention.day

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case appearance, panelOpacity, islandOpacity, panelFrost, islandFrost, islandFadeDepth, dock
        case plugins, screenshotEnabled, cableTool, cableNotices
        case menuAppearance, islandAppearance, islandSizing
        case order, pairs, singles, lines, gap, markGap, usagePeriod, networkWidth, extraWidth
        case island, leftExtra, rightExtra, islandStyles
        case hiddenIslandRows, islandAvoidsMenu, cpuTemperatureSource, cpuTrendTemperature
        case wipeDuration, awakeMode, awakeMinutes, clipboardRecording, retention
    }

    // A shortcut has no display positions. Check before normalization can discard them.
    fileprivate var validScreenshotPlacement: Bool {
        (plugins[.screenshot]?.locations.isEmpty ?? true) &&
        !order.contains(.screenshot) && !pairs.contains(where: { $0.contains(.screenshot) }) &&
        singles[.screenshot] == nil && lines[.screenshot] == nil &&
        !island.order.contains(.screenshot) && island.left?.plugin != .screenshot && island.right?.plugin != .screenshot &&
        leftExtra?.contains(where: { $0.plugin == .screenshot }) != true &&
        rightExtra?.contains(where: { $0.plugin == .screenshot }) != true
    }

    // Older v1 readers preserve unknown top-level values but reject unknown PluginIDs.
    public func encode(to encoder: Encoder) throws {
        guard validScreenshotPlacement else {
            throw EncodingError.invalidValue(self, .init(codingPath: encoder.codingPath,
                                                        debugDescription: "Unexpected screenshot placement"))
        }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(appearance, forKey: .appearance)
        if menuAppearance != .menu { try c.encode(menuAppearance, forKey: .menuAppearance) }
        if islandAppearance != .island { try c.encode(islandAppearance, forKey: .islandAppearance) }
        if islandSizing != IslandSizing() { try c.encode(islandSizing, forKey: .islandSizing) }
        try c.encode(panelOpacity, forKey: .panelOpacity)
        try c.encode(islandOpacity, forKey: .islandOpacity)
        try c.encode(panelFrost, forKey: .panelFrost)
        try c.encode(islandFrost, forKey: .islandFrost)
        try c.encode(islandFadeDepth, forKey: .islandFadeDepth)
        try c.encode(dock, forKey: .dock)
        if islandAvoidsMenu { try c.encode(true, forKey: .islandAvoidsMenu) }
        if cpuTemperatureSource != .cpuMean { try c.encode(cpuTemperatureSource, forKey: .cpuTemperatureSource) }
        if cpuTrendTemperature { try c.encode(true, forKey: .cpuTrendTemperature) }
        var entries = plugins
        let screenshot = entries.removeValue(forKey: .screenshot)
        // v1 readers reject unfamiliar plugin IDs but preserve new top-level fields.
        try c.encodeIfPresent(entries.removeValue(forKey: .cables), forKey: .cableTool)
        if cableNotices { try c.encode(true, forKey: .cableNotices) }
        try c.encode(entries, forKey: .plugins)
        try c.encodeIfPresent(screenshot?.enabled, forKey: .screenshotEnabled)
        try c.encode(order, forKey: .order)
        try c.encode(pairs, forKey: .pairs)
        try c.encode(singles, forKey: .singles)
        try c.encode(lines, forKey: .lines)
        try c.encode(gap, forKey: .gap)
        try c.encode(markGap, forKey: .markGap)
        try c.encode(usagePeriod, forKey: .usagePeriod)
        try c.encode(networkWidth, forKey: .networkWidth)
        try c.encode(extraWidth, forKey: .extraWidth)
        try c.encode(island, forKey: .island)
        try c.encodeIfPresent(leftExtra, forKey: .leftExtra)
        try c.encodeIfPresent(rightExtra, forKey: .rightExtra)
        let rows = [
            "left": island.left, "leftExtra": leftExtra?.first,
            "right": island.right, "rightExtra": rightExtra?.first
        ].compactMapValues { $0 }
        let styles = rows.compactMapValues { WingStyle($0) }
        if !styles.isEmpty { try c.encode(styles, forKey: .islandStyles) }
        // Daily 27 rejects new style keys. IslandContent encodes only plugin and field.
        let hidden = rows.filter { $0.value.isHidden }
        if !hidden.isEmpty { try c.encode(hidden, forKey: .hiddenIslandRows) }
        try c.encode(wipeDuration, forKey: .wipeDuration)
        try c.encode(awakeMode, forKey: .awakeMode)
        try c.encode(awakeMinutes, forKey: .awakeMinutes)
        try c.encodeIfPresent(clipboardRecording, forKey: .clipboardRecording)
        try c.encode(retention, forKey: .retention)
    }

    /// Decode previously absent top-level controls using their initial defaults.
    /// A present but malformed value is an error, not permission to overwrite the original.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.menuAppearance) { menuAppearance = try c.decode(ReadingAppearance.self, forKey: .menuAppearance) }
        if c.contains(.islandAppearance) { islandAppearance = try c.decode(ReadingAppearance.self, forKey: .islandAppearance) }
        if c.contains(.islandSizing) { islandSizing = try c.decode(IslandSizing.self, forKey: .islandSizing) }
        if c.contains(.appearance) { appearance = try c.decode(Appearance.self, forKey: .appearance) }
        if c.contains(.panelOpacity) { panelOpacity = try c.decode(Int.self, forKey: .panelOpacity) }
        // Older versions stored one value for both windows. Copy it only on import.
        islandOpacity = c.contains(.islandOpacity) ? try c.decode(Int.self, forKey: .islandOpacity) : panelOpacity
        // On upgrade compensate for the lost background diffusion once.
        // Explicit values, including zero, always win on subsequent loads.
        if !c.contains(.islandOpacity) && !c.contains(.panelFrost) && !c.contains(.islandFrost) {
            // Map the former 30...100 slider inversely to 100...0.
            let oldOpacity = min(100, max(30, panelOpacity))
            panelFrost = (100 - oldOpacity) * 100 / 70
            islandFrost = panelFrost
        }
        if c.contains(.panelFrost) { panelFrost = try c.decode(Int.self, forKey: .panelFrost) }
        if c.contains(.islandFrost) { islandFrost = try c.decode(Int.self, forKey: .islandFrost) }
        if c.contains(.islandFadeDepth) { islandFadeDepth = try c.decode(Int.self, forKey: .islandFadeDepth) }
        if c.contains(.dock) { dock = try c.decode(Bool.self, forKey: .dock) }
        if c.contains(.islandAvoidsMenu) { islandAvoidsMenu = try c.decode(Bool.self, forKey: .islandAvoidsMenu) }
        if c.contains(.cpuTemperatureSource) {
            // Daily 28 offered the battery sensor here. Only that retired value migrates.
            let raw = try c.decode(String.self, forKey: .cpuTemperatureSource)
            guard let source = raw == "battery" ? .cpuMean : TemperatureSource(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .cpuTemperatureSource, in: c,
                                                        debugDescription: "Unknown CPU temperature source")
            }
            cpuTemperatureSource = source
        }
        if c.contains(.cpuTrendTemperature) { cpuTrendTemperature = try c.decode(Bool.self, forKey: .cpuTrendTemperature) }
        if c.contains(.plugins) {
            plugins = try c.decode([PluginID: PluginPreferences].self, forKey: .plugins)
            // The preview stored a normal plugin row. Never arbitrate two sources.
            if plugins[.screenshot] != nil && c.contains(.screenshotEnabled) {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
        }
        if c.contains(.cableTool) {
            guard !c.contains(.plugins) || plugins[.cables] == nil else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            plugins[.cables] = try c.decode(PluginPreferences.self, forKey: .cableTool)
        }
        if c.contains(.cableNotices) { cableNotices = try c.decode(Bool.self, forKey: .cableNotices) }
        if c.contains(.screenshotEnabled) {
            setEnabled(.screenshot, try c.decode(Bool.self, forKey: .screenshotEnabled))
        }
        if c.contains(.order) { order = try c.decode([PluginID].self, forKey: .order) }
        if c.contains(.pairs) { pairs = try c.decode([Pair].self, forKey: .pairs) }
        if c.contains(.singles) { singles = try c.decode([PluginID: SingleStyle].self, forKey: .singles) }
        if c.contains(.lines) { lines = try c.decode([PluginID: LineStyle].self, forKey: .lines) }
        if c.contains(.gap) { gap = try c.decode(Int.self, forKey: .gap) }
        if c.contains(.markGap) { markGap = try c.decode(Int.self, forKey: .markGap) }
        if c.contains(.usagePeriod) { usagePeriod = try c.decode(UsagePeriod.self, forKey: .usagePeriod) }
        if c.contains(.networkWidth) { networkWidth = try c.decode(NetworkWidth.self, forKey: .networkWidth) }
        if c.contains(.extraWidth) { extraWidth = try c.decode(Int.self, forKey: .extraWidth) }
        if c.contains(.island) { island = try c.decode(IslandPreferences.self, forKey: .island) }
        if c.contains(.leftExtra) { leftExtra = try c.decode([IslandContent].self, forKey: .leftExtra) }
        if c.contains(.rightExtra) { rightExtra = try c.decode([IslandContent].self, forKey: .rightExtra) }
        if c.contains(.islandStyles) {
            let styles = try c.decode([String: WingStyle].self, forKey: .islandStyles)
            if let item = styles["left"]?.restored(island.left) { island.left = item }
            if let item = styles["right"]?.restored(island.right) { island.right = item }
            if let item = styles["leftExtra"]?.restored(leftExtra?.first) { leftExtra?[0] = item }
            if let item = styles["rightExtra"]?.restored(rightExtra?.first) { rightExtra?[0] = item }
        }
        if c.contains(.hiddenIslandRows) {
            let hidden = try c.decode([String: IslandContent].self, forKey: .hiddenIslandRows)
            for (slot, identity) in hidden {
                guard identity.plugin.isMetric, identity.plugin.manifest.fields.contains(identity.field) else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                // An older writer can replace or remove a row without updating this record.
                func matches(_ item: IslandContent?) -> Bool {
                    item?.plugin == identity.plugin && item?.field == identity.field
                }
                switch slot {
                case "left": if matches(island.left) { island.left?.isHidden = true }
                case "right": if matches(island.right) { island.right?.isHidden = true }
                case "leftExtra": if matches(leftExtra?.first) { leftExtra?[0].isHidden = true }
                case "rightExtra": if matches(rightExtra?.first) { rightExtra?[0].isHidden = true }
                default: throw CocoaError(.fileReadUnsupportedScheme)
                }
            }
        }
        if c.contains(.wipeDuration) { wipeDuration = try c.decode(WipeDuration.self, forKey: .wipeDuration) }
        if c.contains(.awakeMode) { awakeMode = try c.decode(AwakeMode.self, forKey: .awakeMode) }
        if c.contains(.awakeMinutes) { awakeMinutes = try c.decode(Int.self, forKey: .awakeMinutes) }
        clipboardRecording = try c.decodeIfPresent(Bool.self, forKey: .clipboardRecording)
        if c.contains(.retention) { retention = try c.decode(Retention.self, forKey: .retention) }
        guard validScreenshotPlacement else { throw CocoaError(.fileReadUnsupportedScheme) }
        normalize()
    }

    fileprivate static func recognizes(_ key: String) -> Bool {
        CodingKeys(stringValue: key) != nil
    }

    public func isEnabled(_ id: PluginID) -> Bool { plugins[id]?.enabled == true }

    public func isOffered(_ id: PluginID, at location: Location) -> Bool {
        id.manifest.locations.contains(location)
    }

    public func isShown(_ id: PluginID, at location: Location) -> Bool {
        isEnabled(id) && isOffered(id, at: location) && plugins[id]?.locations.contains(location) == true
    }

    public func action(_ id: PluginID, at surface: PluginSurface) -> PluginAction? {
        guard isEnabled(id), let entry = id.manifest.entry(at: surface) else { return nil }
        if let gate = entry.visibility, !isShown(id, at: gate) { return nil }
        if (surface == .island || surface == .islandDrop) && !island.enabled { return nil }
        return entry.action
    }

    public func tools(at surface: PluginSurface) -> [PluginID] {
        PluginCatalog.all.compactMap { item in
            guard item.kind == .action, action(item.id, at: surface) != nil else { return nil }
            return item.id
        }
    }

    public mutating func setEnabled(_ id: PluginID, _ value: Bool) {
        plugins[id, default: .init(id)].enabled = value
    }

    public mutating func show(_ id: PluginID, at location: Location, _ value: Bool) {
        guard isOffered(id, at: location) else { return }
        if value {
            plugins[id, default: .init(id)].locations.insert(location)
        } else {
            plugins[id, default: .init(id)].locations.remove(location)
        }
    }

    public func single(_ id: PluginID) -> SingleStyle { singles[id] ?? .init(id: id) }
    public func line(_ id: PluginID) -> LineStyle { lines[id] ?? .init(id: id) }
    public func pair(for plugin: PluginID) -> Pair? { pairs.first { $0.contains(plugin) } }

    public func paired(_ id: PluginID) -> Bool {
        pair(for: id)?.members.allSatisfy { isShown($0, at: .menu) } == true
    }

    public var activeMetrics: Set<PluginID> { Set(PluginID.metrics.filter(isEnabled)) }
    public var visibleMetrics: [PluginID] { order.filter { isShown($0, at: .menu) } }
    public var overviewItems: [PluginID] { order.filter { isShown($0, at: .overview) } }
    public var islandItems: [PluginID] { island.order.filter { isShown($0, at: .island) } }

    public func islandReadings(_ key: KeyPath<Preferences, [IslandContent]>) -> [IslandContent] {
        guard island.enabled else { return [] }
        return self[keyPath: key].filter { !$0.isHidden && isShown($0.plugin, at: .island) }
    }

    /// Includes the hidden half of each pair. Reordering and hiding commute.
    public var blocks: [[PluginID]] {
        var used = Set<PluginID>()
        var items: [[PluginID]] = []
        for id in order where !used.contains(id) {
            let block = pair(for: id)?.members ?? [id]
            used.formUnion(block)
            items.append(block)
        }
        return items
    }
    public var menuColumns: [MenuColumn] {
        var columns: [MenuColumn] = blocks.compactMap { block in
            let visible = block.filter { isShown($0, at: .menu) }
            switch visible.count {
            case 2: return .pair(Pair(visible[0], visible[1]))
            case 1: return .single(visible[0])
            default: return nil
            }
        }
        columns += tools(at: .menu).map(MenuColumn.single)
        return columns.isEmpty ? [.fallback] : columns
    }

    public func previewingOnly(_ id: PluginID) -> Self {
        var preview = self
        preview.pairs.removeAll()
        preview.setEnabled(id, true)
        for candidate in PluginID.allCases { preview.show(candidate, at: .menu, candidate == id) }
        preview.extraWidth = 0
        return preview
    }

    public func canMove(_ id: PluginID, offset: Int) -> Bool {
        guard let i = blocks.firstIndex(where: { $0.contains(id) }) else { return false }
        return abs(offset) == 1 && blocks.indices.contains(i + offset)
    }

    public mutating func move(_ id: PluginID, offset: Int) {
        var groups = blocks
        guard canMove(id, offset: offset), let i = groups.firstIndex(where: { $0.contains(id) }) else { return }
        groups.swapAt(i, i + offset)
        order = groups.flatMap { $0 }
    }

    @discardableResult
    public mutating func pair(_ first: PluginID, _ second: PluginID) -> Bool {
        guard first != second, first.isMetric, second.isMetric, isEnabled(first), isEnabled(second),
              pair(for: first) == nil, pair(for: second) == nil else { return false }
        pairs.append(Pair(first, second))
        show(first, at: .menu, true)
        show(second, at: .menu, true)
        order = blocks.flatMap { $0 }
        return true
    }

    public mutating func unpair(_ pair: Pair) {
        pairs.removeAll { $0.id == pair.id }
    }

    public mutating func flip(_ pair: Pair) {
        guard let i = pairs.firstIndex(where: { $0.id == pair.id }) else { return }
        pairs[i].flip()
        order = blocks.flatMap { $0 }
    }

    /// Choosing a row of another pair is a swap, never a duplicate or destructive move.
    public mutating func replace(_ old: PluginID, with next: PluginID) {
        guard next.isMetric, isEnabled(next), old != next,
              let group = pairs.firstIndex(where: { $0.contains(old) }),
              let a = order.firstIndex(of: old), let b = order.firstIndex(of: next) else { return }
        if pairs[group].contains(next) {
            flip(pairs[group])
            // Selecting a hidden member explicitly offers to show it. A plain
            // "swap" button continues to preserve both visibility preferences.
            show(next, at: .menu, true)
            return
        }
        let other = pairs.firstIndex { $0.contains(next) }
        pairs[group].replace(old, with: next)
        if let other { pairs[other].replace(next, with: old) }
        order.swapAt(a, b)
        show(next, at: .menu, true)
        order = blocks.flatMap { $0 }
    }

    /// Restore display choices only. Leave enabled plugins and business settings untouched.
    public mutating func resetMenu() {
        let defaults = Self()
        order = defaults.order
        pairs = defaults.pairs
        singles = defaults.singles
        lines = defaults.lines
        menuAppearance = defaults.menuAppearance
        gap = defaults.gap
        markGap = defaults.markGap
        networkWidth = defaults.networkWidth
        extraWidth = defaults.extraWidth
        for id in PluginID.allCases where isOffered(id, at: .menu) {
            show(id, at: .menu, defaults.isShown(id, at: .menu))
        }
    }

    public mutating func normalize() {
        func percent(_ n: Int) -> Int { min(Self.panelOpacityRange.upperBound, max(Self.panelOpacityRange.lowerBound, n)) }
        panelOpacity = percent(panelOpacity)
        islandOpacity = percent(islandOpacity)
        panelFrost = percent(panelFrost)
        islandFrost = percent(islandFrost)
        islandFadeDepth = min(Self.islandFadeDepthRange.upperBound, max(Self.islandFadeDepthRange.lowerBound, islandFadeDepth))
        gap = min(9, max(1, gap))
        markGap = min(8, max(0, markGap))
        menuAppearance.normalize()
        islandAppearance.normalize()
        islandSizing.normalize()
        extraWidth = min(144, max(0, extraWidth))
        var seen = Set<PluginID>()
        order = (order + PluginID.metrics).filter { $0.isMetric && seen.insert($0).inserted }
        seen.removeAll()
        pairs = pairs.filter { pair in
            guard pair.top != pair.bottom, pair.top.isMetric, pair.bottom.isMetric,
                  !seen.contains(pair.top), !seen.contains(pair.bottom) else { return false }
            seen.formUnion(pair.members)
            return true
        }
        order = blocks.flatMap { $0 }
        for id in PluginID.allCases {
            var spec = plugins[id] ?? PluginPreferences(id)
            spec.locations.formIntersection(id.manifest.locations)
            if id.manifest.entry(at: .sharing) != nil { spec.locations.insert(.sharing) }
            plugins[id] = spec
            if id.isMetric {
                singles[id, default: SingleStyle(id: id)].normalize(id)
                lines[id, default: LineStyle(id: id)].normalize(id)
            } else {
                singles.removeValue(forKey: id)
                lines.removeValue(forKey: id)
            }
        }
        island.normalize()
        Self.normalizeWing(&island.left, &leftExtra)
        Self.normalizeWing(&island.right, &rightExtra)
    }
}

/// Codable schema kept separate from app defaults for atomic write and round-trip tests.
public struct PreferencesFile: Codable, Sendable {
    public let version: Int
    public var preferences: Preferences

    public init(_ value: Preferences) {
        version = 1
        preferences = value
        // Leave invalid placements visible to the throwing encoder.
        if value.validScreenshotPlacement { preferences.normalize() }
    }

    public func data() throws -> Data { try JSONEncoder().encode(self) }

    public static func decode(_ data: Data) throws -> Preferences {
        try checked(data).preferences
    }

    /// One validation path for loading, updating and saving. Retain only the
    /// opaque values that the v1 encoder cannot reproduce itself.
    private struct Checked {
        let preferences: Preferences
        var outer: JSONMembers
        var extra: [String: Data]
    }

    private static func checked(_ data: Data) throws -> Checked {
        let file = try JSONDecoder().decode(Self.self, from: data)
        guard file.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
        var outer = try JSONMembers(data)
        guard let payload = outer.fields.removeValue(forKey: "preferences") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        outer.fields.removeValue(forKey: "version")
        let fields = try JSONMembers(payload, checking: Set(nested.keys))
        var extra: [String: Data] = [:]
        for (name, raw) in fields.fields {
            if let shape = nested[name] {
                try shape.check(JSONSerialization.jsonObject(with: raw))
            } else if !Preferences.recognizes(name) {
                extra[name] = raw
            }
        }
        return Checked(preferences: file.preferences, outer: outer, extra: extra)
    }

    /// Recheck the file actually on disk, even if it changed after load. For a
    /// normal v1 save, encode the new file once and never re-encode the old one.
    func data(preserving original: Data) throws -> Data {
        let prior = try Self.checked(original)
        guard !prior.outer.fields.isEmpty || !prior.extra.isEmpty else { return try data() }
        var result = prior.outer
        result.fields["version"] = try JSONEncoder().encode(version)
        var updated = try JSONMembers(JSONEncoder().encode(preferences))
        updated.fields.merge(prior.extra) { current, _ in current }
        result.fields["preferences"] = try updated.encoded()
        return try result.encoded()
    }

    /// Codable validates types, required fields and enum values. It ignores
    /// additional object members, so separately check only the nested keys
    /// present in the source. Missing legacy fields still use Codable defaults.
    private enum Shape: Sendable {
        case leaf
        case object([String: Shape])
        indirect case array(Shape)
        indirect case pluginMap(Shape, metricsOnly: Bool)

        func check(_ value: Any) throws {
            let unsupported = CocoaError(.fileReadUnsupportedScheme)
            switch self {
            case .leaf: break
            case let .object(known):
                if value is NSNull { return } // Optional island wing.
                guard let object = value as? [String: Any] else { throw unsupported }
                for (name, member) in object {
                    guard let child = known[name] else { throw unsupported }
                    try child.check(member)
                }
            case let .array(element):
                guard let array = value as? [Any] else { throw unsupported }
                for member in array { try element.check(member) }
            case let .pluginMap(element, metricsOnly):
                // Enum-keyed dictionaries use alternating IDs and values.
                guard let array = value as? [Any], array.count.isMultiple(of: 2) else { throw unsupported }
                var seen = Set<PluginID>()
                for i in stride(from: 0, to: array.count, by: 2) {
                    guard let name = array[i] as? String, let id = PluginID(rawValue: name),
                          seen.insert(id).inserted, !metricsOnly || id.isMetric else { throw unsupported }
                    try element.check(array[i + 1])
                }
            }
        }
    }

    // v1 nested wire keys only. The envelope and top-level preferences remain
    // extensible because we can preserve their unknown members verbatim.
    private static let nested: [String: Shape] = {
        let reading = Shape.object(["face": .leaf, "weight": .leaf, "pointSize": .leaf,
                                    "monospacedDigits": .leaf, "iconSize": .leaf, "lineGap": .leaf, "alignment": .leaf])
        let wing = Shape.object(["plugin": .leaf, "field": .leaf])
        let style = Shape.object(["plugin": .leaf, "field": .leaf, "mark": .leaf, "iconOnly": .leaf, "unit": .leaf])
        let part = Shape.object(["hidden": .object([:]), "icon": .object([:]), "field": .object(["_0": .leaf])])
        let dial = Shape.object(["outer": part, "inner": part, "center": part,
                                 "top": part, "bottom": part, "hideText": .leaf])
        return [
            "menuAppearance": reading, "islandAppearance": reading,
            "islandSizing": .object(["equalWidth": .leaf, "leftWidth": .leaf, "rightWidth": .leaf,
                                     "padding": .leaf, "markGap": .leaf, "networkWidth": .leaf]),
            "cableTool": .object(["enabled": .leaf, "locations": .leaf]),
            "plugins": .pluginMap(.object(["enabled": .leaf, "locations": .leaf]), metricsOnly: false),
            "lines": .pluginMap(.object(["mark": .leaf, "field": .leaf, "unit": .leaf]), metricsOnly: true),
            "singles": .pluginMap(.object(["mark": .leaf, "first": .leaf, "second": .leaf, "vertically": .leaf,
                                           "unit": .leaf, "hideText": .leaf, "dial": dial]), metricsOnly: true),
            "pairs": .array(.object(["top": .leaf, "bottom": .leaf])),
            "leftExtra": .array(wing), "rightExtra": .array(wing),
            "islandStyles": .object(["left": style, "leftExtra": style, "right": style, "rightExtra": style]),
            "hiddenIslandRows": .object(["left": wing, "leftExtra": wing, "right": wing, "rightExtra": wing]),
            "island": .object(["enabled": .leaf, "hover": .leaf, "feedback": .leaf, "allowWithoutNotch": .leaf,
                               "left": wing, "right": wing, "onPowerChange": .leaf, "onChargeLimit": .leaf,
                               "onCopySuccess": .leaf, "onCopyFailure": .leaf, "order": .leaf])
        ]
    }()
}

/// Split only the two already decoded JSON objects. Keep unknown payloads as
/// original bytes: converting an opaque number through Double can change it.
private struct JSONMembers {
    var fields: [String: Data] = [:]

    init(_ data: Data, checking: Set<String> = []) throws {
        let bytes = Array(data)
        let decoder = JSONDecoder()
        let corrupt = CocoaError(.fileReadCorruptFile)
        var index = 0
        func whitespace() {
            while index < bytes.count, [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
        }
        func consume(_ byte: UInt8) -> Bool {
            whitespace()
            guard index < bytes.count, bytes[index] == byte else { return false }
            index += 1
            return true
        }
        func stringEnd() throws {
            guard consume(34) else { throw corrupt }
            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                if byte == 34 { return }
                if byte == 92 { index += 1 }
            }
            throw corrupt
        }
        guard consume(123) else { throw corrupt }
        if !consume(125) {
            repeat {
                whitespace()
                let keyStart = index
                try stringEnd()
                let key = try decoder.decode(String.self, from: Data(bytes[keyStart..<index]))
                guard fields[key] == nil, consume(58) else { throw corrupt }
                whitespace()
                let start = index
                var depth = 0
                // Detect shadowed switches and placements only in known structures.
                let checkKeys = checking.contains(key)
                var seen = [Set<String>]()
                while index < bytes.count {
                    let byte = bytes[index]
                    if depth == 0 && (byte == 44 || byte == 125) { break }
                    if byte == 34 {
                        let first = index
                        try stringEnd()
                        let end = index
                        if let level = seen.indices.last, consume(58) {
                            let name = try decoder.decode(String.self, from: Data(bytes[first..<end]))
                            guard seen[level].insert(name).inserted else { throw corrupt }
                        }
                        continue
                    }
                    if checkKeys && byte == 123 { seen.append([]) }
                    if checkKeys && byte == 125 { _ = seen.popLast() }
                    if byte == 91 || byte == 123 { depth += 1 }
                    if byte == 93 || byte == 125 { depth -= 1 }
                    index += 1
                }
                guard start < index, depth == 0 else { throw corrupt }
                fields[key] = Data(bytes[start..<index])
            } while consume(44)
            guard consume(125) else { throw corrupt }
        }
        whitespace()
        guard index == bytes.count else { throw corrupt }
    }

    func encoded() throws -> Data {
        var data = Data([123])
        for (key, value) in fields {
            if data.count > 1 { data.append(44) }
            data.append(try JSONEncoder().encode(key))
            data.append(58)
            data.append(value)
        }
        data.append(125)
        return data
    }
}
