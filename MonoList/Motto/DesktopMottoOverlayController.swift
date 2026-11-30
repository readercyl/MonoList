import AppKit
import Combine
import SwiftUI

private struct DesktopMottoEditingBannerView: View {
    let restoreLocked: Bool
    let onFinish: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("拖动移位 · 拖角调大小 · 双击编辑")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)

            Button(restoreLocked ? "完成并锁定" : "完成", action: onFinish)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(DesktopMottoBackdropView(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
    }
}

private final class ContextPositionPayload: NSObject {
    let itemID: UUID
    let preset: DesktopMottoPositionPreset

    init(itemID: UUID, preset: DesktopMottoPositionPreset) {
        self.itemID = itemID
        self.preset = preset
    }
}

private final class ContextStylePayload: NSObject {
    let itemID: UUID
    let style: DesktopMottoStyle

    init(itemID: UUID, style: DesktopMottoStyle) {
        self.itemID = itemID
        self.style = style
    }
}

@MainActor
final class DesktopMottoOverlayController: NSObject {
    private let store: DesktopMottoStore
    private var windows: [UUID: DesktopMottoOverlayWindow] = [:]
    private var editingBannerPanel: NSPanel?
    private var editingBannerHostingView: NSHostingView<DesktopMottoEditingBannerView>?
    private var lastBannerLockedState: Bool?
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?

    var onRequestEditItem: ((UUID) -> Void)?

