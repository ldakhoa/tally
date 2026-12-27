import BudgetKit
import ClaudeKit
import Persistence
import DesignSystem
import Foundation
import MCPKit
import Observation
import SyncKit
import TallyCore
import ThemeTokens

/// App-wide settings stored in UserDefaults + Keychain (for the Claude and OpenAI API keys).
@MainActor
@Observable
public final class AppSettings {
    public enum ConnectionStatus: Equatable {
        case unchecked
        case checking
        case connected(String)
        case failed(String)
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var checkTasks: [AIVendor: Task<Void, Never>] = [:]

    public var isShowingSettings = false
    public var isShowingAskTally = false
    public var isShowingQuickAdd = false

    public var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    public var currency: CurrencyCode {
        didSet {
            defaults.set(currency.rawValue, forKey: Keys.currency)
            if displayCurrency == currency {
                displayCurrency = nil
            }
        }
    }

    /// Optional per-device display currency (never synced to iCloud). `nil` means display in
    /// the household's canonical `currency`.
    public var displayCurrency: CurrencyCode? {
        didSet {
            let normalized = (displayCurrency == currency) ? nil : displayCurrency
            if normalized != displayCurrency {
                displayCurrency = normalized
                return
            }
            if let normalized {
                defaults.set(normalized.rawValue, forKey: Keys.displayCurrency)
            } else {
                defaults.removeObject(forKey: Keys.displayCurrency)
            }
        }
    }

    public var effectiveDisplayCurrency: CurrencyCode {
        displayCurrency ?? currency
    }

    public var isConvertingDisplay: Bool {
        displayCurrency != nil && displayCurrency != currency
    }

    public private(set) var householdCurrencyUpdatedAt: Date? {
        didSet {
            if let householdCurrencyUpdatedAt {
                defaults.set(householdCurrencyUpdatedAt, forKey: Keys.householdCurrencyUpdatedAt)
            } else {
                defaults.removeObject(forKey: Keys.householdCurrencyUpdatedAt)
            }
        }
    }

    /// Returns the synced household currency record only once explicitly chosen or received, so a
    /// fresh unmodified device never overwrites a household's currency via CloudKit LWW.
    public var householdSettingsRecord: HouseholdSettingsRecord? {
        householdCurrencyUpdatedAt.map { HouseholdSettingsRecord(currency: currency, updatedAt: $0) }
    }

    @ObservationIgnored public var onHouseholdCurrencyChanged: ((HouseholdSettingsRecord) -> Void)?

