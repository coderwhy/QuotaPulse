import AppKit
import Combine
import QuotaCore
import SwiftUI

private final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    private var press: NSEvent?

    var refresh: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers?.lowercased() == "r", let refresh
        {
            refresh()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    var onClick: ((CGPoint, Int) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if styleMask.contains(.nonactivatingPanel) {
            let p = event.locationInWindow
            switch event.type {
            case .leftMouseDown:
                press = nil
                if p.x < frame.width - 104 || p.y < frame.height - WidgetLayout.header {
                    press = event
                    return
                }
            case .leftMouseDragged:
                if let down = press {
                    let start = down.locationInWindow
                    if hypot(p.x - start.x, p.y - start.y) >= 3 {
                        press = nil
                        performDrag(with: down)
                    }
                    return
                }
            case .leftMouseUp:
                if let down = press {
                    press = nil
                    let point = down.locationInWindow
                    onClick?(CGPoint(x: point.x, y: frame.height - point.y), down.clickCount)
                    return
                }
            default: break
            }
        }
        super.sendEvent(event)
    }

    init<V: View>(_ root: V, interactive: Bool = false) {
        let host = NSHostingView(rootView: root)
        host.sizingOptions = [.intrinsicContentSize]
        let frame = NSRect(origin: .zero, size: host.fittingSize)
        super.init(
            contentRect: frame, styleMask: interactive ? [.borderless] : [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        contentView = host
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        hasShadow = true
        acceptsMouseMovedEvents = true
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .none
    }
}

@MainActor
private final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    private let iconWidth: CGFloat = 24
    private lazy var status = NSStatusBar.system.statusItem(withLength: iconWidth)
    private var presentation = StatusPresentation()
    private lazy var popup: StatusPanel = {
        let window = StatusPanel(
            widget: Widget(
                store: store, showSettings: settings, updateFrames: { _ in },
                selectAgent: selectAgent, togglePin: nil))
        window.dismiss = { [weak self] in self?.handle(.dismiss) }
        window.refresh = store.manualRefresh
        window.settings = settings
        return window
    }()
    var panel: GlassPanel!
    private var cardFrames: [Service: CGRect] = [:]
    var editor: GlassPanel?
    var subscriptions = Set<AnyCancellable>()
    var background: NSWindow?
    let shooting = CommandLine.arguments.contains("--capture")
    let positionKey = "widgetTopLeft"

    func applicationDidFinishLaunching(_ notification: Notification) {
        store.maxHeight = (NSScreen.main?.visibleFrame.height ?? 840) - (shooting ? 92 : 28)
        if shooting {
            store.preview = true
            store.captureStyle = .clear
            do {
                try FileManager.default.createDirectory(
                    atPath: "artifacts", withIntermediateDirectories: true)
            } catch { exit(1) }
        }
        panel = GlassPanel(
            Widget(
                store: store, showSettings: settings,
                updateFrames: { [weak self] in self?.cardFrames = $0 },
                selectAgent: selectAgent, togglePin: pin))
        panel.refresh = store.manualRefresh
        panel.onClick = { [weak self] point, count in
            guard let self, point.y >= WidgetLayout.header,
                point.y < WidgetLayout.header + WidgetLayout.availableHeight(
                    limit: self.store.maxHeight, resets: self.store.horizon.summary.count),
                let (service, rect) = self.cardFrames.first(where: { $0.value.contains(point) })
            else { return }
            let missingRow =
                self.store.periods(service).isEmpty && point.y >= rect.midY && point.x >= rect.minX + WidgetLayout.cardInset + WidgetLayout.badge + WidgetLayout.badgeGap
            if count == 2 || missingRow { self.selectAgent(service) }
        }
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.title = "Quota Pulse"
        position()
        applyLevel()
        if !shooting && store.desktopShown { panel.orderFrontRegardless() }
        panel.delegate = self
        status.button?.target = self
        status.button?.action = #selector(statusClicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        if let icon = NSImage(systemSymbolName: "waveform", accessibilityDescription: store.ui[.quota]) {
            icon.isTemplate = true
            status.button?.image = icon
            status.button?.imagePosition = .imageOnly
        }
        if let window = status.button?.window {
            NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: window)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in
                    guard let self, self.presentation.isOpen else { return }
                    self.popup.reposition()
                }.store(in: &subscriptions)
        }
        store.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.summary() }.store(
            in: &subscriptions)
        summary()
        if shooting {
            createStudio()
            return
        }
        NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                self?.store.systemLanguage = LanguagePreference.system.resolve()
            }.store(in: &subscriptions)
        Timer.publish(every: 10, on: .main, in: .common).autoconnect()
            .sink { [weak self] date in
                self?.store.clock = date
                self?.store.syncLoginItem()
            }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.store.refresh() }.store(
                in: &subscriptions)
        store.refresh()
        if CommandLine.arguments.contains("--settings") { settings() }
    }

    func position() {
        guard let main = NSScreen.main else { return }
        let frame = main.visibleFrame
        var point = NSPoint(x: frame.maxX - panel.frame.width - 20, y: frame.maxY - panel.frame.height - 18)
        let anchor = UserDefaults.standard.string(forKey: positionKey)
        if !shooting, let raw = anchor ?? UserDefaults.standard.string(forKey: "widgetOrigin") {
            var saved = NSPointFromString(raw)
            if anchor != nil { saved.y -= panel.frame.height }
            if NSScreen.screens.contains(where: {
                $0.visibleFrame.contains(NSRect(origin: saved, size: panel.frame.size))
            }) {
                point = saved
            }
        }
        panel.setFrameOrigin(point)
    }

    func windowDidMove(_ notification: Notification) {
        guard !shooting, let window = notification.object as? NSWindow, window === panel else { return }
        let topLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(topLeft), forKey: positionKey)
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        handle(.dismiss)
        if panel != nil {
            store.maxHeight = (panel.screen?.visibleFrame.height ?? 840) - 28
            position()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reveal()
        return false
    }

    // Launch Services normally reopens the existing app. Handle forced new processes too.
    func claimInstance() -> Bool {
        guard !shooting, let id = Bundle.main.bundleIdentifier else { return true }
        let name = Notification.Name(id + ".reopen")
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self, selector: #selector(reopenRequested), name: name, object: nil,
            suspensionBehavior: .deliverImmediately)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(id + ".lock")
        // Keep the descriptor open for the process lifetime. The kernel releases it on exit.
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return true }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return true }
        let occupied = errno == EWOULDBLOCK
        close(fd)
        guard occupied else { return true }
        center.removeObserver(self, name: name, object: nil)
        center.postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
        return false
    }

    @objc private func reopenRequested(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.reveal() }
    }

    private func reveal() {
        guard !shooting, panel != nil else { return }
        NSApp.unhide(nil)
        handle(.reopen(settingsVisible: editor?.isVisible == true))
    }

    func applyLevel() {
        let level: NSWindow.Level =
            store.pinned || store.preview
            ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if panel.level != level { panel.level = level }
    }

    func resize() {
        guard let view = panel.contentView, let screen = panel.screen ?? NSScreen.main else { return }
        let height = ceil(view.fittingSize.height)
        let f = screen.visibleFrame
        guard height > 0, abs(height - panel.frame.height) > 0.4 else { return }
        let margin = WidgetLayout.margin
        let y = max(f.minY + margin, min(f.maxY - margin, panel.frame.maxY) - height)
        panel.setFrame(NSRect(x: panel.frame.minX, y: y, width: WidgetLayout.width, height: height), display: true)
        panel.invalidateShadow()
    }

    func summary() {
        let ui = store.ui
        editor?.title = ui[.title]
        status.button?.image?.accessibilityDescription = ui[.quota]
        resize()
        guard !shooting else { return }
        applyLevel()
        if panel.isVisible != store.desktopShown {
            if store.desktopShown { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        }
        if presentation.isOpen { popup.reposition() }
        let rows = store.visible.map { service in
            let reading = store.periods(service).first.flatMap { period in
                store.reading(service, period).map { (period, $0.remaining) }
            }
            return MenuBarContent.Row(service, reading)
        }
        let tip = MenuBarContent(rows: rows, ui: ui, preview: store.preview).toolTip
        if let button = status.button, button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        let secondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        handle(secondary ? .secondary : .primary)
    }

    private func handle(_ event: StatusPresentation.Event) {
        switch presentation.handle(event) {
        case .show:
            guard let button = status.button else {
                handle(.dismiss)
                return
            }
            store.popupMaxHeight = (button.window?.screen?.visibleFrame.height ?? 840) - 28
            popup.present(below: button)
        case .hide:
            popup.hide()
        case .settings:
            if !shooting { popup.hide(immediately: true) }
            showSettings()
        case .menu:
            popup.hide(immediately: true)
            showShortcuts()
        case .none: break
        }
    }

    private func showShortcuts() {
        guard let button = status.button else { return }
        let menu = NSMenu()
        for item in ShortcutItem.menu(ui: store.ui, visible: store.desktopShown, pinned: store.pinned) {
            let action: Selector
            switch item.action {
            case .visibility: action = #selector(toggle)
            case .pin: action = #selector(pin)
            case .settings: action = #selector(settings)
            case .quit: action = #selector(quit)
            }
            let entry = NSMenuItem(title: item.title, action: action, keyEquivalent: item.commandKey)
            entry.target = self
            entry.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        // Anchor below the full menu bar, including its padding on notched displays.
        guard let frame = button.window?.frame else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: frame.minY - 6), in: nil)
    }

    @objc func toggle() {
        store.desktopVisible = !store.desktopShown
        store.preview = false
    }
    @objc func pin() {
        store.preview = false
        store.pinned.toggle()
    }
    func preview() {
        store.preview.toggle()
        summary()
        if editor?.isVisible == true { editor?.orderFrontRegardless() }
    }
    func selectAgent(_ service: Service) {
        store.selected = service
        settings()
    }

    @objc func settings() { handle(.settings) }

    private func showSettings() {
        store.syncLoginItem()
        if editor == nil {
            let w = GlassPanel(
                SettingsPanel(store: store, preview: preview, close: closeSettings), interactive: true)
            w.refresh = store.manualRefresh
            w.title = store.ui[.title]
            w.level = .floating
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            editor = w
        }
        if shooting { return }
        guard let w = editor, let screen = panel.screen ?? NSScreen.main else { return }
        let f = screen.visibleFrame
        let x = panel.frame.minX - w.frame.width - 20
        let origin = x >= f.minX ? x : min(f.maxX - w.frame.width, panel.frame.maxX + 20)
        w.setFrameOrigin(
            NSPoint(x: max(f.minX, origin), y: max(f.minY, min(f.maxY, panel.frame.maxY) - w.frame.height)))
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
    func closeSettings() {
        if store.preview { preview() }
        editor?.orderOut(nil)
    }
    @objc func quit() { NSApp.terminate(nil) }

    // Render one panel at a time, with a real window shadow on an opaque isolated stage.
    func createStudio() {
        let backing = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        backing.isOpaque = true
        backing.hasShadow = false
        backing.level = .popUpMenu
        backing.ignoresMouseEvents = true
        backing.animationBehavior = .none
        background = backing
        store.refresh(localOnly: true)
        store.$fetching.filter { $0.isEmpty }.prefix(1).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task { await self.shoot() }
            }.store(in: &subscriptions)
    }

    func shoot() async {
        let palette =
            CommandLine.arguments.compactMap(StudioWallpaper.Palette.init(rawValue:)).first ?? .aurora
        for language in [LanguagePreference.zhHans, .english] {
            store.captureLanguage = language
            let extra = language == .zhHans ? ["widget-smoked", "hover-preview"] : []
            for name in ["widget-showcase", "widget-live", "settings-preview"] + extra {
                await photograph(name, suffix: language == .english ? "-en" : "", palette: palette)
            }
        }
        NSApp.terminate(nil)
    }

    func photograph(_ name: String, suffix: String, palette: StudioWallpaper.Palette) async {
        store.preview = name == "widget-showcase"
        store.captureHover = name == "hover-preview"
        store.captureStyle = name == "widget-smoked" ? .smoked : .clear
        try? await Task.sleep(nanoseconds: 250_000_000)
        resize()
        let target: GlassPanel
        if name == "settings-preview" {
            settings()
            guard let editor else { exit(1) }
            target = editor
        } else {
            target = panel
        }
        guard let background, let screen = NSScreen.main, let primary = NSScreen.screens.first else {
            exit(1)
        }
        let area = screen.visibleFrame
        let origin = NSPoint(
            x: floor(area.midX - target.frame.width / 2),
            y: floor(area.midY - target.frame.height / 2))
        target.ignoresMouseEvents = true
        target.setFrameOrigin(origin)
        let frame = target.frame.insetBy(dx: -44, dy: -44).integral
        guard area.contains(frame) else {
            print("Capture needs \(frame.size) points of visible space.")
            exit(1)
        }
        background.setFrame(frame.insetBy(dx: -16, dy: -16), display: true)
        background.contentView = NSHostingView(rootView: StudioWallpaper(palette: palette))
        background.orderFrontRegardless()
        target.level = NSWindow.Level(rawValue: background.level.rawValue + 1)
        target.orderFrontRegardless()
        target.invalidateShadow()
        try? await Task.sleep(nanoseconds: 500_000_000)
        let region = CGRect(
            x: frame.minX, y: primary.frame.maxY - frame.maxY,
            width: frame.width, height: frame.height)
        guard stageIsClear(region, target: target, backing: background) else {
            print("Capture interrupted by another window.")
            exit(1)
        }
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let path = "artifacts/\(name)\(suffix).png"
        tool.arguments = [
            "-x", "-R\(Int(region.minX)),\(Int(region.minY)),\(Int(region.width)),\(Int(region.height))",
            path,
        ]
        do {
            try tool.run()
            tool.waitUntilExit()
        } catch {
            print(error)
            exit(1)
        }
        guard tool.terminationStatus == 0, let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let bitmap = NSBitmapImageRep(data: data),
            bitmap.pixelsWide == Int(frame.width * screen.backingScaleFactor),
            bitmap.pixelsHigh == Int(frame.height * screen.backingScaleFactor)
        else {
            print("Failed to capture \(name) at display resolution.")
            exit(1)
        }
        print(path, bitmap.pixelsWide, bitmap.pixelsHigh, screen.backingScaleFactor, palette.rawValue)
        target.orderOut(nil)
    }

    func stageIsClear(_ region: CGRect, target: NSWindow, backing: NSWindow) -> Bool {
        guard
            let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return false }
        var foundPanel = false
        for window in windows {
            guard let id = window[kCGWindowNumber as String] as? Int,
                let values = window[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: values as CFDictionary),
                bounds.intersects(region)
            else { continue }
            if id == backing.windowNumber { return foundPanel && bounds.contains(region) }
            if id == target.windowNumber { foundPanel = true } else { return false }
        }
        return false
    }
}

if CommandLine.arguments.dropFirst() == ["--enable-login"] {
    let login = LoginItem()
    do {
        try login.setEnabled(true)
        print("SMAppService.mainApp", login.description)
    } catch {
        print("SMAppService.mainApp", login.description, error)
        exit(1)
    }
} else if CommandLine.arguments.contains("--login-status") {
    print("SMAppService.mainApp", LoginItem().description, Bundle.main.bundleURL.path)
} else if CommandLine.arguments.contains("--check-sources") {
    let registry = AgentRegistry()
    for service in Service.allCases {
        guard let provider = registry.providers[service] else { continue }
        let snapshot = provider.read(allowCLI: false)
        let results = service.periods.map { p in
            let reading = snapshot.resolve(p, calibration: Calibration(), at: Date()).0
            return UILanguage.english.period(p, for: service) + " "
                + (reading.map { $0.reset == nil ? "available" : "available+reset" } ?? "unavailable")
        }
        print(
            service.rawValue, provider.installed ? "detected" : "not detected",
            UILanguage.english.source(snapshot.source),
            results.joined(separator: ", "))
    }
} else {
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        let delegate = Delegate()
        guard delegate.claimInstance() else { return }
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
