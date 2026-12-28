import AppKit
import SwiftUI

@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    private let panel: PopupPanel
    var isVisible: Bool {
        panel.isVisible
    }

    private let model: HistoryPopupModel

    init(model: HistoryPopupModel, onDismiss: @escaping () -> Void) {
        self.model = model
        panel = PopupPanel(
            contentRect: NSRect(origin: .zero, size: NSSize(width: 520, height: 460)),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        super.init()

        panel.delegate = self
        panel.onOrderOut = onDismiss
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = NSHostingView(rootView: HistoryPopupView(model: model))
        panel.onKeyDown = { [model] event, isTextEditing, hasMarkedText in
            MainActor.assumeIsolated {
                HistoryPopupKeyAction.handle(
                    event: event,
                    isTextEditing: isTextEditing,
                    hasMarkedText: hasMarkedText,
                    model: model
                )
            }
        }

        model.onClose = { [weak self] in
            self?.panel.orderOut(nil)
        }
    }

    func show(at screenPoint: NSPoint, initialMode: HistoryPopupInitialMode) {
        model.prepare(initialMode: initialMode)
        NSApp.activate(ignoringOtherApps: true)
        panel.setFrameOrigin(origin(for: screenPoint, windowSize: panel.frame.size))
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func refresh() {
        model.refresh()
    }

    func close() {
        panel.orderOut(nil)
    }

    func windowDidResignKey(_: Notification) {
        guard !model.isShowingFavoriteNamePrompt else {
            return
        }

        panel.orderOut(nil)
    }

    private func origin(for screenPoint: NSPoint, windowSize: NSSize) -> NSPoint {
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(screenPoint) } ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            return screenPoint
        }

        var origin = NSPoint(x: screenPoint.x, y: screenPoint.y - windowSize.height)
        if origin.x + windowSize.width > visibleFrame.maxX {
            origin.x = visibleFrame.maxX - windowSize.width
        }
        if origin.x < visibleFrame.minX {
            origin.x = visibleFrame.minX
        }
        if origin.y < visibleFrame.minY {
            origin.y = min(screenPoint.y, visibleFrame.maxY - windowSize.height)
        }
        if origin.y + windowSize.height > visibleFrame.maxY {
            origin.y = visibleFrame.maxY - windowSize.height
        }

        return origin
    }
}

final class PopupPanel: NSPanel {
    var onKeyDown: ((NSEvent, Bool, Bool) -> Bool)?
    var onOrderOut: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        // キーになる前に隠したパネルでは、キー解除やウィンドウを閉じる通知が届かない。
        onOrderOut?()
    }

    override var canBecomeKey: Bool {
        true
    }

    override func sendEvent(_ event: NSEvent) {
        let textView = firstResponder as? NSTextView
        if event.type == .keyDown,
           onKeyDown?(event, textView != nil, textView?.hasMarkedText() == true) == true {
            return
        }

        super.sendEvent(event)
    }

    override func cancelOperation(_: Any?) {
        orderOut(nil)
    }
}
