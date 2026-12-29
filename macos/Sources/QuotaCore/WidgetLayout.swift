import CoreGraphics

/// Point sizes shared by SwiftUI, AppKit hit testing and the scrolling viewport.
public enum WidgetLayout {
    public static let width: CGFloat = 344
    public static let inset: CGFloat = 16
    public static let headerLine: CGFloat = 17
    public static let headerGap: CGFloat = 15
    public static let header = inset + headerLine + headerGap
    public static let cardSpacing: CGFloat = 10
    public static let cardInset: CGFloat = 13
    public static let badge: CGFloat = 32
    public static let badgeGap: CGFloat = 12
    public static let cardPadding: CGFloat = 11
    public static let row: CGFloat = 15
    public static let rowGap: CGFloat = 4
    public static let titleGap: CGFloat = 6
    public static let columnGap: CGFloat = 7
    public static let percentWidth: CGFloat = 34
    public static let countdownWidth: CGFloat = 56
    public static let meterHeight: CGFloat = 5.5
    public static let segmentGap: CGFloat = 3
    public static let dateHeader: CGFloat = 42
    public static let calendar: CGFloat = 52
    public static let dayGap: CGFloat = 4
    public static let divider: CGFloat = 27
    public static let resetRow: CGFloat = 14
    public static let resetGap: CGFloat = 10
    public static let margin: CGFloat = 12

    // Leave an integral number of Retina pixels per meter segment for each label class.
    public static func labelWidth(_ period: Period, ui: UILanguage) -> CGFloat {
        guard ui == .english else { return 24 }
        switch period {
        case .completion: return 69
        case .month, .model, .models: return 44
        case .other, .chat: return 34
        default: return 24
        }
    }

    public static func cardsHeight(periods: [Int]) -> CGFloat {
        CGFloat(max(0, periods.count - 1)) * cardSpacing + periods.reduce(0) { height, count in
            let readings = CGFloat(max(1, count)) * row + CGFloat(max(0, count - 1)) * rowGap
            return height + 2 * cardPadding + row + titleGap + readings
        }
    }

    public static func fixedHeight(resets: Int) -> CGFloat {
        let summary = CGFloat(max(1, resets)) * resetRow + CGFloat(max(0, resets - 1)) * resetGap
        return header + dateHeader + calendar + divider + summary + inset
    }

    public static func availableHeight(limit: CGFloat, resets: Int) -> CGFloat {
        max(row, limit - fixedHeight(resets: resets))
    }
}
