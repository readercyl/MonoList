import AppKit
import SwiftUI

final class DesktopMottoInteractionView: NSView {
    var isInteractive: Bool = true {
        didSet {
            if !isInteractive {
                setHovering(false)
            }
            updateTrackingAreas()
        }
    }
    var isEditingLayout: Bool = false

    var onHoverChanged: ((Bool) -> Void)?
    var onDoubleClick: (() -> Void)?
    var onFrameCommitted: ((CGRect) -> Void)?
    var onEscapePressed: (() -> Void)?
    var onContextMenuRequested: (() -> NSMenu?)?

    private enum DragMode {
        case none
        case move(initialMouse: NSPoint, initialFrame: CGRect, moved: Bool)
        case resize(initialMouse: NSPoint, initialFrame: CGRect)
    }

    private var dragMode: DragMode = .none
    private var trackingArea: NSTrackingArea?
    private var isHovering: Bool = false
    private let resizeHandleSize: CGFloat = 26
    private let dragThreshold: CGFloat = 2.5

    override var acceptsFirstResponder: Bool {
        isEditingLayout
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isInteractive else { return nil }
        return bounds.contains(point) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
            trackingArea = nil
        }
        guard isInteractive else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isInteractive else { return }
        setHovering(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovering(false)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard isInteractive else { return nil }
        return onContextMenuRequested?()
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractive, let window else {
            super.mouseDown(with: event)
            return
        }

        if isEditingLayout {
            window.makeFirstResponder(self)
        }

        if event.clickCount == 2 {
            dragMode = .none
            onDoubleClick?()
            return
        }

        let localPoint = convert(event.locationInWindow, from: nil)
        let screenPoint = NSEvent.mouseLocation
        let inResizeZone = localPoint.x >= bounds.width - resizeHandleSize && localPoint.y <= resizeHandleSize

        if inResizeZone {
            dragMode = .resize(initialMouse: screenPoint, initialFrame: window.frame)
        } else {
            dragMode = .move(initialMouse: screenPoint, initialFrame: window.frame, moved: false)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isInteractive, let window else { return }
        let currentMouse = NSEvent.mouseLocation

        switch dragMode {
        case .none:
            return
        case let .move(initialMouse, initialFrame, moved):
            let dx = currentMouse.x - initialMouse.x
            let dy = currentMouse.y - initialMouse.y
            let exceeded = moved || hypot(dx, dy) >= dragThreshold
            guard exceeded else { return }
            dragMode = .move(initialMouse: initialMouse, initialFrame: initialFrame, moved: true)
            let nextFrame = CGRect(
                x: initialFrame.origin.x + dx,
                y: initialFrame.origin.y + dy,
                width: initialFrame.width,
                height: initialFrame.height
            )
            window.setFrame(nextFrame, display: true)
        case let .resize(initialMouse, initialFrame):
            let dx = currentMouse.x - initialMouse.x
            let dy = currentMouse.y - initialMouse.y
            let nextWidth = min(
                CGFloat(DesktopMottoFrame.maxWidth),
                max(CGFloat(DesktopMottoFrame.minWidth), initialFrame.width + dx)
            )
            let nextHeight = min(
                CGFloat(DesktopMottoFrame.maxHeight),
                max(CGFloat(DesktopMottoFrame.minHeight), initialFrame.height - dy)
            )
            let topY = initialFrame.maxY
            let nextFrame = CGRect(
                x: initialFrame.origin.x,
                y: topY - nextHeight,
                width: nextWidth,
                height: nextHeight
            )
            window.setFrame(nextFrame, display: true)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isInteractive, let window else { return }
        let shouldCommit: Bool
        switch dragMode {
        case .none:
            shouldCommit = false
        case let .move(_, _, moved):
            shouldCommit = moved
        case .resize:
            shouldCommit = true
        }
        dragMode = .none
        if shouldCommit {
            onFrameCommitted?(window.frame)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, isEditingLayout {
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }

    private func setHovering(_ next: Bool) {
        guard isHovering != next else { return }
        isHovering = next
        onHoverChanged?(next)
    }
}

final class DesktopMottoOverlayWindow: NSPanel {
    let itemID: UUID
    private let hostingView: NSHostingView<DesktopMottoOverlayView>
    private let interactionView: DesktopMottoInteractionView

    private var currentItem: DesktopMottoItem
    private var currentEditingLayout: Bool
    private var currentLocked: Bool
    private var isHovering: Bool = false

    var onFrameCommitted: ((UUID, CGRect) -> Void)?
    var onDoubleClick: ((UUID) -> Void)?
    var onEscapePressed: (() -> Void)?
    var onContextMenuRequested: ((UUID) -> NSMenu?)?

    private static let wallpaperOverlayLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
    )

    init(item: DesktopMottoItem, isEditingLayout: Bool, isLocked: Bool, showOnAllSpaces: Bool) {
        self.itemID = item.id
        self.currentItem = item
        self.currentEditingLayout = isEditingLayout
        self.currentLocked = isLocked
        self.hostingView = NSHostingView(
            rootView: DesktopMottoOverlayView(
                item: item,
                isEditingLayout: isEditingLayout,
                isHoveringInteractive: false
            )
        )
        self.interactionView = DesktopMottoInteractionView(frame: .zero)

        super.init(
            contentRect: item.frame.cgRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        interactionView.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView(frame: CGRect(origin: .zero, size: item.frame.cgRect.size))
        container.wantsLayer = true
        container.addSubview(hostingView)
        container.addSubview(interactionView)

        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: container.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            interactionView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            interactionView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            interactionView.topAnchor.constraint(equalTo: container.topAnchor),
            interactionView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        contentView = container

        interactionView.onHoverChanged = { [weak self] hovering in
            guard let self else { return }
            self.isHovering = hovering
            self.refreshOverlayView()
        }
        interactionView.onDoubleClick = { [weak self] in
            guard let self else { return }
            self.onDoubleClick?(self.itemID)
        }
        interactionView.onFrameCommitted = { [weak self] rect in
            guard let self else { return }
            self.onFrameCommitted?(self.itemID, rect)
        }
        interactionView.onEscapePressed = { [weak self] in
            self?.onEscapePressed?()
        }
        interactionView.onContextMenuRequested = { [weak self] in
            guard let self else { return nil }
            return self.onContextMenuRequested?(self.itemID)
        }

        apply(
            item: item,
            isEditingLayout: isEditingLayout,
            isLocked: isLocked,
            showOnAllSpaces: showOnAllSpaces
        )
    }

    override var canBecomeKey: Bool {
        currentEditingLayout
    }

    override var canBecomeMain: Bool {
        false
    }

    func apply(item: DesktopMottoItem, isEditingLayout: Bool, isLocked: Bool, showOnAllSpaces: Bool) {
        currentItem = item
        currentEditingLayout = isEditingLayout
        currentLocked = isLocked

        let interactive = isEditingLayout || !isLocked
        if !interactive {
            isHovering = false
        }

        interactionView.isEditingLayout = isEditingLayout
        interactionView.isInteractive = interactive
        refreshOverlayView()

        var behaviors: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone]
        if showOnAllSpaces {
            behaviors.insert(.canJoinAllSpaces)
        }
        collectionBehavior = behaviors

        level = isEditingLayout ? .floating : Self.wallpaperOverlayLevel
        ignoresMouseEvents = !interactive

        let targetFrame = item.frame.cgRect
        if abs(frame.origin.x - targetFrame.origin.x) > 0.5 ||
            abs(frame.origin.y - targetFrame.origin.y) > 0.5 ||
            abs(frame.width - targetFrame.width) > 0.5 ||
            abs(frame.height - targetFrame.height) > 0.5 {
            setFrame(targetFrame, display: true)
        }
    }

    private func refreshOverlayView() {
        let showHover = !currentEditingLayout && !currentLocked && isHovering
        hostingView.rootView = DesktopMottoOverlayView(
            item: currentItem,
            isEditingLayout: currentEditingLayout,
            isHoveringInteractive: showHover
        )
    }
}
