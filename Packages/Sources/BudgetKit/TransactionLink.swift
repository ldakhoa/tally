import Foundation
import TallyCore

public enum TransactionLink {
    /// External links supply editable drafts. Parsing stays on-device and never writes a record.
    public static func draft(from url: URL, currency: CurrencyCode) -> ParsedTransactionDraft? {
        guard url.absoluteString.utf8.count <= 8_192,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "tally", components.host?.lowercased() == "log",
              components.path.isEmpty, components.user == nil, components.password == nil,
              components.port == nil, components.fragment == nil else { return nil }

        var fields: [String: String] = [:]
        for item in components.queryItems ?? [] {
            let key = item.name.lowercased()
            guard let value = item.value, fields.updateValue(value, forKey: key) == nil else { return nil }
        }

        if let amount = fields["amount"] {
            guard let parsed = ApplePayInputParser.parseFormattedAmount(
                amount, explicitCurrency: fields["currency"], defaultCurrency: currency
            ), validAmount(parsed.amountMajor) else { return nil }
            let name = String((fields["merchant"] ?? fields["name"] ?? "").prefix(120))
            let type = fields["type"].flatMap(TransactionType.init(rawValue:)) ?? .expense
            let category = fields["category"].flatMap(CategoryID.init(rawValue:)).flatMap {
                $0.transactionType == type ? $0 : nil
            }
            return ParsedTransactionDraft(
                name: name,
                amountMajor: parsed.amountMajor,
                currencyCode: parsed.currencyCode,
                type: type,
                category: category ?? LocalTransactionParser.inferCategory(text: name, type: type),
                note: String((fields["note"] ?? fields["card"] ?? "").prefix(500))
            )
        }

        guard let text = fields["text"],
              var draft = LocalTransactionParser.parse(text, defaultCurrency: currency),
              validAmount(draft.amountMajor) else { return nil }
        draft.name = String(draft.name.prefix(120))
        draft.note = String(draft.note.prefix(500))
        return draft
    }

    private static func validAmount(_ amount: Double) -> Bool {
        amount.isFinite && amount > 0 && amount <= 1_000_000_000_000
    }
}
