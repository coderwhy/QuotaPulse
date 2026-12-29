import AppKit
import QuotaCore
import SwiftUI

// Nonactivating so that a quick look over a full-screen app leaves its Space intact.
final class StatusPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private weak var button: NSStatusBarButton?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var presented = false
    private var animating = false
    private var transition = 0
    var dismiss: (() -> Void)?
    var refresh: (() -> Void)?
    var settings: (() -> Void)?

    init(widget: Widget) {
        let host = NSHostingView(rootView: widget)
        host.sizingOptions = [.intrinsicContentSize]
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        contentView = host
        title = "Quota Pulse"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        acceptsMouseMovedEvents = true
        appearance = NSAppearance(named: .darkAqua)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        animationBehavior = .none
    }

    private var target: CGRect? {
        guard let window = button?.window, let screen = window.screen ?? NSScreen.main,
            let view = contentView
        else { return nil }
        return StatusPresentation.frame(
            button: window.frame, visible: screen.visibleFrame,
            size: view.fittingSize)
    }

    func reposition() {
        guard presented, !animating, let target, frame != target else { return }
        setFrame(target, display: true)
        invalidateShadow()
    }

    func present(below button: NSStatusBarButton) {
        self.button = button
        guard let target else {
            dismiss?()
            return
        }
        if presented {
            reposition()
            makeKeyAndOrderFront(nil)
            return
        }
        presented = true
        ignoresMouseEvents = false
        if !isVisible {
            alphaValue = 0
            setFrame(target.offsetBy(dx: 0, dy: 4), display: true)
        }
        invalidateShadow()
        makeKeyAndOrderFront(nil)
        watchEvents()
        animate(to: target, showing: true)
    }

    func hide(immediately: Bool = false) {
        guard presented || (immediately && isVisible) else { return }
        presented = false
        ignoresMouseEvents = true
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        if immediately {
            transition += 1
            animating = false
            orderOut(nil)
        } else {
            animate(to: frame.offsetBy(dx: 0, dy: 4), showing: false)
        }
    }

    private func animate(to rect: CGRect, showing: Bool) {
        transition += 1
        let current = transition
        animating = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = showing ? 1 : 0
            animator().setFrame(rect, display: true)
        } completionHandler: { [weak self] in
            guard let self, self.transition == current else { return }
            self.animating = false
            if showing { self.reposition() } else { self.orderOut(nil) }
        }
    }

    override func resignKey() {
        super.resignKey()
        if presented { dismiss?() }
    }

    private func watchEvents() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.dismiss?()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) {
            [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if self.isKeyWindow && self.handleKey(event) { return nil }
            } else if event.window !== self && event.window !== self.button?.window {
                self.dismiss?()
            }
            return event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            dismiss?()
            return true
        }
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
        else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "r": refresh?()
        case ",": settings?()
        case "q": NSApp.terminate(nil)
        default: return false
        }
        return true
    }
}
