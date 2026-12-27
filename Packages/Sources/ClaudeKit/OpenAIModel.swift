import Foundation
import TallyCore

/// GPT models offered in Settings (ids from OpenAI's model docs, checked 2026-12).
public struct OpenAIModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public func blurb(in language: AppLanguage) -> String {
        switch id {
        case Self.astra.id:
            return L10n.text(language,
                en: "OpenAI's flagship. Deepest analysis, costs about 4× more than Sol.",
                vi: "Model mạnh nhất của OpenAI. Phân tích sâu nhất, phí cao hơn Sol khoảng 4 lần.",
                zh: "OpenAI 旗舰模型。分析最深入，费用约为 Sol 的 4 倍。")
        default:
            return L10n.text(language,
                en: "Recommended. Everyday chat, bank alerts, and budget advice.",
                vi: "Khuyên dùng. Hợp để chat hằng ngày, đọc thông báo ngân hàng và tư vấn chi tiêu.",
                zh: "推荐。适合日常对话、银行通知解析和预算建议。")
        }
    }
}

extension OpenAIModel {
    public static let sol = OpenAIModel(id: "gpt-6.2-sol", name: "GPT-6.2 Sol")
    public static let astra = OpenAIModel(id: "gpt-6.3-astra", name: "GPT-6.3 Astra")

    public static let all: [OpenAIModel] = [.sol, .astra]
    public static let `default`: OpenAIModel = .sol

    public static func resolve(id: String?) -> OpenAIModel {
        all.first { $0.id == id } ?? .default
    }
}
