import CoreGraphics
import Foundation

enum DesktopMottoStyle: String, Codable, CaseIterable, Identifiable {
    case card
    case plainText

    var id: String { rawValue }

    var title: String {
        switch self {
        case .card:
            return "卡片"
        case .plainText:
            return "纯文字"
        }
    }
}

enum DesktopMottoTextSize: String, Codable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small:
            return "小"
        case .medium:
            return "中"
        case .large:
            return "大"
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .small:
            return 18
        case .medium:
            return 24
        case .large:
            return 34
        }
    }
}

enum DesktopMottoAlignment: String, Codable, CaseIterable, Identifiable {
    case leading
    case center
    case trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading:
            return "左对齐"
        case .center:
            return "居中"
        case .trailing:
            return "右对齐"
        }
    }
}

enum DesktopMottoRotationMode: String, Codable, CaseIterable, Identifiable {
    case off
    case sequential
    case random

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off:
            return "固定"
        case .sequential:
            return "顺序"
        case .random:
            return "随机"
        }
    }
}

enum DesktopMottoRotationInterval: Int, Codable, CaseIterable, Identifiable {
    case fifteenMinutes = 900
    case thirtyMinutes = 1800
    case oneHour = 3600
    case oneDay = 86400

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fifteenMinutes:
            return "15 分钟"
        case .thirtyMinutes:
            return "30 分钟"
        case .oneHour:
            return "1 小时"
        case .oneDay:
            return "每天"
        }
    }
}

struct DesktopMottoFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let minWidth: Double = 140
    static let minHeight: Double = 64
    static let maxWidth: Double = 960
    static let maxHeight: Double = 520

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(rect: CGRect) {
        self.x = Double(rect.origin.x)
        self.y = Double(rect.origin.y)
        self.width = Double(rect.size.width)
        self.height = Double(rect.size.height)
    }

    func clamped(to bounds: CGRect, margin: Double = 12) -> DesktopMottoFrame {
        guard bounds.width > 0, bounds.height > 0 else { return self }
        let maxW = min(Self.maxWidth, max(Self.minWidth, Double(bounds.width) - margin * 2))
        let maxH = min(Self.maxHeight, max(Self.minHeight, Double(bounds.height) - margin * 2))
        let clampedW = min(max(width, Self.minWidth), maxW)
        let clampedH = min(max(height, Self.minHeight), maxH)

        let minX = Double(bounds.minX) + margin
        let maxX = max(minX, Double(bounds.maxX) - margin - clampedW)
        let minY = Double(bounds.minY) + margin
        let maxY = max(minY, Double(bounds.maxY) - margin - clampedH)

        return DesktopMottoFrame(
            x: min(max(x, minX), maxX),
            y: min(max(y, minY), maxY),
            width: clampedW,
            height: clampedH
        )
    }
}

struct DesktopMottoItem: Codable, Equatable, Identifiable {
    var id: UUID
    var phrases: [String]
    var currentIndex: Int
    var isVisible: Bool
    var style: DesktopMottoStyle
    var textSize: DesktopMottoTextSize
    var alignment: DesktopMottoAlignment
    var rotationMode: DesktopMottoRotationMode
    var rotationInterval: DesktopMottoRotationInterval
    var lastRotatedAt: Date
    var frame: DesktopMottoFrame

    var nonEmptyPhrases: [String] {
        phrases
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var activePhrase: String {
        let valid = nonEmptyPhrases
        guard !valid.isEmpty else {
            return "双击输入提醒词"
        }
        let safeIndex = ((currentIndex % valid.count) + valid.count) % valid.count
        return valid[safeIndex]
    }

    var summaryText: String {
        let firstLine = activePhrase.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? activePhrase
        if firstLine.count > 18 {
            return String(firstLine.prefix(18)) + "…"
        }
        return firstLine
    }

    var canRotate: Bool {
        rotationMode != .off && nonEmptyPhrases.count > 1
    }

    mutating func normalizeIndex() {
        let count = nonEmptyPhrases.count
        if count <= 0 {
            currentIndex = 0
        } else {
            currentIndex = ((currentIndex % count) + count) % count
        }
    }

    mutating func advancePhrase(now: Date = Date(), randomIndexProvider: ((Int) -> Int)? = nil) {
        let count = nonEmptyPhrases.count
        guard count > 1 else {
            currentIndex = 0
            lastRotatedAt = now
            return
        }
        let normalized = ((currentIndex % count) + count) % count
        switch rotationMode {
        case .off, .sequential:
            currentIndex = (normalized + 1) % count
        case .random:
            var candidate = randomIndexProvider?(count) ?? Int.random(in: 0..<count)
            candidate = ((candidate % count) + count) % count
            if candidate == normalized {
                candidate = (normalized + 1) % count
            }
            currentIndex = candidate
        }
        lastRotatedAt = now
    }

    func isRotationDue(at now: Date) -> Bool {
        guard canRotate else { return false }
        return now.timeIntervalSince(lastRotatedAt) >= Double(rotationInterval.rawValue)
    }
}

struct DesktopMottoPreferences: Codable, Equatable {
    var isEnabled: Bool
    var lockOverlays: Bool
    var showOnAllSpaces: Bool

    static let `default` = DesktopMottoPreferences(
        isEnabled: true,
        lockOverlays: false,
        showOnAllSpaces: true
    )

    init(
        isEnabled: Bool = true,
        lockOverlays: Bool = false,
        showOnAllSpaces: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.lockOverlays = lockOverlays
        self.showOnAllSpaces = showOnAllSpaces
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case lockOverlays
        case showOnAllSpaces
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        lockOverlays = try container.decodeIfPresent(Bool.self, forKey: .lockOverlays) ?? false
        showOnAllSpaces = try container.decodeIfPresent(Bool.self, forKey: .showOnAllSpaces) ?? true
    }
}

struct DesktopMottoDatabase: Codable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var items: [DesktopMottoItem]
    var preferences: DesktopMottoPreferences

    init(
        schemaVersion: Int = DesktopMottoDatabase.currentSchemaVersion,
        items: [DesktopMottoItem] = [],
        preferences: DesktopMottoPreferences = .default
    ) {
        self.schemaVersion = schemaVersion
        self.items = items
        self.preferences = preferences
    }
}
