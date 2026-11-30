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
    case extraLarge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small:
            return "小"
        case .medium:
            return "中"
        case .large:
            return "大"
        case .extraLarge:
            return "特大"
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .small:
            return 24
        case .medium:
            return 34
        case .large:
            return 48
        case .extraLarge:
            return 64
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

enum DesktopMottoPositionPreset: String, Codable, CaseIterable, Identifiable {
    case topLeft
    case topCenter
    case topRight
    case middleLeft
    case center
    case middleRight
    case bottomLeft
    case bottomCenter
    case bottomRight

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .topLeft: return "左上"
        case .topCenter: return "上部居中"
        case .topRight: return "右上"
        case .middleLeft: return "左侧"
        case .center: return "桌面居中"
        case .middleRight: return "右侧"
        case .bottomLeft: return "左下"
        case .bottomCenter: return "下部居中"
        case .bottomRight: return "右下"
        }
    }

    func frame(
        width: Double,
        height: Double,
        in visibleBounds: CGRect,
        horizontalMargin: Double = 44,
        verticalMargin: Double = 44
    ) -> DesktopMottoFrame {
        let bounds = visibleBounds.width > 0 && visibleBounds.height > 0
            ? visibleBounds
            : CGRect(x: 0, y: 0, width: 1440, height: 900)

        let x: Double
        switch self {
        case .topLeft, .middleLeft, .bottomLeft:
            x = Double(bounds.minX) + horizontalMargin
        case .topCenter, .center, .bottomCenter:
            x = Double(bounds.midX) - width / 2
        case .topRight, .middleRight, .bottomRight:
            x = Double(bounds.maxX) - horizontalMargin - width
        }

        let y: Double
        switch self {
        case .topLeft, .topCenter, .topRight:
            y = Double(bounds.maxY) - verticalMargin - height
        case .middleLeft, .center, .middleRight:
            y = Double(bounds.midY) - height / 2
        case .bottomLeft, .bottomCenter, .bottomRight:
            y = Double(bounds.minY) + verticalMargin
        }

        return DesktopMottoFrame(x: x, y: y, width: width, height: height).clamped(to: bounds)
    }
}

struct DesktopMottoFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let minWidth: Double = 160
    static let minHeight: Double = 72
    static let maxWidth: Double = 1280
    static let maxHeight: Double = 640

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
    var text: String
    var isVisible: Bool
    var style: DesktopMottoStyle
    var textSize: DesktopMottoTextSize
    var alignment: DesktopMottoAlignment
    var frame: DesktopMottoFrame

    var displayText: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "双击输入提醒词" : trimmed
    }

    var summaryText: String {
        let firstLine = displayText.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? displayText
        if firstLine.count > 18 {
            return String(firstLine.prefix(18)) + "…"
        }
        return firstLine
    }

    init(
        id: UUID = UUID(),
        text: String,
        isVisible: Bool = true,
        style: DesktopMottoStyle,
        textSize: DesktopMottoTextSize = .medium,
        alignment: DesktopMottoAlignment = .center,
        frame: DesktopMottoFrame
    ) {
        self.id = id
        self.text = text
        self.isVisible = isVisible
        self.style = style
        self.textSize = textSize
        self.alignment = alignment
        self.frame = frame
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case phrases
        case isVisible
        case style
        case textSize
        case alignment
        case frame
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let singleText = try container.decodeIfPresent(String.self, forKey: .text) {
            text = singleText
        } else if let legacyPhrases = try container.decodeIfPresent([String].self, forKey: .phrases) {
            text = legacyPhrases
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? ""
        } else {
            text = ""
        }
        isVisible = try container.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        style = try container.decodeIfPresent(DesktopMottoStyle.self, forKey: .style) ?? .card
        textSize = try container.decodeIfPresent(DesktopMottoTextSize.self, forKey: .textSize) ?? .medium
        alignment = try container.decodeIfPresent(DesktopMottoAlignment.self, forKey: .alignment) ?? .center
        frame = try container.decodeIfPresent(DesktopMottoFrame.self, forKey: .frame)
            ?? DesktopMottoPositionPreset.center.frame(
                width: 460,
                height: 128,
                in: CGRect(x: 0, y: 0, width: 1440, height: 900)
            )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(text, forKey: .text)
        try container.encode(isVisible, forKey: .isVisible)
        try container.encode(style, forKey: .style)
        try container.encode(textSize, forKey: .textSize)
        try container.encode(alignment, forKey: .alignment)
        try container.encode(frame, forKey: .frame)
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
