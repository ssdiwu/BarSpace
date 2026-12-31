import Foundation

public enum Mark: String, Codable, CaseIterable, Sendable, Identifiable {
    case icon, label, sparkline, rings, hidden, arrows, words, power, battery
    public var id: Self { self }
    public var title: String {
        switch self {
        case .icon: L10n.text("Core.mark.icon")
        case .label: L10n.text("Core.mark.label")
        case .sparkline: L10n.text("Core.mark.sparkline")
        case .rings: L10n.text("Core.mark.rings")
        case .hidden: L10n.text("Core.mark.hidden")
        case .arrows: L10n.text("Core.mark.arrows")
        case .words: L10n.text("Core.mark.words")
        case .power: L10n.text("Core.mark.power")
        case .battery: L10n.text("Core.mark.battery")
        }
    }
}

public enum UnitStyle: String, Identifiable, Codable, Sendable, CaseIterable {
    case compact = "紧凑", full = "完整单位"
    public var id: Self { self }
    public var title: String {
        switch self {
        case .compact: L10n.text("Core.unitStyle.compact")
        case .full: L10n.text("Core.unitStyle.full")
        }
    }
}

public enum DialPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case outer = "外环", inner = "内环", center = "环心", top = "右上行", bottom = "右下行"
    public var id: Self { self }
    public var title: String {
        switch self {
        case .outer: L10n.text("Core.dialPosition.outer")
        case .inner: L10n.text("Core.dialPosition.inner")
        case .center: L10n.text("Core.dialPosition.center")
        case .top: L10n.text("Core.dialPosition.top")
        case .bottom: L10n.text("Core.dialPosition.bottom")
        }
    }
    public var isRing: Bool { self == .outer || self == .inner }
    public var isText: Bool { self == .top || self == .bottom }
}

public enum DialPart: Hashable, Codable, Identifiable, Sendable {
    case hidden, icon, field(Field)
    public var id: Self { self }
    public func name(for plugin: PluginID) -> String {
        switch self {
        case .hidden: Mark.hidden.title
        case .icon: plugin == .battery ? Mark.power.title : L10n.text("Core.dial.itemIcon")
        case .field(let field): field.title
        }
    }
}

public struct DialStyle: Equatable, Codable, Sendable {
    public var outer: DialPart
    public var inner: DialPart
    public var center: DialPart
    public var top: DialPart
    public var bottom: DialPart
    public var hideText = false

    public init(outer: DialPart, inner: DialPart, center: DialPart, top: DialPart = .hidden, bottom: DialPart = .hidden) {
        self.outer = outer
        self.inner = inner
        self.center = center
        self.top = top
        self.bottom = bottom
    }
    public subscript(position: DialPosition) -> DialPart {
        get {
            switch position {
            case .outer: outer
            case .inner: inner
            case .center: center
            case .top: top
            case .bottom: bottom
            }
        }
        set {
            switch position {
            case .outer: outer = newValue
            case .inner: inner = newValue
            case .center: center = newValue
            case .top: top = newValue
            case .bottom: bottom = newValue
            }
        }
    }
    public var hasSymbol: Bool { outer != .hidden || inner != .hidden || center != .hidden }
    public var textFields: [Field] {
        guard !hideText else { return [] }
        return [top, bottom].compactMap { if case .field(let field) = $0 { return field }; return nil }
    }

    public static let battery = DialStyle(outer: .field(.level), inner: .field(.minutes),
                                          center: .icon, top: .field(.hours), bottom: .field(.minutes))

    public static func choices(_ plugin: PluginID, _ position: DialPosition) -> [DialPart] {
        var options: [DialPart] = []
        if position == .center { options.append(.icon) }
        if plugin == .battery {
            let fields: [Field]
            switch position {
            case .outer, .inner: fields = [.level, .minutes, .health, .limit, .progress]
            case .center: fields = [.level, .hours, .minutes, .batteryTemperature, .health, .limit]
            case .top, .bottom: fields = [.hours, .minutes, .runtime, .duration, .level, .batteryTemperature,
                                         .watts, .health, .supply, .limit]
            }
            options += fields.map(DialPart.field)
        } else {
            options += plugin.manifest.fields.filter {
                $0.isPercentage || ($0 == .cpuTemperature && position == .center)
            }.map(DialPart.field)
        }
        if position != .outer || plugin == .battery { options.append(.hidden) }
        return options
    }
    public mutating func normalize(for id: PluginID) {
        for position in DialPosition.allCases where !position.isText || id == .battery {
            let choices = Self.choices(id, position)
            if !choices.contains(self[position]) { self[position] = choices.first ?? .hidden }
        }
        if !hasSymbol { hideText = false }
        if id == .battery && !hasSymbol && textFields.isEmpty { outer = .field(.level) }
    }
}

public struct SingleStyle: Equatable, Codable, Sendable {
    public var mark: Mark
    public var first: Field
    public var second: Field?
    public var vertically: Bool
    public var unit: UnitStyle = .compact
    public var hideText: Bool = false
    public var dial: DialStyle