    init(store: DesktopMottoStore) {
        self.store = store
        super.init()
        bindStore()
        observeScreenChanges()
        syncWindows()
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func activeScreenVisibleBounds(for rect: CGRect? = nil) -> CGRect {
        if let rect {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            if let matched = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                return matched.visibleFrame
            }
        }
        return NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func bindStore() {
        store.$database
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.syncWindows()
                if self.store.isEditingLayout, self.lastBannerLockedState != self.store.preferences.lockOverlays {
                    self.syncEditingBanner(visible: true)
                }
            }
            .store(in: &cancellables)

        store.$isEditingLayout
            .receive(on: RunLoop.main)
            .sink { [weak self] editing in
                self?.syncWindows()
                self?.syncEditingBanner(visible: editing)
            }
            .store(in: &cancellables)
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reclampAllItems()
            }
        }
    }

    private func reclampAllItems() {
        for item in store.items {
            let bounds = activeScreenVisibleBounds(for: item.frame.cgRect)
            let clamped = item.frame.clamped(to: bounds)
            if clamped != item.frame {
                store.updateFrame(id: item.id, rect: clamped.cgRect, visibleBounds: bounds)
            }
        }
        syncEditingBanner(visible: store.isEditingLayout)
    }

    private func syncWindows() {
        let prefs = store.preferences
        let editing = store.isEditingLayout
        let visibleItems = prefs.isEnabled ? store.items.filter(\.isVisible) : []
        let activeIDs = Set(visibleItems.map(\.id))

        for (id, window) in windows where !activeIDs.contains(id) {
            window.orderOut(nil)
            window.close()
            windows.removeValue(forKey: id)
        }

        for item in visibleItems {
            if let existing = windows[item.id] {
                existing.apply(
                    item: item,
                    isEditingLayout: editing,
                    isLocked: prefs.lockOverlays,
                    showOnAllSpaces: prefs.showOnAllSpaces
                )
                if !existing.isVisible {
                    existing.orderFrontRegardless()
                }
            } else {
                let window = DesktopMottoOverlayWindow(
                    item: item,
                    isEditingLayout: editing,
                    isLocked: prefs.lockOverlays,
                    showOnAllSpaces: prefs.showOnAllSpaces
                )
                window.onFrameCommitted = { [weak self] id, rect in
                    guard let self else { return }
                    let bounds = self.activeScreenVisibleBounds(for: rect)
                    self.store.updateFrame(id: id, rect: rect, visibleBounds: bounds)
                }
                window.onDoubleClick = { [weak self] id in
                    self?.onRequestEditItem?(id)
                }
                window.onEscapePressed = { [weak self] in
                    self?.store.isEditingLayout = false
                }
                window.onContextMenuRequested = { [weak self] id in
                    self?.makeContextMenu(for: id)
                }
                windows[item.id] = window
                window.orderFrontRegardless()
            }
        }
    }

    private func makeContextMenu(for itemID: UUID) -> NSMenu? {
        guard let item = store.items.first(where: { $0.id == itemID }) else { return nil }
        let menu = NSMenu()

        let editItem = NSMenuItem(
            title: "编辑…",
            action: #selector(contextEditItem(_:)),
            keyEquivalent: ""
        )
        editItem.target = self
        editItem.representedObject = itemID
        menu.addItem(editItem)

        let styleParent = NSMenuItem(title: "样式", action: nil, keyEquivalent: "")
        let styleMenu = NSMenu()
        for style in DesktopMottoStyle.allCases {
            let styleItem = NSMenuItem(
                title: style.title,
                action: #selector(contextSelectStyle(_:)),
                keyEquivalent: ""
            )
            styleItem.target = self
            styleItem.state = item.style == style ? .on : .off
            styleItem.representedObject = ContextStylePayload(itemID: itemID, style: style)
            styleMenu.addItem(styleItem)
        }
        styleParent.submenu = styleMenu
        menu.addItem(styleParent)

        let positionParent = NSMenuItem(title: "位置", action: nil, keyEquivalent: "")
        let positionMenu = NSMenu()
        for preset in DesktopMottoPositionPreset.allCases {
            let presetItem = NSMenuItem(
                title: preset.shortTitle,
                action: #selector(contextMoveToPreset(_:)),
                keyEquivalent: ""
            )
            presetItem.target = self
            presetItem.representedObject = ContextPositionPayload(itemID: itemID, preset: preset)
            positionMenu.addItem(presetItem)
        }
        positionParent.submenu = positionMenu
        menu.addItem(positionParent)

        menu.addItem(.separator())

        let lockItem = NSMenuItem(
            title: "锁定位置",
            action: #selector(contextToggleLock),
            keyEquivalent: ""
        )
        lockItem.target = self
        lockItem.state = store.preferences.lockOverlays ? .on : .off
        menu.addItem(lockItem)

        let hideItem = NSMenuItem(
            title: "隐藏",
            action: #selector(contextHideItem(_:)),
            keyEquivalent: ""
        )
        hideItem.target = self
        hideItem.representedObject = itemID
        menu.addItem(hideItem)

        return menu
    }

    @objc private func contextEditItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onRequestEditItem?(id)
    }

    @objc private func contextSelectStyle(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? ContextStylePayload else { return }
        store.mutateItem(id: payload.itemID) { item in
            item.style = payload.style
        }
    }

    @objc private func contextMoveToPreset(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? ContextPositionPayload else { return }
        let currentRect = store.items.first(where: { $0.id == payload.itemID })?.frame.cgRect
        let bounds = activeScreenVisibleBounds(for: currentRect)
        store.moveItem(id: payload.itemID, to: payload.preset, in: bounds)
    }

    @objc private func contextToggleLock() {
        store.updatePreferences { $0.lockOverlays.toggle() }
    }

    @objc private func contextHideItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        store.mutateItem(id: id) { $0.isVisible = false }
    }

    private func syncEditingBanner(visible: Bool) {
        if !visible {
            editingBannerPanel?.orderOut(nil)
            lastBannerLockedState = nil
            return
        }

        let locked = store.preferences.lockOverlays
        let bannerView = DesktopMottoEditingBannerView(restoreLocked: locked) { [weak self] in
            self?.store.isEditingLayout = false
        }

        let panel: NSPanel
        if let existing = editingBannerPanel, let hosting = editingBannerHostingView {
            hosting.rootView = bannerView
            panel = existing
        } else {
            let created = NSPanel(
                contentRect: CGRect(x: 0, y: 0, width: 380, height: 42),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.level = .statusBar
            created.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenNone]
            let hosting = NSHostingView(rootView: bannerView)
            created.contentView = hosting
            editingBannerPanel = created
            editingBannerHostingView = hosting
            panel = created
        }

        lastBannerLockedState = locked
        if let size = panel.contentView?.fittingSize, size.width > 0 {
            let screen = NSScreen.main?.visibleFrame
                ?? NSScreen.screens.first?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let x = screen.midX - size.width / 2
            let y = screen.maxY - size.height - 20
            panel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true)
        }

        panel.orderFrontRegardless()
    }
}
