import SwiftUI
import SessionHistoryCore

/// Pick one format for the whole column so previews line up even on undated rows.
enum TimestampStyle: Sendable {
    case full, short, compact

    init(columnWidth: CGFloat) {
        switch columnWidth {
        case 700...: self = .full
        case 600...: self = .short
        default: self = .compact
        }
    }

    var width: CGFloat {
        switch self {
        case .full: 116
        case .short: 86
        case .compact: 68
        }
    }

    func string(for date: Date, timeZone: TimeZone) -> String {
        let format: Date.FormatString
        switch self {
        case .full:
            format = "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)"
        case .short:
            format = "\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)"
        case .compact:
            format = "\(month: .twoDigits)/\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
        }
        return date.formatted(Date.VerbatimFormatStyle(
            format: format, locale: Locale(identifier: "en_US_POSIX"),
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian)
        ))
    }
}

struct MessageTimestamp: View {
    @Environment(\.timeZone) private var timeZone
    let date: Date?
    let style: TimestampStyle

    var body: some View {
        let full = date.map { TimestampStyle.full.string(for: $0, timeZone: timeZone) }
        let label = full.map { "\($0) · \(timeZone.identifier)" } ?? tr("沒有可顯示的時間", "Timestamp unavailable")
        let value = style == .full ? full : date.map { style.string(for: $0, timeZone: timeZone) }
        Text(verbatim: value ?? "—")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(width: style.width, alignment: .leading)
            .help(label)
            .accessibilityLabel(label)
    }
}
