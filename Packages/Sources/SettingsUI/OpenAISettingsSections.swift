import AppServices
import ClaudeKit
import DesignSystem
import SwiftUI
import TallyCore

/// The GPT (OpenAI) part of the AI Assistant pane: consent, connection, API key and model.
struct OpenAISettingsSections: View {
    @Environment(AppSettings.self) private var settings

    @State private var keyDraft = ""
    @State private var isReplacing = false
    @State private var confirmingRemoval = false
    @State private var keyError: String?

    var body: some View {
        @Bindable var settings = settings
        let lang = settings.language

        Section {
            Toggle(isOn: $settings.allowsOpenAIDataSharing) {
                Text(L10n.text(lang, en: "Allow OpenAI to process my data", vi: "Cho phép OpenAI xử lý dữ liệu của tôi", zh: "允许 OpenAI 处理我的数据"))
            }
        } footer: {
            formSectionFooter(L10n.text(
                lang,
                en: "When you use GPT, OpenAI receives your messages, attachments, and financial context needed to answer or act. Only enable this if you agree to send this data to OpenAI.",
                vi: "Khi bạn dùng GPT, OpenAI nhận tin nhắn, tệp đính kèm và dữ liệu tài chính cần thiết để trả lời hoặc thực hiện yêu cầu. Chỉ bật nếu bạn đồng ý gửi dữ liệu này.",
                zh: "使用 GPT 时，OpenAI 会接收您的消息、附件，以及回答或执行请求所需的财务信息。请在同意发送这些数据后开启。"
            ))
        }

        Section {
            HStack(alignment: .top, spacing: 12) {
                SettingsIconTile(symbol: statusSymbol, tint: statusTint, size: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(statusHeadline(lang: lang)).font(.appHeading)
                    Text(statusDetail(lang: lang))
                        .font(.appSecondary)
                        .foregroundStyle(isFailed ? Color.negative : Color.textSecondary)
                    if settings.hasOpenAIKey {
                        Button {
                            settings.checkConnection(.openAI)
                        } label: {
                            if settings.openAIConnectionStatus == .checking {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text(L10n.text(lang, en: "Testing…", vi: "Đang kiểm tra…", zh: "测试中…"))
                                }
                            } else {
                                Text(L10n.text(lang, en: "Test connection", vi: "Kiểm tra kết nối", zh: "测试连接"))
                            }
                        }
                        .pillButton()
                        .padding(.top, 4)
                        .disabled(settings.openAIConnectionStatus == .checking)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            formSectionHeader("GPT (OpenAI API)")
        }

        Section {
            if settings.hasOpenAIKey && !isReplacing {
                savedKeyRow(lang: lang)
            } else {
                keyEntry(lang: lang)
            }
        } header: {
            formSectionHeader("OpenAI API key")
        } footer: {
            formSectionFooter(L10n.text(
                lang,
                en: "Stored only in Apple Keychain and sent only to api.openai.com. Never uploaded to CloudKit records.",
                vi: "Chỉ lưu trong Apple Keychain và chỉ gửi tới api.openai.com. Không bao giờ lưu vào CloudKit.",
                zh: "仅保存在 Apple 钥匙串中，且仅发送至 api.openai.com，绝不上传至 CloudKit。"
            ))
        }
        .confirmationDialog(
            L10n.text(lang, en: "Remove OpenAI API key?", vi: "Xoá OpenAI API key?", zh: "移除 OpenAI API 密钥？"),
            isPresented: $confirmingRemoval,
            titleVisibility: .visible
        ) {
            Button(L10n.text(lang, en: "Remove", vi: "Xoá", zh: "移除"), role: .destructive) {
                _ = settings.setOpenAIKey("")
            }
        }

        Section {
            ForEach(OpenAIModel.all) { model in
                Button {
                    settings.openAIModelID = model.id
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.name).font(.appBodyMedium)
                            Text(model.blurb(in: lang)).font(.appCaption).foregroundStyle(Color.textSecondary)
                        }
                        Spacer()
                        if settings.openAIModel == model {
                            CozyUIIcon(.checkmark, size: 16, color: Color.accent)
                        }
                    }
                }
                .buttonStyle(.themedPlain)
            }
        } header: {
            formSectionHeader(L10n.text(lang, en: "GPT Model", vi: "Model GPT", zh: "GPT 模型"))
        }
    }

    private func savedKeyRow(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                SettingsIconTile(symbol: "key.fill", size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("API key").font(.appBodyMedium)
                    HStack(spacing: 6) {
                        if let hint = settings.openAIKeyHint {
                            Text(verbatim: hint).font(.appCaption.monospaced())
                            Text("·")
                        }
                        Text(settings.openAIKeyIsShared ? "iCloud Keychain" : "Keychain")
                    }
                    .font(.appCaption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
            }

            HStack(spacing: 10) {
                Button(L10n.text(lang, en: "Replace", vi: "Đổi", zh: "更换")) {
                    keyDraft = ""
                    isReplacing = true
                }
                .pillButton()

                Button(L10n.text(lang, en: "Remove", vi: "Xoá", zh: "移除"), role: .destructive) {
                    confirmingRemoval = true
                }
                .pillButton()
            }
            .padding(.leading, 46)
        }
        .padding(.vertical, 4)
    }

    private func keyEntry(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SecureField("sk-…", text: $keyDraft)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .tallyField()

            HStack {
                if isReplacing {
                    Button(L10n.text(lang, en: "Cancel", vi: "Huỷ", zh: "取消")) {
                        keyDraft = ""
                        isReplacing = false
                    }
                    .pillButton()
                }
                Spacer()
                Button(L10n.text(lang, en: "Save key", vi: "Lưu key", zh: "保存密钥")) {
                    saveKey()
                }
                .pillButton(prominent: true)
                .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let url = URL(string: "https://platform.openai.com/api-keys") {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        CozyUIIcon(.trendUp, size: 14, color: Color.accent)
                        Text(L10n.text(lang, en: "Create a key in OpenAI Platform", vi: "Tạo API key trên OpenAI Platform", zh: "在 OpenAI Platform 创建密钥"))
                    }
                    .font(.appSecondary)
                }
            }
            if let keyError {
                Text(keyError).font(.appCaption).foregroundStyle(Color.negative)
            }
        }
    }

    private func saveKey() {
        keyError = nil
        if settings.setOpenAIKey(keyDraft) {
            keyDraft = ""
            isReplacing = false
            settings.checkConnection(.openAI)
        } else {
            keyError = L10n.text(settings.language, en: "Could not save key to Keychain.", vi: "Không thể lưu key vào Keychain.", zh: "无法将密钥保存到钥匙串。")
        }
    }

    private var isFailed: Bool {
        if case .failed = settings.openAIConnectionStatus { return true }
        return false
    }

    private var statusSymbol: String {
        guard settings.hasOpenAIKey else { return "exclamationmark" }
        switch settings.openAIConnectionStatus {
        case .connected: return "checkmark"
        case .failed: return "xmark"
        default: return "sparkles"
        }
    }

    private var statusTint: Color? {
        guard settings.hasOpenAIKey else { return .caution }
        switch settings.openAIConnectionStatus {
        case .connected: return .positive
        case .failed: return .negative
        default: return nil
        }
    }

    private func statusHeadline(lang: AppLanguage) -> String {
        guard settings.hasOpenAIKey else {
            return L10n.text(lang, en: "GPT is not set up", vi: "Chưa kết nối GPT", zh: "尚未配置 GPT")
        }
        switch settings.openAIConnectionStatus {
        case .unchecked: return L10n.text(lang, en: "GPT is ready", vi: "GPT đã sẵn sàng", zh: "GPT 已就绪")
        case .checking: return L10n.text(lang, en: "Checking connection…", vi: "Đang kiểm tra kết nối…", zh: "正在检查连接…")
        case .connected: return L10n.text(lang, en: "GPT is connected", vi: "Đã kết nối GPT", zh: "GPT 已连接")
        case .failed: return L10n.text(lang, en: "Connection failed", vi: "Kết nối thất bại", zh: "连接失败")
        }
    }

    private func statusDetail(lang: AppLanguage) -> String {
        guard settings.hasOpenAIKey else {
            return L10n.text(lang, en: "Paste your OpenAI API key below to start.", vi: "Dán OpenAI API key bên dưới để bắt đầu.", zh: "在下方粘贴您的 OpenAI API 密钥即可开始。")
        }
        switch settings.openAIConnectionStatus {
        case .unchecked: return L10n.text(lang, en: "Model: \(settings.openAIModel.name)", vi: "Model: \(settings.openAIModel.name)", zh: "模型：\(settings.openAIModel.name)")
        case .checking: return L10n.text(lang, en: "Sending a short test request.", vi: "Đang gửi yêu cầu kiểm tra ngắn.", zh: "正在发送简短测试请求。")
        case .connected(let msg), .failed(let msg): return msg
        }
    }
}
