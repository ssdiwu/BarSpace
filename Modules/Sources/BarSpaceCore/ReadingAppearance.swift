import Foundation

public enum ReadingFace: String, Codable, CaseIterable, Sendable { case system, rounded, monospaced }
public enum ReadingWeight: String, Codable, CaseIterable, Sendable { case regular, medium, semibold, bold }
public enum ReadingAlignment: String, Codable, CaseIterable, Sendable { case leading, center, trailing }

public struct ReadingAppearance: Codable, Equatable, Sendable {
    public var face: ReadingFace
    public var weight: ReadingWeight
    public var pointSize: Double?
    public var monospacedDigits = true
    public var iconSize: Int?
    public var lineGap: Int
    public var alignment: ReadingAlignment = .center

    public static let menu = ReadingAppearance(face: .system, weight: .medium, lineGap: 0)
    public static let island = ReadingAppearance(face: .rounded, weight: .semibold, lineGap: 2)

    mutating func normalize() {
        pointSize = pointSize.flatMap { value in
            guard value.isFinite else { return nil }
            return (min(12, max(8, value)) * 2).rounded() / 2
        }
        iconSize = iconSize.map { min(20, max(8, $0)) }
        lineGap = min(4, max(0, lineGap))
    }
}

public struct IslandSizing: Codable, Equatable, Sendable {
    public var equalWidth = true
    public var leftWidth: Int?
    public var rightWidth: Int?
    public var padding = 4
    public var markGap = 3
    public var networkWidth: NetworkWidth = .reserved

    public init() {}

    mutating func normalize() {
        leftWidth = leftWidth.map { min(128, max(24, $0)) }
        rightWidth = rightWidth.map { min(128, max(24, $0)) }
        padding = min(12, max(0, padding))
        markGap = min(8, max(0, markGap))
    }
}
