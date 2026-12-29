import CoreGraphics
import Foundation

extension Preferences {
    public var desktopVisible: Bool {
        get { defaults.object(forKey: "desktopVisible") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "desktopVisible") }
    }
}

public struct MenuBarContent {
    public let toolTip: String

    public struct Row {
        let service: Service
        let reading: (Period, Int)?

        public init(_ service: Service, _ reading: (Period, Int)?) {
            self.service = service
            self.reading = reading
        }
    }

    public init(rows: [Row], ui: UILanguage, preview: Bool) {
        var tip = ["Quota Pulse"]
        if preview { tip.append(ui[.preview]) }
        if rows.isEmpty { tip.append(ui[.enable]) }
        for row in rows {
            let value = row.reading.map { ui.period($0.0, for: row.service) + " \($0.1)%" }
            tip.append(row.service.rawValue + " " + (value ?? "–"))
        }
        toolTip = tip.joined(separator: " · ")
    }
}

public struct ShortcutItem {
    public enum Action { case visibility, pin, settings, quit }
    public let action: Action
    public let title: String
    public let symbol: String
    public let commandKey: String

    public static func menu(ui: UILanguage, visible: Bool, pinned: Bool) -> [Self] {
        [
            .init(
                action: .visibility, title: ui[visible ? .hide : .show],
                symbol: visible ? "eye.slash" : "eye", commandKey: ""),
            .init(
                action: .pin, title: ui[pinned ? .desktop : .floating],
                symbol: pinned ? "desktopcomputer" : "pin", commandKey: ""),
            .init(action: .settings, title: ui[.settings] + "…", symbol: "gearshape", commandKey: ","),
            .init(action: .quit, title: ui[.quit], symbol: "power", commandKey: "q"),
        ]
    }
}

public struct StatusPresentation {
    public enum Event {
        case primary, secondary, dismiss, settings
        case reopen(settingsVisible: Bool)
    }
    public enum Effect { case show, hide, menu, settings, none }
    public private(set) var isOpen = false

    public init() {}

    public mutating func handle(_ event: Event) -> Effect {
        let effect: Effect
        switch event {
        case .primary: effect = isOpen ? .hide : .show
        case .dismiss: effect = isOpen ? .hide : .none
        case .secondary: effect = .menu
        case .settings: effect = .settings
        case .reopen(let visible): effect = visible ? .settings : .show
        }
        isOpen = effect == .show
        return effect
    }

    // AppKit coordinates. The notch only constrains the button, not the space below the bar.
    public static func frame(button: CGRect, visible: CGRect, size: CGSize) -> CGRect {
        let margin = WidgetLayout.margin
        let top = min(button.minY, visible.maxY) - 7
        let width = min(size.width, max(0, visible.width - 2 * margin))
        let height = min(size.height, max(0, top - visible.minY - margin))
        let x = min(
            max(visible.minX + margin, (button.midX - width / 2).rounded()),
            visible.maxX - margin - width)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }
}
