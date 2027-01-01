import Foundation

public enum PluginID: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu, memory, disk, network, battery, wechat, wipe, shelf, awake, screenshot, cables

    public var id: Self { self }
    public var manifest: PluginManifest { PluginCatalog.manifest(self) }
    public var title: String { manifest.title }
    public var symbol: String { manifest.symbol }
    public var isMetric: Bool { manifest.kind == .metric }
    public var origin: PluginOrigin {
        switch self {
        case .cpu, .memory, .disk, .network, .battery: .system
        case .wechat, .wipe, .shelf, .awake, .cables: .official
        case .screenshot: .contributed
        }
    }
    public static let metrics: [PluginID] = allCases.filter(\.isMetric)
}

/// Product origin is independent of a plugin's function or runtime entry point.
public enum PluginOrigin: String, CaseIterable, Identifiable, Sendable {
    case system, official, contributed
    public var id: Self { self }
    public var title: String {
        switch self {
        case .system: L10n.text("Core.origin.system")
        case .contributed: L10n.text("Core.origin.contributed")
        case .official: L10n.text("Core.origin.official")
        }
    }
}

public enum Location: String, CaseIterable, Identifiable, Codable, Sendable {
    case menu, overview, island, shortcuts, sharing
    public var id: Self { self }
    public var title: String {
        switch self {
        case .menu: L10n.text("Core.location.menu")
        case .overview: L10n.text("Core.location.overview")
        case .island: L10n.text("Core.location.island")
        case .shortcuts: L10n.text("Core.location.shortcuts")
        case .sharing: L10n.text("Core.location.sharing")
        }
    }
}

public enum PluginKind: String, CaseIterable, Identifiable, Sendable {
    case metric = "系统状态", action = "快捷工具", share = "系统扩展"
    public var id: Self { self }
    public var title: String {
        switch self {
        case .metric: L10n.text("Core.pluginKind.metric")
        case .action: L10n.text("Core.pluginKind.action")
        case .share: L10n.text("Core.pluginKind.share")
        }
    }
}

/// Stable command identities. A destination is never a script or a method name.
public enum PluginAction: Equatable, Sendable {
    case details, settings, chooseDuration, shelf, acceptFiles, receiveShare, notify, keepAwake, capture
}

public enum PluginRequirement: Hashable, Sendable {
    case accessibility, inputMonitoring, shareExtension, appGroup, clipboardAccess, powerAssertion, screenCapture
}

/// A surface can share an existing visibility preference without adding another
/// switch. For example, file drops and the shelf button both follow .island.
public enum PluginSurface: Hashable, CaseIterable, Sendable {
    case menu, overview, island, shortcuts, contextMenu, sharing, generalSettings, islandDrop, hotKey
}

public struct PluginEntry: Equatable, Sendable {
    public let surface: PluginSurface
    public let action: PluginAction
    public let visibility: Location?
    public init(_ surface: PluginSurface, _ action: PluginAction, visibility: Location? = nil) {
        self.surface = surface
        self.action = action
        self.visibility = visibility
    }
}

public struct PluginManifest: Identifiable, Sendable {
    public let id: PluginID
    public let title: String
    public let subtitle: String
    public let symbol: String
    public let kind: PluginKind
    public var origin: PluginOrigin { id.origin }
    public let enabledByDefault: Bool
    public let entries: [PluginEntry]
    public let requirements: Set<PluginRequirement>
    public let defaultLocations: Set<Location>
    public let locations: [Location]
    public let fields: [Field]
    public func entry(at surface: PluginSurface) -> PluginEntry? {
        entries.first { $0.surface == surface }
    }
    public let searchText: String

    init(_ id: PluginID, _ title: String, _ subtitle: String, _ symbol: String,
         _ fields: [Field] = [], kind: PluginKind = .metric,
         entries: [PluginEntry] = [
            .init(.menu, .details, visibility: .menu),
            .init(.overview, .details, visibility: .overview),
            .init(.island, .details, visibility: .island),
            .init(.contextMenu, .details)
         ], requirements: Set<PluginRequirement> = [], hidden: Set<Location> = [], enabledByDefault: Bool = true) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.kind = kind
        self.enabledByDefault = enabledByDefault
        self.entries = entries
        self.requirements = requirements
        var seen = Set<Location>()
        self.locations = entries.compactMap(\.visibility).filter { seen.insert($0).inserted }
        self.defaultLocations = seen.subtracting(hidden)
        self.fields = fields
        let aliases = L10n.text("Core.search.\(id.rawValue)")
        self.searchText = ([id.rawValue, title, subtitle, kind.title, id.origin.title, aliases] +
                           fields.map(\.title)).joined(separator: " ")
    }
}

public enum PluginCatalog {
    public static let all = PluginID.allCases.map(Self.definition)
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func manifest(_ id: PluginID) -> PluginManifest {
        // The exhaustive switch is also the only constructor of this registry.
        guard let value = byID[id] else { preconditionFailure("Missing plugin: \(id.rawValue)") }
        return value
    }

