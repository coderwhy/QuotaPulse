import QuotaCore
import SwiftUI
import XCTest

final class WidgetLayoutTests: XCTestCase {
    func testCompactPanels() {
        let fixed = WidgetLayout.fixedHeight(resets: 3)
        XCTAssertEqual(WidgetLayout.width, 344)
        XCTAssertEqual(fixed + WidgetLayout.cardsHeight(periods: [1, 2]), 392)
        XCTAssertEqual(fixed + WidgetLayout.cardsHeight(periods: [2, 2, 2, 2]), 585)
        XCTAssertEqual(WidgetLayout.cardsHeight(periods: [0]), WidgetLayout.cardsHeight(periods: [1]))
        XCTAssertEqual(WidgetLayout.cardsHeight(periods: []), 0)
    }

    func testContentSpacingAndInsets() {
        XCTAssertEqual(WidgetLayout.header, 48)
        XCTAssertEqual(WidgetLayout.cardsHeight(periods: [1]), 58)
        XCTAssertEqual(WidgetLayout.cardsHeight(periods: [2]), 77)
        XCTAssertEqual(WidgetLayout.cardsHeight(periods: [3]), 96)
        XCTAssertEqual(WidgetLayout.fixedHeight(resets: 0), WidgetLayout.fixedHeight(resets: 1))
        XCTAssertEqual(WidgetLayout.fixedHeight(resets: 3) - WidgetLayout.fixedHeight(resets: 1), 48)
    }

    @MainActor
    func testSettingsTextFitsBothLanguages() {
        func width(_ text: String, _ size: CGFloat) -> CGFloat {
            NSHostingView(rootView: Text(text).font(.system(size: size, weight: .medium))
                .fixedSize()).fittingSize.width
        }
        let bodyWidth: CGFloat = 404  // Editor width excluding 16 pt insets.
        for ui in UILanguage.allCases {
            XCTAssertLessThanOrEqual(width(ui[.fallbackHint], 11.5), bodyWidth)
            XCTAssertLessThanOrEqual(width(ui[.manualHint], 11.5), bodyWidth)
            let sliderLabels = width(ui[.transparency], 11.5) + width("100%", 11.5) + 8
            XCTAssertLessThanOrEqual(sliderLabels, 128)
        }
        for service in Service.allCases {
            // Inset, row padding, checkbox and gap, badge, two gaps and the detection dot.
            let available: CGFloat = 95
            XCTAssertLessThanOrEqual(width(service.rawValue, 12), available)
        }
    }

    func testScrollableArea() {
        for count in 0...3 {
            let available = WidgetLayout.availableHeight(limit: 500, resets: count)
            XCTAssertEqual(available + WidgetLayout.fixedHeight(resets: count), 500)
            XCTAssertGreaterThan(WidgetLayout.cardsHeight(periods: [2, 2, 2, 2]), available)
        }
    }

    @MainActor
    func testBilingualTextFitsNativeColumns() {
        func width(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .semibold) -> CGFloat {
            NSHostingView(rootView: Text(text).font(.system(size: size, weight: weight))
                .monospacedDigit().fixedSize()).fittingSize.width
        }
        for text in ["6天 20时", "2时 17分", "23时 59分", "30天 23时", "6d 20h", "2h 17m", "23h 59m", "30d 23h"] {
            XCTAssertLessThanOrEqual(width(text, 10.5, .medium), WidgetLayout.countdownWidth, text)
        }
        XCTAssertLessThanOrEqual(width("100%", 11), WidgetLayout.percentWidth)
        for ui in UILanguage.allCases {
            let pill = max(width(ui.count(7), 9.5, .medium), width(ui[.preview], 9.5, .medium))
            let title = width("Quota Pulse", 13) + pill + max(78, width(ui[.left], 10, .medium))
            // Signal, pill padding, four gaps and the two outer insets.
            XCTAssertLessThanOrEqual(title + 21 + 14 + 28 + 2 * WidgetLayout.inset + 2, WidgetLayout.width)
            let content = WidgetLayout.width - 2 * WidgetLayout.inset
            let columns = content - 2 * WidgetLayout.cardInset - WidgetLayout.badge - WidgetLayout.badgeGap
            let name = max(width("Antigravity", 12), width("Claude Code", 12))
            XCTAssertLessThanOrEqual(name + width(ui[.low], 10, .medium) + 44, columns)
            XCTAssertLessThanOrEqual(width(ui[.today], 9), (content - 7 * WidgetLayout.dayGap) / 8)
            for service in Service.allCases {
                for period in service.periods {
                    let label = width(ui.period(period, for: service), 10)
                    let reserved = WidgetLayout.labelWidth(period, ui: ui)
                    XCTAssertLessThanOrEqual(label, reserved, ui.period(period, for: service))
                    let meter = columns - reserved - WidgetLayout.percentWidth
                        - WidgetLayout.countdownWidth - 3 * WidgetLayout.columnGap
                    let segmentPixels = (meter - 9 * WidgetLayout.segmentGap) * 2 / 10
                    XCTAssertGreaterThanOrEqual(segmentPixels, 6)
                    XCTAssertEqual(segmentPixels, segmentPixels.rounded())
                }
            }
        }
        XCTAssertLessThanOrEqual(width("Reset Horizon", 11.5) + width("Dec 29   →   Jan 5", 10, .medium) + 45, 312)
    }
}
