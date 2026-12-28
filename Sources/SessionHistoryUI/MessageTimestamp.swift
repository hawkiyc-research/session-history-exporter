import SwiftUI
import SessionHistoryCore

/// Rows and expanded entries always show the local calendar date and minute.
struct MessageTimestamp: View {
    @Environment(\.timeZone) private var timeZone
    let date: Date?

    nonisolated static func string(for date: Date, timeZone: TimeZone) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian)
        ))
    }

    var body: some View {
        let value = date.map { Self.string(for: $0, timeZone: timeZone) }
        let label = value.map { "\($0) · \(timeZone.identifier)" } ?? tr("沒有可顯示的時間", "Timestamp unavailable")
        Group {
            if let value {
                Text(verbatim: value)
            } else {
                // Reserve the same width without displaying an invented date.
                Text(verbatim: "0000-00-00 00:00").hidden()
                    .overlay(alignment: .leading) { Text(verbatim: "—") }
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .fixedSize()
        .help(label)
        .accessibilityLabel(label)
    }
}