    private static func definition(_ id: PluginID) -> PluginManifest {
        switch id {
        case .cpu:
            PluginManifest(id, L10n.text("Core.plugin.cpu.title"),
                           L10n.text("Core.plugin.cpu.subtitle"), "cpu",
                           [.cpuLoad, .cpuTemperature, .cpuUser, .cpuSystem, .cpuIdle])
        case .memory:
            PluginManifest(id, L10n.text("Core.plugin.memory.title"),
                           L10n.text("Core.plugin.memory.subtitle"), "memorychip",
                           [.memoryLoad, .memoryUsed, .memoryFree, .memoryPressure, .swap, .memoryRemaining])
        case .disk:
            PluginManifest(id, L10n.text("Core.plugin.disk.title"),
                           L10n.text("Core.plugin.disk.subtitle"), "internaldrive",
                           [.diskFree, .diskUsed, .diskLoad, .diskRemaining, .diskRead, .diskWrite], hidden: [.menu])
        case .network:
            PluginManifest(id, L10n.text("Core.plugin.network.title"),
                           L10n.text("Core.plugin.network.subtitle"), "arrow.up.arrow.down",
                           [.upload, .download, .uploaded, .downloaded])
        case .battery:
            PluginManifest(id, L10n.text("Core.plugin.battery.title"),
                           L10n.text("Core.plugin.battery.subtitle"), "battery.75percent",
                           [.level, .runtime, .hours, .minutes, .duration, .batteryTemperature,
                            .watts, .health, .supply, .limit, .progress, .cycles])
        case .wechat:
            PluginManifest(id, L10n.text("Core.plugin.wechat.title"),
                           L10n.text("Core.plugin.wechat.subtitle"), "doc.on.clipboard",
                           kind: .share, entries: [
                            .init(.sharing, .receiveShare, visibility: .sharing),
                            .init(.island, .notify, visibility: .island),
                            .init(.generalSettings, .settings)
                           ], requirements: [.shareExtension, .appGroup])
        case .wipe:
            PluginManifest(id, L10n.text("Core.plugin.wipe.title"),
                           L10n.text("Core.plugin.wipe.subtitle"), "sparkles",
                           kind: .action, entries: [
                            .init(.shortcuts, .chooseDuration, visibility: .shortcuts),
                            .init(.island, .chooseDuration, visibility: .island),
                            .init(.menu, .chooseDuration, visibility: .menu),
                            .init(.contextMenu, .chooseDuration, visibility: .shortcuts),
                            .init(.generalSettings, .settings)
                           ], requirements: [.accessibility, .inputMonitoring], hidden: [.menu])
        case .shelf:
            PluginManifest(id, L10n.text("Shelf.title"), L10n.text("Shelf.subtitle"), "tray.full",
                           kind: .action, entries: [
                            .init(.island, .shelf, visibility: .island),
                            .init(.islandDrop, .acceptFiles, visibility: .island),
                            .init(.shortcuts, .shelf, visibility: .shortcuts),
                            .init(.contextMenu, .shelf, visibility: .shortcuts),
                            .init(.generalSettings, .settings)
                           ], requirements: [.clipboardAccess])
        case .cables:
            PluginManifest(id, L10n.text("Cable.title"), L10n.text("Cable.subtitle"), "cable.connector",
                           kind: .action, entries: [
                            .init(.shortcuts, .details, visibility: .shortcuts),
                            .init(.contextMenu, .details, visibility: .shortcuts),
                            .init(.menu, .details, visibility: .menu),
                            .init(.island, .details, visibility: .island),
                            .init(.generalSettings, .settings)
                           ], hidden: [.menu], enabledByDefault: false)
        case .screenshot:
            PluginManifest(id, L10n.text("Capture.title"), L10n.text("Capture.subtitle"), "camera.viewfinder",
                           kind: .action, entries: [
                            .init(.hotKey, .capture),
                            .init(.generalSettings, .settings)
                           ], requirements: [.screenCapture], enabledByDefault: false)
        case .awake:
            PluginManifest(id, L10n.text("Awake.title"), L10n.text("Awake.subtitle"), "cup.and.saucer",
                           kind: .action, entries: [
                            .init(.menu, .details, visibility: .menu),
                            .init(.island, .keepAwake, visibility: .island),
                            .init(.shortcuts, .details, visibility: .shortcuts),
                            .init(.contextMenu, .details, visibility: .shortcuts),
                            .init(.generalSettings, .settings)
                           ], requirements: [.powerAssertion], hidden: [.menu], enabledByDefault: false)
        }
    }
}

/// Places are offers from plugins. Selecting one should never restart the others.
public struct PluginPreferences: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var locations: Set<Location>

    public init(_ id: PluginID) {
        enabled = id.manifest.enabledByDefault
        locations = id.manifest.defaultLocations
    }
}

