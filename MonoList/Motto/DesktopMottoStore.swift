import Combine
import CoreGraphics
import Foundation

enum DesktopMottoLoadOutcome: Equatable {
    case loadedPrimary
    case recoveredFromBackup
    case initializedEmpty
}

@MainActor
final class DesktopMottoStore: ObservableObject {
    @Published private(set) var database: DesktopMottoDatabase
    @Published var selectedItemID: UUID?
    @Published var isEditingLayout: Bool = false
    @Published private(set) var loadOutcome: DesktopMottoLoadOutcome
    @Published private(set) var lastSaveError: String?

    let fileURL: URL
    let backupFileURL: URL
    private let writer: any AtomicWriting
    private let fileManager: FileManager

    init(
        fileURL: URL,
        backupFileURL: URL? = nil,
        writer: any AtomicWriting = AtomicFileWriter(),
        fileManager: FileManager = .default
    ) {
        self.fileURL = fileURL
        self.backupFileURL = backupFileURL ?? fileURL
            .deletingPathExtension()
            .appendingPathExtension("backup.json")
        self.writer = writer
        self.fileManager = fileManager

        let decoder = Self.makeDecoder()
        if let loaded = Self.readDatabase(from: fileURL, decoder: decoder) {
            self.database = loaded
            self.loadOutcome = .loadedPrimary
        } else if let recovered = Self.readDatabase(from: self.backupFileURL, decoder: decoder) {
            self.database = recovered
            self.loadOutcome = .recoveredFromBackup
            self.persist(recovered)
        } else {
            self.database = DesktopMottoDatabase()
            self.loadOutcome = .initializedEmpty
        }

        self.selectedItemID = self.database.items.first?.id
    }

    var items: [DesktopMottoItem] {
        database.items
    }

    var preferences: DesktopMottoPreferences {
        database.preferences
    }

    @discardableResult
    func addItem(
        style: DesktopMottoStyle,
        in visibleBounds: CGRect,
        initialPhrase: String = "专注当下"
    ) -> DesktopMottoItem {
        let bounds = visibleBounds.width > 0 && visibleBounds.height > 0
            ? visibleBounds
            : CGRect(x: 0, y: 0, width: 1440, height: 900)
        let index = database.items.count
        let offset = Double((index % 5) * 28)
        let width: Double = style == .plainText ? 360 : 280
        let height: Double = style == .plainText ? 104 : 96
        let originX = Double(bounds.maxX) - width - 56 - offset
        let originY = Double(bounds.maxY) - height - 68 - offset
        let frame = DesktopMottoFrame(x: originX, y: originY, width: width, height: height).clamped(to: bounds)

        let item = DesktopMottoItem(
            id: UUID(),
            phrases: [initialPhrase],
            currentIndex: 0,
            isVisible: true,
            style: style,
            textSize: style == .plainText ? .large : .medium,
            alignment: .center,
            rotationMode: .off,
            rotationInterval: .thirtyMinutes,
            lastRotatedAt: Date(),
            frame: frame
        )

        var next = database
        next.preferences.isEnabled = true
        next.items.append(item)
        commit(next)
        selectedItemID = item.id
        return item
    }

    func updateItem(_ item: DesktopMottoItem) {
        guard let idx = database.items.firstIndex(where: { $0.id == item.id }) else { return }
        var normalized = item
        normalized.normalizeIndex()
        guard database.items[idx] != normalized else { return }
        var next = database
        next.items[idx] = normalized
        commit(next)
    }

    func mutateItem(id: UUID, _ transform: (inout DesktopMottoItem) -> Void) {
        guard let idx = database.items.firstIndex(where: { $0.id == id }) else { return }
        var copy = database.items[idx]
        transform(&copy)
        copy.normalizeIndex()
        guard database.items[idx] != copy else { return }
        var next = database
        next.items[idx] = copy
        commit(next)
    }

    func deleteItem(id: UUID) {
        guard let idx = database.items.firstIndex(where: { $0.id == id }) else { return }
        var next = database
        next.items.remove(at: idx)
        commit(next)
        if selectedItemID == id {
            selectedItemID = next.items.first?.id
        }
        if next.items.isEmpty {
            isEditingLayout = false
        }
    }

    func updateFrame(id: UUID, rect: CGRect, visibleBounds: CGRect) {
        mutateItem(id: id) { item in
            item.frame = DesktopMottoFrame(rect: rect).clamped(to: visibleBounds)
        }
    }

    func advancePhrase(id: UUID, now: Date = Date(), randomIndexProvider: ((Int) -> Int)? = nil) {
        mutateItem(id: id) { item in
            item.advancePhrase(now: now, randomIndexProvider: randomIndexProvider)
        }
    }

    @discardableResult
    func tickRotations(now: Date = Date(), randomIndexProvider: ((Int) -> Int)? = nil) -> Bool {
        var next = database
        var changed = false
        for idx in next.items.indices {
            if next.items[idx].isRotationDue(at: now) {
                next.items[idx].advancePhrase(now: now, randomIndexProvider: randomIndexProvider)
                changed = true
            }
        }
        if changed {
            commit(next)
        }
        return changed
    }

    func updatePreferences(_ transform: (inout DesktopMottoPreferences) -> Void) {
        var prefs = database.preferences
        transform(&prefs)
        guard prefs != database.preferences else { return }
        var next = database
        next.preferences = prefs
        commit(next)
    }

    private func commit(_ next: DesktopMottoDatabase) {
        database = next
        persist(next)
    }

    private func persist(_ next: DesktopMottoDatabase) {
        do {
            if fileManager.fileExists(atPath: fileURL.path),
               let existing = try? Data(contentsOf: fileURL),
               !existing.isEmpty {
                try writer.write(existing, to: backupFileURL)
            }
            let data = try Self.makeEncoder().encode(next)
            try writer.write(data, to: fileURL)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
    }

    private static func readDatabase(from url: URL, decoder: JSONDecoder) -> DesktopMottoDatabase? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return nil
        }
        guard var decoded = try? decoder.decode(DesktopMottoDatabase.self, from: data) else {
            return nil
        }
        for idx in decoded.items.indices {
            decoded.items[idx].normalizeIndex()
        }
        return decoded
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
