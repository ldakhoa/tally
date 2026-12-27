import Foundation

/// User-selectable AI engine powering Ask Tally, bank alert parsing, and Siri natural-language logging.
public enum AIProvider: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case auto
    case appleIntelligence = "apple"
    case claude
    case openAI = "openai"

    public var id: String { rawValue }

    public func title(in language: AppLanguage) -> String {
        switch self {
        case .auto:
            return L10n.text(language, en: "Auto (Recommended)", vi: "Tự động (Khuyên dùng)", zh: "自动（推荐）")
        case .appleIntelligence:
            return L10n.text(language, en: "Apple Intelligence", vi: "Apple Intelligence", zh: "Apple 智能")
        case .claude:
            return "Claude (Anthropic)"
        case .openAI:
            return "GPT (OpenAI)"
        }
    }

    public func shortTitle(in language: AppLanguage) -> String {
        switch self {
        case .auto:
            return L10n.text(language, en: "Auto", vi: "Tự động", zh: "自动")
        case .appleIntelligence:
            return L10n.text(language, en: "Apple Intelligence", vi: "Apple Intelligence", zh: "Apple 智能")
        case .claude:
            return "Claude"
        case .openAI:
            return "GPT"
        }
    }

    public func summary(in language: AppLanguage) -> String {
        switch self {
        case .auto:
            return L10n.text(
                language,
                en: "Uses on-device Apple Intelligence for fast Siri & alert parsing, and Claude or GPT for deep chat when configured.",
                vi: "Dùng Apple Intelligence trên máy cho Siri & đọc thông báo nhanh, và Claude hoặc GPT cho chat chuyên sâu nếu có API key.",
                zh: "Siri 与通知解析优先使用本地 Apple 智能，配置密钥后深度对话使用 Claude 或 GPT。"
            )
        case .appleIntelligence:
            return L10n.text(
                language,
                en: "100% on-device, free, private, and works offline. Requires Apple Intelligence enabled on iOS.",
                vi: "Chạy hoàn toàn trên máy, miễn phí, riêng tư và offline. Cần bật Apple Intelligence trên iOS.",
                zh: "100% 本地运行，免费、隐私且支持离线。需要在 iOS 上开启 Apple 智能。"
            )
        case .claude:
            return L10n.text(
                language,
                en: "Uses Anthropic Claude API for all chat, Siri, and parsing. Best for complex multi-item analysis.",
                vi: "Dùng Anthropic Claude API cho mọi tác vụ chat, Siri và phân tích. Tốt nhất cho phân tích sâu.",
                zh: "全部对话、Siri 与解析均使用 Anthropic Claude API，适合复杂分析。"
            )
        case .openAI:
            return L10n.text(
                language,
                en: "Uses the OpenAI API for all chat, Siri, and parsing, with GPT-6.2 Sol or GPT-6.3 Astra.",
                vi: "Dùng OpenAI API cho mọi tác vụ chat, Siri và phân tích, với GPT-6.2 Sol hoặc GPT-6.3 Astra.",
                zh: "全部对话、Siri 与解析均使用 OpenAI API，可选 GPT-6.2 Sol 或 GPT-6.3 Astra。"
            )
        }
    }
}

/// Purpose of an AI request so `.auto` mode can pick the optimal backend.
public enum AIRequestPurpose: Hashable, Sendable {
    case parsing
    case siri
    case assistantChat
}

/// Concrete backend selected at runtime.
public enum ResolvedAIBackend: String, Hashable, Sendable {
    case appleIntelligence
    case claude
    case openAI
}

extension AIProvider {
    /// The backend for a request given what is set up on this device, or `nil` when nothing the
    /// user chose is ready. Auto prefers on-device parsing and cloud chat, Claude before GPT.
    public func backend(
        for purpose: AIRequestPurpose,
        appleReady: Bool,
        claudeReady: Bool,
        openAIReady: Bool
    ) -> ResolvedAIBackend? {
        let apple: ResolvedAIBackend? = appleReady ? .appleIntelligence : nil
        let claude: ResolvedAIBackend? = claudeReady ? .claude : nil
        let openAI: ResolvedAIBackend? = openAIReady ? .openAI : nil
        switch self {
        case .appleIntelligence: return apple
        case .claude: return claude
        case .openAI: return openAI
        case .auto:
            switch purpose {
            case .parsing, .siri: return apple ?? claude ?? openAI
            case .assistantChat: return claude ?? openAI ?? apple
            }
        }
    }
}