    public init(id: PluginID) {
        mark = id == .network ? .arrows : id == .battery ? .rings : .icon
        first = id.manifest.fields.first ?? .level
        second = switch id {
        case .cpu: .cpuTemperature
        case .memory: .memoryUsed
        case .disk: .diskLoad
        case .network: .download
        default: nil
        }
        vertically = id != .memory
        dial = switch id {
        case .cpu: .init(outer: .field(.cpuLoad), inner: .field(.cpuUser), center: .field(.cpuTemperature))
        case .memory: .init(outer: .field(.memoryLoad), inner: .hidden, center: .icon)
        case .disk: .init(outer: .field(.diskLoad), inner: .hidden, center: .icon)
        default: .battery
        }
    }
    public static func marks(_ id: PluginID) -> [Mark] {
        switch id {
        case .network: [.arrows, .words, .hidden]
        case .battery: [.rings]
        default: [.icon, .label, .sparkline, .rings, .hidden]
        }
    }
    public mutating func setFirst(_ field: Field) {
        if field == second { second = first }
        first = field
    }
    public mutating func setSecond(_ field: Field?, for id: PluginID) {
        if first == field, let swap = second ?? id.manifest.fields.first(where: { $0 != field }) { first = swap }
        second = field
    }
    public mutating func flip() {
        if let second { setFirst(second) }
    }
    public mutating func normalize(_ id: PluginID) {
        let fields = id.manifest.fields
        let defaults = SingleStyle(id: id)
        if !Self.marks(id).contains(mark) { mark = defaults.mark }
        if !fields.contains(first) { first = defaults.first }
        if let candidate = second, !fields.contains(candidate) || candidate == first { second = nil }
        if mark == .hidden || id == .network || id == .battery { hideText = false }
        if id != .network { dial.normalize(for: id) }
    }
}

public struct LineStyle: Equatable, Codable, Sendable {
    public var mark: Mark
    public var field: Field
    public var unit = UnitStyle.compact

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mark = try container.decode(Mark.self, forKey: .mark)
        field = try container.decode(Field.self, forKey: .field)
        // Earlier profiles only persisted the field and mark on each line.
        if container.contains(.unit) { unit = try container.decode(UnitStyle.self, forKey: .unit) }
    }

    public init(id: PluginID) {
        mark = switch id {
        case .network: .arrows
        case .battery: .power
        default: .icon
        }
        field = id == .network ? .download : id.manifest.fields.first ?? .level
    }
    public static func marks(_ id: PluginID) -> [Mark] {
        switch id {
        case .network: [.arrows, .words, .hidden]
        case .battery: [.power, .battery, .label, .hidden]
        default: [.icon, .label, .sparkline, .hidden]
        }
    }
    public mutating func normalize(_ id: PluginID) {
        let defaults = LineStyle(id: id)
        if !Self.marks(id).contains(mark) { mark = defaults.mark }
        if !id.manifest.fields.contains(field) { field = defaults.field }
    }
}

public struct Pair: Equatable, Hashable, Codable, Sendable, Identifiable {
    public var top: PluginID
    public var bottom: PluginID
    public var id: String { [top.rawValue, bottom.rawValue].sorted().joined(separator: ".") }
    public var members: [PluginID] { [top, bottom] }
    public init(_ top: PluginID, _ bottom: PluginID) {
        self.top = top
        self.bottom = bottom
    }
    public mutating func flip() { (top, bottom) = (bottom, top) }
    public func contains(_ id: PluginID) -> Bool { top == id || bottom == id }
    public mutating func replace(_ id: PluginID, with new: PluginID) {
        if top == id { top = new } else if bottom == id { bottom = new }
    }
}

public enum MenuColumn: Hashable, Identifiable, Sendable {
    case single(PluginID)
    case pair(Pair)
    case fallback
    case community(String)

    public var id: String {
        switch self {
        case .single(let plugin): plugin.rawValue
        case .pair(let pair): pair.id
        case .fallback: "overview"
        case .community(let id): "community." + id
        }
    }
    public var members: [PluginID] {
        switch self {
        case .single(let plugin): [plugin]
        case .pair(let pair): pair.members
        case .fallback, .community: []
        }
    }
}

public struct IslandContent: Equatable, Codable, Sendable {
    public var plugin: PluginID
    public var field: Field
    public init(_ plugin: PluginID, field: Field? = nil) {
        self.plugin = plugin
        self.field = field ?? plugin.manifest.fields.first ?? .level
    }
}

public struct IslandPreferences: Codable, Equatable, Sendable {
    public var enabled = true
    public var hover = true
    public var feedback = false
    public var allowWithoutNotch = false
    public var left: IslandContent?
    public var right: IslandContent?
    public static let wingLimit = 2
    public var onPowerChange = true
    public var onChargeLimit = true
    public var onCopySuccess = false
    public var onCopyFailure = true
    public var order = PluginID.metrics
    public init() {}

    public mutating func normalize() {
        var seen = Set<PluginID>()
        order = (order + PluginID.metrics).filter { $0.isMetric && seen.insert($0).inserted }
        left = left.flatMap(Self.valid)
        right = right.flatMap(Self.valid)
    }

    static func valid(_ value: IslandContent) -> IslandContent? {
        guard value.plugin.isMetric else { return nil }
        return value.plugin.manifest.fields.contains(value.field) ? value : IslandContent(value.plugin)
    }
}
