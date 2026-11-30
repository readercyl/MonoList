import Combine
import CoreGraphics
import Foundation

enum DesktopMottoLoadOutcome: Equatable {
    case loadedPrimary
    case recoveredFromBackup
    case initializedEmpty
    case unsupportedFutureSchema
}

@MainActor
final class DesktopMottoStore: ObservableObject {
    @Published private(set) var database: DesktopMottoDatabase
    @Published var selectedItemID: UUID?
    @Published var isEditingLayout: Bool = false
    @Published private(set) var loadOutcome: DesktopMottoLoadOutcome
    @Published private(set) var lastSaveError: String?

    var isWritePaused: Bool {
        loadOutcome == .unsupportedFutureSchema
    }

    let fileURL: URL
    let backupFileURL: URL
    private let writer: any AtomicWriting
    private let fileManager: FileManager
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var hasPendingSave = false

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
        switch Self.readDatabase(from: fileURL, decoder: decoder) {
        case let .loaded(loaded):
            self.database = loaded
            self.loadOutcome = .loadedPrimary
        case .unsupportedFutureSchema:
            self.database = DesktopMottoDatabase()
            self.loadOutcome = .unsupportedFutureSchema
            self.lastSaveError = "检测到更高版本的桌面短句数据文件，已暂停写入以避免覆盖。"
        case .missingOrCorrupt:
            switch Self.readDatabase(from: self.backupFileURL, decoder: decoder) {
            case let .loaded(recovered):
                self.database = recovered
                self.loadOutcome = .recoveredFromBackup
                self.persist(recovered)
            case .unsupportedFutureSchema:
                self.database = DesktopMottoDatabase()
                self.loadOutcome = .unsupportedFutureSchema
                self.lastSaveError = "检测到更高版本的桌面短句备份文件，已暂停写入以避免覆盖。"
            case .missingOrCorrupt:
                self.database = DesktopMottoDatabase()
                self.loadOutcome = .initializedEmpty
            }
        }

        self.selectedItemID = self.database.items.first?.id
    }

    var items: [DesktopMottoItem] {
        database.items
    }

    var preferences: DesktopMottoPreferences {
        database.preferences
    }

    var hasVisibleItems: Bool {
        preferences.isEnabled && items.contains(where: \.isVisible)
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
        commit(next, debounced: false)
        selectedItemID = item.id
        return item
    }

    func mutateItem(
        id: UUID,
        debounced: Bool = false,
        _ transform: (inout DesktopMottoItem) -> Void
    ) {
        guard let idx = database.items.firstIndex(where: { $0.id == id }) else { return }
        var copy = database.items[idx]
        transform(&copy)
        guard database.items[idx] != copy else { return }
        var next = database
        next.items[idx] = copy
        commit(next, debounced: debounced)
        exitLayoutEditingIfNoVisibleItems()
    }

    func deleteItem(id: UUID) {
        guard let idx = database.items.firstIndex(where: { $0.id == id }) else { return }
        var next = database
        next.items.remove(at: idx)
        commit(next, debounced: false)
        if selectedItemID == id {
            selectedItemID = next.items.first?.id
        }
        exitLayoutEditingIfNoVisibleItems()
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
        commit(next, debounced: false)
        exitLayoutEditingIfNoVisibleItems()
    }

    func flushPendingSave() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        guard hasPendingSave else { return }
        hasPendingSave = false
        persist(database)
    }

    func retrySave() {
        guard !isWritePaused else { return }
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        hasPendingSave = false
        persist(database)
    }

    private func exitLayoutEditingIfNoVisibleItems() {
        if isEditingLayout && !hasVisibleItems {
            isEditingLayout = false
        }
    }

    private func commit(_ next: DesktopMottoDatabase, debounced: Bool) {
        database = next
        guard !isWritePaused else { return }

        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil

        if debounced {
            hasPendingSave = true
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingSaveWorkItem = nil
                self.hasPendingSave = false
                self.persist(self.database)
            }
            pendingSaveWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        } else {
            hasPendingSave = false
            persist(next)
        }
    }

    private func persist(_ next: DesktopMottoDatabase) {
        guard !isWritePaused else { return }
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

    private enum ReadResult {
        case loaded(DesktopMottoDatabase)
        case unsupportedFutureSchema
        case missingOrCorrupt
    }

    private static func readDatabase(from url: URL, decoder: JSONDecoder) -> ReadResult {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return .missingOrCorrupt
        }
        guard let decoded = try? decoder.decode(DesktopMottoDatabase.self, from: data) else {
            return .missingOrCorrupt
        }
        if decoded.schemaVersion > DesktopMottoDatabase.currentSchemaVersion {
            return .unsupportedFutureSchema
        }
        return .loaded(decoded)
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
