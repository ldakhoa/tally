import Foundation
import TallyCore

/// Works out the local time of day for auto-captured transactions (bank emails, Apple Pay,
/// SMS/notification Shortcuts) so users never have to enter it by hand.
///
/// Order of preference:
/// 1. An explicit clock time written in the alert text (`14:32`, `2:32 PM`, `14h32`, `08:05:59`).
/// 2. The moment the alert arrived (email `receivedAt`, or the Wallet/Shortcut trigger time),
///    but only when that moment falls on the transaction's own day.
/// 3. `nil` (unknown) — e.g. a back-dated alert with no time in its text.
public enum TransactionTimeResolver {
    public static func minuteOfDay(
        text: String?,
        dayKey: String,
        reference: Date,
        timeZone: TimeZone = .current
    ) -> Int? {
        if let text, let explicit = explicitMinuteOfDay(in: text) {
            return explicit
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day], from: reference)
        let referenceDayKey = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
        guard referenceDayKey == dayKey else { return nil }
        return DateKey.minuteOfDay(from: reference, timeZone: timeZone)
    }

    /// First clock time found in `text`, in minutes after midnight.
    public static func explicitMinuteOfDay(in text: String) -> Int? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = pattern.firstMatch(in: text, range: range),
              let hourRange = Range(match.range(withName: "hour"), in: text),
              let minuteRange = Range(match.range(withName: "minute"), in: text),
              var hour = Int(text[hourRange]),
              let minute = Int(text[minuteRange]),
              (0..<60).contains(minute)
        else { return nil }

        if let meridiemRange = Range(match.range(withName: "meridiem"), in: text) {
            guard (1...12).contains(hour) else { return nil }
            let isPM = text[meridiemRange].lowercased().hasPrefix("p")
            hour = hour % 12 + (isPM ? 12 : 0)
        }
        guard (0..<24).contains(hour) else { return nil }
        return hour * 60 + minute
    }

    // `HH:mm[:ss]` or `HHhmm`, optionally followed by AM/PM. Digits must not be glued to other
    // digits or colons, so amounts (`1,234.56`), dates (`30/11/2026`) and longer runs are ignored.
    private static let pattern: NSRegularExpression = {
        let raw = #"(?<![\d:.,])(?<hour>\d{1,2})(?::|h)(?<minute>\d{2})(?::\d{2})?(?![\d:])(?:\s?(?<meridiem>[AaPp]\.?[Mm]\.?)(?![A-Za-z]))?"#
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: raw)
    }()
}