    public var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Keys.theme)
            ThemeRuntime.shared.update(theme: theme, appearance: appearance)
        }
    }

    public var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            ThemeRuntime.shared.update(theme: theme, appearance: appearance)
        }
    }

    public var aiProvider: AIProvider {
        didSet { defaults.set(aiProvider.rawValue, forKey: Keys.aiProvider) }
    }

    public var allowsAnthropicDataSharing: Bool {
        didSet { defaults.set(allowsAnthropicDataSharing, forKey: Keys.allowsAnthropicDataSharing) }
    }

    public var modelID: String {
        didSet {
            defaults.set(modelID, forKey: Keys.modelID)
            connectionStatus = .unchecked
        }
    }

    public var allowsOpenAIDataSharing: Bool {
        didSet { defaults.set(allowsOpenAIDataSharing, forKey: Keys.allowsOpenAIDataSharing) }
    }

    public var openAIModelID: String {
        didSet {
            defaults.set(openAIModelID, forKey: Keys.openAIModelID)
            openAIConnectionStatus = .unchecked
        }
    }

    public var autoParseWithAI: Bool {
        didSet { defaults.set(autoParseWithAI, forKey: Keys.autoParseWithAI) }
    }

    public var flagAutoCapturedForReview: Bool {
        didSet { defaults.set(flagAutoCapturedForReview, forKey: Keys.flagAutoCaptured) }
    }

    public var syncsWithICloud: Bool {
        didSet { defaults.set(syncsWithICloud, forKey: Keys.syncsWithICloud) }
    }

    /// Salary privacy (per device): owns the hidden state and the optional Face ID requirement.
    /// Change it through the gate (`hide()`, `reveal`, `toggle`, `setRequiresAuthentication`).
    public let salaryGate: SalaryVisibilityGate

    /// The effective state every screen and the assistant read: `true` while salary and the
    /// figures that include it are masked (see `BudgetKit.SalaryPrivacy`).
    public var hideSalary: Bool { salaryGate.isHidden }

    /// `true` when revealing salary needs owner authentication.
    public var requiresAuthToShowSalary: Bool { salaryGate.requiresAuthentication }

    /// The eye control: hides salary, or reveals it (after Face ID / passcode when required).
    public func toggleSalaryVisibility() async {
        await salaryGate.toggle(reason: SalaryAuthPrompt.reveal(in: language))
    }

    public var soundEffectsEnabled: Bool {
        didSet {
            defaults.set(soundEffectsEnabled, forKey: Keys.soundEffectsEnabled)
            CozySounds.setEnabled(soundEffectsEnabled)
        }
    }

    /// This device's household profile so transactions tag who logged them (e.g. Me vs Wife).
    public var myMemberID: String {
        didSet { defaults.set(myMemberID, forKey: Keys.myMemberID) }
    }

    public var myDisplayName: String {
        didSet { defaults.set(myDisplayName, forKey: Keys.myDisplayName) }
    }

    public var partnerDisplayName: String {
        didSet { defaults.set(partnerDisplayName, forKey: Keys.partnerDisplayName) }
    }

    /// CloudKit role: `.privateOwner` or `.sharedParticipant(zoneName:ownerName:)`.
    public var cloudZoneRole: CloudZoneRole {
        didSet {
            if let data = try? JSONEncoder().encode(cloudZoneRole) {
                defaults.set(data, forKey: Keys.cloudZoneRole)
            }
        }
    }

    var cloudLedgerAccount: String? {
        get { defaults.string(forKey: Keys.cloudLedgerAccount) }
        set { defaults.set(newValue, forKey: Keys.cloudLedgerAccount) }
    }

    var originalLedgerScope: String? {
        get { defaults.string(forKey: Keys.originalLedgerScope) }
        set { defaults.set(newValue, forKey: Keys.originalLedgerScope) }
    }

    func selectLedgerCurrency(from previousID: String, to nextID: String) {
        guard previousID != nextID else { return }
        defaults.set(currency.rawValue, forKey: "tally.ledger.currency.\(previousID)")
        defaults.set(householdCurrencyUpdatedAt, forKey: "tally.ledger.currencyUpdatedAt.\(previousID)")
        currency = defaults.string(forKey: "tally.ledger.currency.\(nextID)").flatMap(CurrencyCode.init(rawValue:)) ?? .sgd
        householdCurrencyUpdatedAt = defaults.object(forKey: "tally.ledger.currencyUpdatedAt.\(nextID)") as? Date
    }

    public var emailInboxURL: String {
        didSet { defaults.set(emailInboxURL, forKey: Keys.emailInboxURL) }
    }

    /// The local MCP server (Mac only) that lets assistants such as Claude Code or Codex read
    /// this household's data. Off until the user turns it on.
    public var mcpServerEnabled: Bool {
        didSet { defaults.set(mcpServerEnabled, forKey: Keys.mcpServerEnabled) }
    }

    /// `true` when MCP clients may also add, change and delete records. Off by default.
    public var mcpAllowsChanges: Bool {
        didSet { defaults.set(mcpAllowsChanges, forKey: Keys.mcpAllowsChanges) }
    }

    /// Loopback TCP port of the MCP server.
    public var mcpPort: Int {
        didSet { defaults.set(mcpPort, forKey: Keys.mcpPort) }
    }

    public static let defaultMCPPort = 47_821
    public static let mcpPortRange = 1_024...65_535

    /// Always-on remote Cloud MCP server (`tools/mcp-server` on Cloudflare Workers).
    public var cloudMCPEnabled: Bool {
        didSet { defaults.set(cloudMCPEnabled, forKey: Keys.cloudMCPEnabled) }
    }

    public var cloudMCPURL: String {
        didSet { defaults.set(cloudMCPURL, forKey: Keys.cloudMCPURL) }
    }

    public var mcpRepoPath: String {
        didSet { defaults.set(mcpRepoPath, forKey: Keys.mcpRepoPath) }
    }

    public private(set) var hasCloudMCPCredentials = false
    @ObservationIgnored var testHasCloudMCPCredentialsOverride: Bool?
    public var isCloudMCPConfigured: Bool {
        !cloudMCPURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (testHasCloudMCPCredentialsOverride ?? hasCloudMCPCredentials)
    }

    var canSyncCloudMCP: Bool {
        isCloudMCPConfigured && (testHasCloudMCPCredentialsOverride != nil ||
            (defaults.string(forKey: Keys.cloudMCPApprovedLedger) == AppStore.activeLedgerID &&
             defaults.string(forKey: Keys.cloudMCPApprovedURL) == cloudMCPURL))
    }

    public var cloudMCPNeedsApproval: Bool { isCloudMCPConfigured && !canSyncCloudMCP }

    public private(set) var hasEmailInboxSecret = false
    public var isEmailInboxConfigured: Bool {
        !emailInboxURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && hasEmailInboxSecret &&
            defaults.string(forKey: Keys.emailInboxApprovedLedger) == AppStore.activeLedgerID
    }

    public private(set) var shortcutICloudLinks: [String: String]
    public private(set) var completedShortcutGuides: Set<String>

    public private(set) var hasAPIKey = false
    public private(set) var apiKeyIsShared = false
    public private(set) var apiKeyHint: String?
    public private(set) var workspaceID = ""
    public private(set) var connectionStatus: ConnectionStatus = .unchecked

    public private(set) var hasOpenAIKey = false
    public private(set) var openAIKeyIsShared = false
    public private(set) var openAIKeyHint: String?
    public private(set) var openAIConnectionStatus: ConnectionStatus = .unchecked

    public var openAIModel: OpenAIModel { OpenAIModel.resolve(id: openAIModelID) }
    public var model: ClaudeModel { ClaudeModel.resolve(id: modelID) }
    public var appleIntelligenceStatus: AppleIntelligenceStatus { AppleIntelligenceStatus.current() }
    public var isAppleIntelligenceAvailable: Bool { appleIntelligenceStatus.isAvailable }

    private var isClaudeReady: Bool { allowsAnthropicDataSharing && hasAPIKey }
    private var isOpenAIReady: Bool { allowsOpenAIDataSharing && hasOpenAIKey }

    public var isAIReady: Bool { resolvedBackend(for: .assistantChat) != nil }

    public func resolvedBackend(for purpose: AIRequestPurpose = .assistantChat) -> ResolvedAIBackend? {
        aiProvider.backend(
            for: purpose,
            appleReady: isAppleIntelligenceAvailable,
            claudeReady: isClaudeReady,
            openAIReady: isOpenAIReady
        )
    }

    /// Name of the model answering through `backend`, as shown in the chat header.
    public func modelName(for backend: ResolvedAIBackend) -> String {
        switch backend {
        case .appleIntelligence: return L10n.text(language, en: "Apple Intelligence", vi: "Apple Intelligence", zh: "Apple 智能")
        case .claude: return model.name
        case .openAI: return openAIModel.name
        }
    }

    public func activeProviderSummary(in lang: AppLanguage) -> String {
        switch aiProvider {
        case .appleIntelligence:
            return isAppleIntelligenceAvailable
                ? L10n.text(lang, en: "Apple Intelligence (On-Device)", vi: "Apple Intelligence (Trên máy)", zh: "Apple 智能（本地）")
                : appleIntelligenceStatus.headline(in: lang)
        case .claude:
            return hasAPIKey
                ? model.name
                : L10n.text(lang, en: "Claude · Not set up", vi: "Claude · Chưa thiết lập", zh: "Claude · 未配置")
        case .openAI:
            return hasOpenAIKey
                ? openAIModel.name
                : L10n.text(lang, en: "GPT · Not set up", vi: "GPT · Chưa thiết lập", zh: "GPT · 未配置")
        case .auto:
            // Same order as `resolvedBackend`: Claude first, then GPT.
            let usesOpenAI = isOpenAIReady && !isClaudeReady
            let cloudName = usesOpenAI ? "GPT" : "Claude"
            let cloudModel = usesOpenAI ? openAIModel.name : model.name
            let hasCloudKey = usesOpenAI || hasAPIKey
            if isAppleIntelligenceAvailable && hasCloudKey {
                return L10n.text(lang, en: "Auto · Apple + \(cloudName)", vi: "Tự động · Apple + \(cloudName)", zh: "自动 · Apple + \(cloudName)")
            } else if isAppleIntelligenceAvailable {
                return L10n.text(lang, en: "Auto · Apple Intelligence", vi: "Tự động · Apple Intelligence", zh: "自动 · Apple 智能")
            } else if hasCloudKey {
                return L10n.text(lang, en: "Auto · \(cloudModel)", vi: "Tự động · \(cloudModel)", zh: "自动 · \(cloudModel)")
            } else {
                return L10n.text(lang, en: "Not set up", vi: "Chưa thiết lập", zh: "未配置")
            }
        }
    }

    public var currentMember: HouseholdMember {
        let name = myDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = L10n.text(language, en: "Me", vi: "Mình", zh: "我")
        return HouseholdMember(id: myMemberID, name: name.isEmpty ? fallback : name)
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedLang = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        let storedCurr = defaults.string(forKey: Keys.currency).flatMap(CurrencyCode.init(rawValue:)) ?? .sgd
        let rawDisplayCurr = defaults.string(forKey: Keys.displayCurrency).flatMap(CurrencyCode.init(rawValue:))
        let storedDisplayCurr = (rawDisplayCurr == storedCurr) ? nil : rawDisplayCurr
        let storedCurrencyUpdatedAt = defaults.object(forKey: Keys.householdCurrencyUpdatedAt) as? Date
        let storedTheme = AppTheme(storedName: defaults.string(forKey: Keys.theme))
        let storedAppearance = AppAppearance(storedName: defaults.string(forKey: Keys.appearance))
        let storedProvider = defaults.string(forKey: Keys.aiProvider).flatMap(AIProvider.init(rawValue:)) ?? .auto
        let storedModel = defaults.string(forKey: Keys.modelID) ?? ClaudeModel.default.id
        let storedAutoAI = defaults.object(forKey: Keys.autoParseWithAI) as? Bool ?? true
        let storedFlagReview = defaults.object(forKey: Keys.flagAutoCaptured) as? Bool ?? true
        let storedSync = defaults.bool(forKey: Keys.syncsWithICloud)
        let storedSounds = defaults.object(forKey: Keys.soundEffectsEnabled) as? Bool ?? true
        let storedMemberID = defaults.string(forKey: Keys.myMemberID) ?? UUID().uuidString
        let storedName = defaults.string(forKey: Keys.myDisplayName) ?? ""
        let storedPartner = defaults.string(forKey: Keys.partnerDisplayName) ?? ""
        let storedRole: CloudZoneRole = {
            guard let data = defaults.data(forKey: Keys.cloudZoneRole),
                  let role = try? JSONDecoder().decode(CloudZoneRole.self, from: data)
            else { return .privateOwner }
            return role
        }()

        if defaults.string(forKey: Keys.myMemberID) == nil {
            defaults.set(storedMemberID, forKey: Keys.myMemberID)
        }

        self.language = storedLang
        self.currency = storedCurr
        self.displayCurrency = storedDisplayCurr
        self.householdCurrencyUpdatedAt = storedCurrencyUpdatedAt
        self.theme = storedTheme
        self.appearance = storedAppearance
        self.aiProvider = storedProvider
        self.allowsAnthropicDataSharing = defaults.bool(forKey: Keys.allowsAnthropicDataSharing)
        self.modelID = storedModel
        self.allowsOpenAIDataSharing = defaults.bool(forKey: Keys.allowsOpenAIDataSharing)
        self.openAIModelID = defaults.string(forKey: Keys.openAIModelID) ?? OpenAIModel.default.id
        self.autoParseWithAI = storedAutoAI
        self.flagAutoCapturedForReview = storedFlagReview
        self.syncsWithICloud = storedSync
        self.soundEffectsEnabled = storedSounds
        self.salaryGate = SalaryVisibilityGate(defaults: defaults)
        self.myMemberID = storedMemberID
        self.myDisplayName = storedName
        self.partnerDisplayName = storedPartner
        self.cloudZoneRole = storedRole
        self.emailInboxURL = defaults.string(forKey: Keys.emailInboxURL) ?? ""
        self.mcpServerEnabled = defaults.bool(forKey: Keys.mcpServerEnabled)
        self.mcpAllowsChanges = defaults.bool(forKey: Keys.mcpAllowsChanges)
        let storedPort = defaults.integer(forKey: Keys.mcpPort)
        self.mcpPort = Self.mcpPortRange.contains(storedPort) ? storedPort : Self.defaultMCPPort
        self.cloudMCPEnabled = defaults.object(forKey: Keys.cloudMCPEnabled) as? Bool ?? true
        self.cloudMCPURL = defaults.string(forKey: Keys.cloudMCPURL) ?? ""
        self.mcpRepoPath = defaults.string(forKey: Keys.mcpRepoPath) ?? ""
        self.shortcutICloudLinks = defaults.dictionary(forKey: Keys.shortcutICloudLinks) as? [String: String] ?? [:]
        self.completedShortcutGuides = Set(defaults.stringArray(forKey: Keys.completedShortcutGuides) ?? [])

        CozySounds.setEnabled(storedSounds)
        ThemeRuntime.shared.update(theme: storedTheme, appearance: storedAppearance)
        refreshKeychain()
    }

    public func refreshKeychain() {
        hasEmailInboxSecret = KeychainStore.hasEmailInboxSecret()
        if let cloudCreds = KeychainStore.readCloudMCPCredentials() {
            hasCloudMCPCredentials = true
            let normalized = MCPSetupLink.normalizeWorkerURL(cloudCreds.url)?.absoluteString ?? cloudCreds.url
            if !normalized.isEmpty && cloudMCPURL != normalized {
                cloudMCPURL = normalized
            }
            if defaults.object(forKey: Keys.cloudMCPEnabled) == nil {
                cloudMCPEnabled = true
            }
        } else {
            hasCloudMCPCredentials = false
        }
        if let saved = KeychainStore.saved() {
            hasAPIKey = true
            apiKeyIsShared = saved.kind == .shared
            apiKeyHint = saved.details.hint
            workspaceID = saved.details.workspaceID ?? ""
        } else {
            hasAPIKey = false
            apiKeyIsShared = false
            apiKeyHint = nil
            workspaceID = defaults.string(forKey: Keys.workspaceID) ?? ""
        }
        let openAIKey = KeychainStore.saved(.openAI)
        hasOpenAIKey = openAIKey != nil
        openAIKeyIsShared = openAIKey?.kind == .shared
        openAIKeyHint = openAIKey?.details.hint
    }

    @discardableResult
    public func setAPIKey(_ rawKey: String) -> Bool {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        connectionStatus = .unchecked
        if trimmed.isEmpty {
            KeychainStore.deleteAPIKey()
            refreshKeychain()
            return true
        }
        let ok = KeychainStore.saveAPIKey(trimmed, workspaceID: workspaceID)
        refreshKeychain()
        return ok
    }

    /// Saves the OpenAI key to the Keychain, or removes it when `rawKey` is empty.
    @discardableResult
    public func setOpenAIKey(_ rawKey: String) -> Bool {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        openAIConnectionStatus = .unchecked
        var ok = true
        if trimmed.isEmpty {
            KeychainStore.deleteAPIKey(.openAI)
        } else {
            ok = KeychainStore.saveAPIKey(trimmed, vendor: .openAI)
        }
        refreshKeychain()
        return ok
    }

    @discardableResult
    public func setWorkspaceID(_ rawID: String) -> Bool {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(trimmed, forKey: Keys.workspaceID)
        workspaceID = trimmed
        connectionStatus = .unchecked
        if hasAPIKey {
            let ok = KeychainStore.setWorkspaceID(trimmed)
            refreshKeychain()
            return ok
        }
        return true
    }

    public func makeClaudeClient() -> (any AIClient)? {
        guard allowsAnthropicDataSharing else { return nil }
        return claudeClientForConnectionCheck()
    }

    private func claudeClientForConnectionCheck() -> (any AIClient)? {
        guard let creds = KeychainStore.readAPIKeyForRequest() else { return nil }
        return ClaudeClient(
            apiKey: creds.key,
            workspaceID: creds.workspaceID ?? (workspaceID.isEmpty ? nil : workspaceID),
            model: model
        )
    }

    public func makeOpenAIClient() -> (any AIClient)? {
        guard allowsOpenAIDataSharing else { return nil }
        return openAIClientForConnectionCheck()
    }

    private func openAIClientForConnectionCheck() -> (any AIClient)? {
        guard let creds = KeychainStore.readAPIKeyForRequest(.openAI) else { return nil }
        return OpenAIClient(apiKey: creds.key, model: openAIModel)
    }

    /// Cloud assistant that takes over when Apple Intelligence returns nothing. GPT steps in only
    /// in Auto; choosing Apple Intelligence never sends data to OpenAI.
    func makeCloudFallbackClient() -> (client: any AIClient, vendor: AIVendor)? {
        if let claude = makeClaudeClient() { return (claude, .anthropic) }
        if aiProvider == .auto, let openAI = makeOpenAIClient() { return (openAI, .openAI) }
        return nil
    }

    public func makeAIClient(for purpose: AIRequestPurpose = .parsing) -> (any AIClient)? {
        guard let backend = resolvedBackend(for: purpose) else { return nil }
        switch backend {
        case .appleIntelligence:
            return makeOnDeviceParsingClient()
        case .claude:
            return makeClaudeClient()
        case .openAI:
            return makeOpenAIClient()
        }
    }

    public func makeOnDeviceParsingClient() -> (any AIClient)? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), isAppleIntelligenceAvailable {
            return AppleFoundationModelsClient()
        }
        #endif
        return nil
    }

    public func checkConnection(_ vendor: AIVendor = .anthropic) {
        checkTasks[vendor]?.cancel()
        let client = vendor == .openAI ? openAIClientForConnectionCheck() : claudeClientForConnectionCheck()
        guard let client else {
            setConnectionStatus(.failed(ClaudeError.missingAPIKey.localizedMessage(in: language, vendor: vendor)), for: vendor)
            return
        }
        setConnectionStatus(.checking, for: vendor)
        let lang = language
        checkTasks[vendor] = Task {
            do {
                let outcome = try await ConnectionCheck.run(client, vendor: vendor)
                switch outcome {
                case .connected(let answeredModel):
                    let text = L10n.text(
                        lang,
                        en: "Connected\(answeredModel.map { " (\($0))" } ?? "").",
                        vi: "Đã kết nối\(answeredModel.map { " (\($0))" } ?? "").",
                        zh: "已连接\(answeredModel.map { "（\($0)）" } ?? "")。"
                    )
                    self.setConnectionStatus(.connected(text), for: vendor)
                case .failed(let message):
                    self.setConnectionStatus(.failed(message), for: vendor)
                }
            } catch is CancellationError {
                return
            } catch {
                self.setConnectionStatus(.failed(error.localizedDescription), for: vendor)
            }
        }
    }

    private func setConnectionStatus(_ status: ConnectionStatus, for vendor: AIVendor) {
        switch vendor {
        case .anthropic: connectionStatus = status
        case .openAI: openAIConnectionStatus = status
        }
    }

    @discardableResult
    public func saveEmailInbox(url: String, secret: String) -> Bool {
        guard let normalized = try? EmailInboxClient.normalizeURL(url).absoluteString else { return false }
        let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSecret.isEmpty {
            guard KeychainStore.saveEmailInboxSecret(trimmedSecret) else { return false }
        } else {
            guard (try? EmailInboxClient.normalizeURL(emailInboxURL).absoluteString) == normalized,
                  KeychainStore.hasEmailInboxSecret() else { return false }
        }
        defaults.set(AppStore.activeLedgerID, forKey: Keys.emailInboxApprovedLedger)
        emailInboxURL = normalized
        refreshKeychain()
        return hasEmailInboxSecret
    }

    public func disconnectEmailInbox() {
        defaults.removeObject(forKey: Keys.emailInboxApprovedLedger)
        emailInboxURL = ""
        KeychainStore.deleteEmailInboxSecret()
        refreshKeychain()
    }

    @discardableResult
    public func saveCloudMCP(url: String, syncSecret: String, accessToken: String, enable: Bool = true) -> Bool {
        guard let normalized = MCPSetupLink.normalizeWorkerURL(url)?.absoluteString else { return false }
        let trimmedSync = syncSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSync.isEmpty, trimmedSync.hasPrefix("tld_") || !trimmedToken.isEmpty else { return false }
        guard KeychainStore.saveCloudMCPCredentials(
            KeychainStore.CloudMCPCredentials(url: normalized, syncSecret: trimmedSync, accessToken: trimmedToken)
        ) else { return false }
        defaults.set(AppStore.activeLedgerID, forKey: Keys.cloudMCPApprovedLedger)
        defaults.set(normalized, forKey: Keys.cloudMCPApprovedURL)
        cloudMCPURL = normalized
        cloudMCPEnabled = enable
        refreshKeychain()
        return true
    }

    public func disconnectCloudMCP() {
        defaults.removeObject(forKey: Keys.cloudMCPApprovedLedger)
        defaults.removeObject(forKey: Keys.cloudMCPApprovedURL)
        cloudMCPURL = ""
        cloudMCPEnabled = false
        if KeychainStore.readCloudMCPCredentials()?.isPairedDevice == true {
            KeychainStore.deleteCloudMCPLocalCredentials()
        } else {
            KeychainStore.deleteCloudMCPCredentials()
        }
        refreshKeychain()
    }

    // MARK: - Apple Shortcuts (1-Tap iCloud Links & Setup Progress)

    public func shortcutICloudURL(for template: ShortcutTemplateID) -> URL? {
        guard let raw = shortcutICloudLinks[template.rawValue] else { return nil }
        return ShortcutICloudLink.normalizedURL(from: raw)
    }

    public func shortcutICloudLinkString(for template: ShortcutTemplateID) -> String {
        shortcutICloudURL(for: template)?.absoluteString ?? ""
    }

    @discardableResult
    public func setShortcutICloudLink(_ raw: String, for template: ShortcutTemplateID) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = shortcutICloudLinks
        if trimmed.isEmpty {
            updated.removeValue(forKey: template.rawValue)
            shortcutICloudLinks = updated
            defaults.set(updated, forKey: Keys.shortcutICloudLinks)
            return true
        }
        guard let normalized = ShortcutICloudLink.normalizedURL(from: trimmed) else {
            return false
        }
        updated[template.rawValue] = normalized.absoluteString
        shortcutICloudLinks = updated
        defaults.set(updated, forKey: Keys.shortcutICloudLinks)
        return true
    }

    public func isShortcutGuideCompleted(_ guide: ShortcutGuideKind) -> Bool {
        completedShortcutGuides.contains(guide.rawValue)
    }

    public func setShortcutGuideCompleted(_ completed: Bool, for guide: ShortcutGuideKind) {
        var updated = completedShortcutGuides
        if completed {
            updated.insert(guide.rawValue)
        } else {
            updated.remove(guide.rawValue)
        }
        completedShortcutGuides = updated
        defaults.set(Array(updated).sorted(), forKey: Keys.completedShortcutGuides)
    }

    // MARK: - Household & Display Currency

    public func setHouseholdCurrency(_ newCurrency: CurrencyCode, updatedAt: Date = Date(), notifyCloud: Bool = true) {
        let stamp = householdCurrencyUpdatedAt.map { updatedAt > $0 ? updatedAt : $0.addingTimeInterval(0.001) } ?? updatedAt
        currency = newCurrency
        householdCurrencyUpdatedAt = stamp
        if displayCurrency == newCurrency {
            displayCurrency = nil
        }
        if notifyCloud {
            onHouseholdCurrencyChanged?(HouseholdSettingsRecord(currency: newCurrency, updatedAt: stamp))
        }
    }

    public func applyRemoteHouseholdSettings(_ incoming: HouseholdSettingsRecord) {
        let merged = SyncMerge.mergeHouseholdSettings(local: householdSettingsRecord, remote: incoming)
        guard merged != householdSettingsRecord else { return }
        currency = merged.currency
        householdCurrencyUpdatedAt = merged.updatedAt
        if displayCurrency == merged.currency {
            displayCurrency = nil
        }
    }

    public func displayMinor(_ ledgerMinor: Int64, rates: ExchangeRateTable? = nil) -> Int64 {
        guard isConvertingDisplay, let display = displayCurrency else { return ledgerMinor }
        let activeRates = rates ?? ExchangeRateService.shared.table
        return activeRates.convertMinor(ledgerMinor, from: currency, to: display)
    }

    public func displayMajor(_ ledgerMinor: Int64, rates: ExchangeRateTable? = nil) -> Double {
        let target = effectiveDisplayCurrency
        return target.toMajor(displayMinor(ledgerMinor, rates: rates))
    }

    public func formatMoney(
        minor ledgerMinor: Int64,
        compact: Bool = false,
        signed: Bool = false,
        rates: ExchangeRateTable? = nil
    ) -> String {
        let target = effectiveDisplayCurrency
        let shownMinor = displayMinor(ledgerMinor, rates: rates)
        return MoneyFormat.format(
            minor: shownMinor,
            currency: target,
            language: language,
            compact: compact,
            signed: signed
        )
    }

    public func displayDailyTotals(
        _ totals: [String: DailyCalendarTotal],
        rates: ExchangeRateTable? = nil
    ) -> [String: DailyCalendarTotal] {
        guard isConvertingDisplay, let display = displayCurrency else { return totals }
        let activeRates = rates ?? ExchangeRateService.shared.table
        return totals.mapValues { total in
            DailyCalendarTotal(
                dayKey: total.dayKey,
                spendingMinor: activeRates.convertMinor(total.spendingMinor, from: currency, to: display),
                incomeMinor: activeRates.convertMinor(total.incomeMinor, from: currency, to: display),
                count: total.count,
                includesSalary: total.includesSalary
            )
        }
    }

    private enum Keys {
        static let language = "tally.language"
        static let currency = "tally.currency"
        static let displayCurrency = "tally.displayCurrency"
        static let householdCurrencyUpdatedAt = "tally.currency.updatedAt"
        static let theme = "tally.theme"
        static let appearance = "tally.appearance"
        static let aiProvider = "tally.ai.provider"
        static let allowsAnthropicDataSharing = "tally.ai.anthropicDataSharingApproved"
        static let allowsOpenAIDataSharing = "tally.ai.openAIDataSharingApproved"
        static let openAIModelID = "tally.openai.model"
        static let modelID = "tally.claude.model"
        static let workspaceID = "tally.claude.workspace"
        static let autoParseWithAI = "tally.ai.autoParse"
        static let flagAutoCaptured = "tally.capture.flagReview"
        static let syncsWithICloud = "tally.icloud.scopedSyncEnabled"
        static let cloudLedgerAccount = "tally.icloud.ledgerAccount"
        static let originalLedgerScope = "tally.icloud.originalLedgerScope"
        static let soundEffectsEnabled = "tally.soundEffects"
        static let myMemberID = "tally.member.id"
        static let myDisplayName = "tally.member.name"
        static let partnerDisplayName = "tally.partner.name"
        static let cloudZoneRole = "tally.icloud.zoneRole"
        static let emailInboxURL = "tally.emailInbox.url"
        static let emailInboxApprovedLedger = "tally.emailInbox.approvedLedger"
        static let mcpServerEnabled = "tally.mcp.enabled"
        static let mcpAllowsChanges = "tally.mcp.allowsChanges"
        static let mcpPort = "tally.mcp.port"
        static let cloudMCPEnabled = "tally.mcp.cloudEnabled"
        static let cloudMCPURL = "tally.mcp.cloudURL"
        static let cloudMCPApprovedLedger = "tally.mcp.approvedLedger"
        static let cloudMCPApprovedURL = "tally.mcp.approvedURL"
        static let mcpRepoPath = "tally.mcp.repoPath"
        static let shortcutICloudLinks = "tally.shortcuts.icloudLinks"
        static let completedShortcutGuides = "tally.shortcuts.completedGuides"
    }
}
