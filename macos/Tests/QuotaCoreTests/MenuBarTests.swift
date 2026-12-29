import CoreGraphics
import QuotaCore
import XCTest

final class MenuBarTests: XCTestCase {
    private let rows: [MenuBarContent.Row] = [
        .init(.codex, (.week, 97)), .init(.antigravity, (.short, 54)),
    ]

    func testDesktopVisibleByDefaultAndPersistentToggle() throws {
        let suite = "QuotaPulse.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = Preferences(defaults)
        XCTAssertTrue(prefs.desktopVisible)
        prefs.desktopVisible = false
        XCTAssertFalse(Preferences(defaults).desktopVisible)
        prefs.desktopVisible = true
        XCTAssertTrue(Preferences(defaults).desktopVisible)
    }

    func testTipAndPreview() {
        let content = MenuBarContent(rows: rows, ui: .chinese, preview: false)
        XCTAssertEqual(content.toolTip, "Quota Pulse · Codex 7d 97% · Antigravity 5h 54%")
        for ui in UILanguage.allCases {
            let preview = MenuBarContent(rows: rows, ui: ui, preview: true)
            XCTAssertTrue(preview.toolTip.hasPrefix("Quota Pulse · " + ui[.preview] + " · "))
        }
    }

    func testMissingReadingsAndLocalPeriodLabels() {
        let services: [MenuBarContent.Row] = [.init(.codex, nil), .init(.cursor, (.month, 0))]
        let content = MenuBarContent(rows: services, ui: .english, preview: false)
        XCTAssertEqual(content.toolTip, "Quota Pulse · Codex – · Cursor Plan 0%")
        let empty = MenuBarContent(rows: [], ui: .chinese, preview: false)
        XCTAssertEqual(empty.toolTip, "Quota Pulse · 在设置中启用 Agent")
    }

    func testOnlyFourLocalizedShortcuts() {
        for ui in UILanguage.allCases {
            for visible in [true, false] {
                for pinned in [true, false] {
                    let menu = ShortcutItem.menu(ui: ui, visible: visible, pinned: pinned)
                    XCTAssertEqual(menu.map(\.action), [.visibility, .pin, .settings, .quit])
                    XCTAssertEqual(menu.map(\.commandKey), ["", "", ",", "q"])
                    let zh = [
                        visible ? "隐藏桌面挂件" : "显示桌面挂件",
                        pinned ? "贴合桌面" : "置顶悬浮", "设置…", "退出 Quota Pulse",
                    ]
                    let en = [
                        visible ? "Hide Desktop Widget" : "Show Desktop Widget",
                        pinned ? "Pin Widget to Desktop" : "Keep Widget on Top",
                        "Settings…", "Quit Quota Pulse",
                    ]
                    XCTAssertEqual(menu.map(\.title), ui == .chinese ? zh : en)
                }
            }
        }
    }

    func testButtonBesideNotch() {
        let frame = StatusPresentation.frame(
            button: CGRect(x: 858, y: 920, width: 40, height: 36),
            visible: CGRect(x: 0, y: 0, width: 1470, height: 920),
            size: CGSize(width: WidgetLayout.width, height: 392))
        XCTAssertEqual(frame.midX, 878)
        XCTAssertEqual(frame.maxY, 913)
        XCTAssertEqual(frame.width, 344)
        XCTAssertEqual(frame.height, 392)
    }

    func testBothEdgesAndSecondaryDisplay() {
        let screen = CGRect(x: -1920, y: -100, width: 1850, height: 900)
        for x in stride(from: -1920, through: -40, by: 10) {
            let frame = StatusPresentation.frame(
                button: CGRect(x: x, y: 800, width: 40, height: 24), visible: screen,
                size: CGSize(width: WidgetLayout.width, height: 392))
            XCTAssertTrue(screen.insetBy(dx: 12, dy: 0).contains(frame))
            XCTAssertEqual(frame.maxY, 793)
            XCTAssertEqual(frame.width, 344)
            if x == -1920 { XCTAssertEqual(frame.minX, screen.minX + 12) }
            if x == -40 { XCTAssertEqual(frame.maxX, screen.maxX - 12) }
        }
    }

    func testSmallDisplayAndAutoHiddenBar() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 600)
        let frame = StatusPresentation.frame(
            button: CGRect(x: 370, y: 570, width: 30, height: 30), visible: screen,
            size: CGSize(width: WidgetLayout.width, height: 800))
        XCTAssertEqual(frame, CGRect(x: 44, y: 12, width: 344, height: 551))
    }

    func testToggleDismissAndOpenSettings() {
        var state = StatusPresentation()
        XCTAssertEqual(state.handle(.primary), .show)
        XCTAssertTrue(state.isOpen)
        XCTAssertEqual(state.handle(.primary), .hide)
        XCTAssertFalse(state.isOpen)
        XCTAssertEqual(state.handle(.primary), .show)
        XCTAssertEqual(state.handle(.settings), .settings)
        XCTAssertFalse(state.isOpen)
        XCTAssertEqual(state.handle(.dismiss), .none)
        XCTAssertEqual(state.handle(.primary), .show)
        XCTAssertEqual(state.handle(.dismiss), .hide)
        XCTAssertEqual(state.handle(.dismiss), .none)
    }

    func testReopenAndSecondary() {
        var state = StatusPresentation()
        XCTAssertEqual(state.handle(.reopen(settingsVisible: false)), .show)
        XCTAssertEqual(state.handle(.reopen(settingsVisible: false)), .show)
        XCTAssertEqual(state.handle(.secondary), .menu)
        XCTAssertFalse(state.isOpen)
        XCTAssertEqual(state.handle(.reopen(settingsVisible: true)), .settings)
        XCTAssertFalse(state.isOpen)
    }
}