public enum PluginStatus: Equatable, Sendable {
    case off, ready, awaiting(String), limited(String), failed(String)
    public var label: String {
        switch self {
        case .off: L10n.text("Core.pluginStatus.off")
        case .ready: L10n.text("Core.pluginStatus.ready")
        case .awaiting: L10n.text("Core.pluginStatus.awaiting")
        case .limited: L10n.text("Core.pluginStatus.limited")
        case .failed: L10n.text("Core.pluginStatus.failed")
        }
    }
    public var explanation: String? {
        switch self {
        case .off, .ready: nil
        case .awaiting(let text), .limited(let text), .failed(let text): text
        }
    }
}

public enum Appearance: String, Codable, Identifiable, CaseIterable, Sendable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    public var id: Self { self }
    public var title: String {
        switch self {
        case .system: L10n.text("Core.appearance.system")
        case .light: L10n.text("Core.appearance.light")
        case .dark: L10n.text("Core.appearance.dark")
        }
    }
}

public enum WipeDuration: Int, Codable, Sendable, Identifiable, CaseIterable {
    case minute = 60, minuteAndHalf = 90, twoMinutes = 120
    public var id: Self { self }
    public var title: String { L10n.format("Core.wipe.seconds", rawValue) }
}

public enum Retention: Int, Codable, Sendable, Identifiable, CaseIterable {
    case hour = 1, day = 24, threeDays = 72, week = 168
    public var id: Self { self }
    public var title: String {
        switch self {
        case .hour: L10n.format("Core.retention.hour", rawValue)
        case .day: L10n.format("Core.retention.hours", rawValue)
        case .threeDays, .week: L10n.format("Core.retention.days", rawValue / 24)
        }
    }
}

public enum Field: String, Codable, Identifiable, CaseIterable, Sendable {
    case cpuLoad, cpuTemperature, cpuUser, cpuSystem, cpuIdle
    case memoryLoad, memoryUsed, memoryFree, memoryPressure, swap, memoryRemaining
    case diskFree, diskUsed, diskLoad, diskRemaining, diskRead, diskWrite
    case upload, download, uploaded, downloaded
    case level, hours, minutes, runtime, duration, batteryTemperature, watts, health, supply, limit, progress, cycles

    public var id: Self { self }
    public var title: String {
        switch self {
        case .cpuLoad, .memoryLoad, .diskLoad: L10n.text("Core.field.usage")
        case .cpuTemperature: L10n.text("Core.field.cpuTemperature")
        case .cpuUser: L10n.text("Core.field.cpuUser")
        case .cpuSystem: L10n.text("Core.field.cpuSystem")
        case .cpuIdle: L10n.text("Core.field.cpuIdle")
        case .memoryUsed: L10n.text("Core.field.memoryUsed")
        case .memoryFree: L10n.text("Core.field.memoryFree")
        case .memoryPressure: L10n.text("Core.field.memoryPressure")
        case .swap: L10n.text("Core.field.swap")
        case .memoryRemaining, .diskRemaining: L10n.text("Core.field.remaining")
        case .diskFree: L10n.text("Core.field.diskFree")
        case .diskUsed: L10n.text("Core.field.diskUsed")
        case .diskRead: L10n.text("Core.field.diskRead")
        case .diskWrite: L10n.text("Core.field.diskWrite")
        case .upload: L10n.text("Core.field.upload")
        case .download: L10n.text("Core.field.download")
        case .uploaded: L10n.text("Core.field.uploaded")
        case .downloaded: L10n.text("Core.field.downloaded")
        case .level: L10n.text("Core.field.level")
        case .hours: L10n.text("Core.field.hours")
        case .minutes: L10n.text("Core.field.minutes")
        case .runtime: L10n.text("Core.field.runtime")
        case .duration: L10n.text("Core.field.duration")
        case .batteryTemperature: L10n.text("Core.field.batteryTemperature")
        case .watts: L10n.text("Core.field.watts")
        case .health: L10n.text("Core.field.health")
        case .supply: L10n.text("Core.field.supply")
        case .limit: L10n.text("Core.field.limit")
        case .progress: L10n.text("Core.field.progress")
        case .cycles: L10n.text("Core.field.cycles")
        }
    }
    public var isPercentage: Bool {
        switch self {
        case .cpuLoad, .cpuUser, .cpuSystem, .cpuIdle, .memoryLoad, .memoryRemaining,
             .diskLoad, .diskRemaining, .level, .health, .limit, .progress: true
        default: false
        }
    }
    public var direction: String? {
        switch self {
        case .upload, .uploaded: "↑"
        case .download, .downloaded: "↓"
        default: nil
        }
    }
    public var usesByteUnits: Bool {
        switch self {
        case .memoryFree, .memoryUsed, .swap, .diskUsed, .diskFree, .uploaded, .downloaded: true
        default: isSpeed
        }
    }
    public var isSpeed: Bool {
        switch self {
        case .diskRead, .diskWrite, .upload, .download: true
        default: false
        }
    }
}
