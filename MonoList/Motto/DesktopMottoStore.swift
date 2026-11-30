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
        initialText: String = "专注当下"
    ) -> DesktopMottoItem {
        let width: Double = style == .plainText ? 520 : 420
        let height: Double = style == .plainText ? 136 : 124
        let frame = DesktopMottoPositionPreset.center.frame(
            width: width,
            height: height,
            in: visibleBounds
        )

        let item = DesktopMottoItem(
            id: UUID(),
            text: initialText,
            isVisible: true,
            style: style,
            textSize: .medium,
            alignment: .center,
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
        guard database.items[idx] != item else { return }
        var next = database
        next.items[idx] = item
        commit(next)
    }

    func mutateItem(id: UUID, _ transform: (inout DesktopMottoItem) -> Void) {
        guard let idx = database.items.firstIndex(where: { $0.id == id }) else { return }
        var copy = database.items[idx]
        transform(&copy)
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

    func moveItem(id: UUID, to preset: DesktopMottoPositionPreset, in visibleBounds: CGRect) {
        mutateItem(id: id) { item in
            item.frame = preset.frame(
                width: item.frame.width,
                height: item.frame.height,
                in: visibleBounds
            )
        }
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
        return try? decoder.decode(DesktopMottoDatabase.self, from: data)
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
