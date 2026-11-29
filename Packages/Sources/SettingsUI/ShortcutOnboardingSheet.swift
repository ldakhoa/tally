import AppServices
import BudgetKit
import DesignSystem
import SwiftUI
import TallyCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Calm, single-focus 2-step setup sheet for Apple Pay, Bank Email, or Bank SMS automations.
struct ShortcutOnboardingSheet: View {
    let initialGuide: ShortcutGuideKind

    @Environment(AppSettings.self) private var settings
    @Environment(BudgetStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var copiedTag: String?

    private var isLiveCaptureActive: Bool {
        store.activeTransactions.contains { $0.source == initialGuide.transactionSource }
    }

    private var isGuideCompleted: Bool {
        settings.isShortcutGuideCompleted(initialGuide)
    }

    var body: some View {
        let lang = settings.language

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    compactHeader(lang: lang)
                    triggerStepCard(lang: lang)
                    actionStepCard(lang: lang)
                    footerNote(lang: lang)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .pageBackground()
            .cozySheetToolbar(title: sheetTitle(lang: lang)) {
                Button(L10n.text(lang, en: "Close", vi: "Đóng", zh: "关闭")) {
                    dismiss()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar(lang: lang)
            }
        }
        .presentationDetents([.large])
        .cozySheetFrame(minWidth: 460, idealWidth: 500, minHeight: 500, idealHeight: 580)
    }

    // MARK: - Header

    private func compactHeader(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CozyPetDuoView(mood: (isLiveCaptureActive || isGuideCompleted) ? .happy : .cozy, petSize: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(headerTitle(lang: lang))
                        .font(.appHeading)
                        .foregroundStyle(Color.textPrimary)
                    Text(L10n.text(
                        lang,
                        en: "One-time setup in Apple Shortcuts (~20 sec)",
                        vi: "Cài đặt một lần trong Phím tắt Apple (~20 giây)",
                        zh: "在 Apple 快捷指令中一次性设置（约 20 秒）"
                    ))
                    .font(.appSecondary)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            #if os(macOS)
            HStack(spacing: 8) {
                CozyUIIcon(.creditCard, size: 14, color: Color.info)
                Text(L10n.text(
                    lang,
                    en: "Set up Wallet & SMS automations on iPhone; entries sync to Mac via iCloud.",
                    vi: "Cài tự động hoá Wallet & SMS trên iPhone; giao dịch tự đồng bộ sang Mac qua iCloud.",
                    zh: "在 iPhone 上设置钱包与短信自动化，记录会通过 iCloud 自动同步到 Mac。"
                ))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.info.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            #endif
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    // MARK: - Step 1: Create the Trigger

    private func triggerStepCard(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text(lang, en: "1. Create the trigger", vi: "1. Tạo bộ kích hoạt", zh: "1. 创建触发条件"))
                .font(.appHeading)
                .foregroundStyle(Color.textPrimary)

            breadcrumbRow(items: triggerBreadcrumbs(lang: lang))

            if initialGuide == .bankEmail {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        copyChip("Transaction Alert", tagID: "email-subj", lang: lang)
                        copyChip("dbs.com", tagID: "email-dbs", lang: lang)
                        copyChip("ocbc.com", tagID: "email-ocbc", lang: lang)
                        copyChip("uob.com.sg", tagID: "email-uob", lang: lang)
                        copyChip("trustbank.sg", tagID: "email-trust", lang: lang)
                    }
                }
            } else if initialGuide == .bankSMS {
                HStack(spacing: 6) {
                    copyChip("SGD", tagID: "sms-sgd", lang: lang)
                    copyChip("VND", tagID: "sms-vnd", lang: lang)
                }
            }

            Button {
                openShortcutsAutomations()
            } label: {
                HStack(spacing: 6) {
                    CozyUIIcon(.trendUp, size: 15, color: Color.onInk)
                    Text(L10n.text(lang, en: "Open Apple Shortcuts", vi: "Mở Phím tắt Apple", zh: "打开 Apple 快捷指令"))
                }
            }
            .blockButton(prominent: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    // MARK: - Step 2: Pick Tally's Action

    private func actionStepCard(lang: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text(lang, en: "2. Pick Tally's action", vi: "2. Chọn tác vụ của Tally", zh: "2. 选择 Tally 操作"))
                .font(.appHeading)
                .foregroundStyle(Color.textPrimary)

            switch initialGuide {
            case .applePay:
                Text(L10n.text(
                    lang,
                    en: "Tap Create New Shortcut (or New Blank Automation) → search Tally → tap Log Apple Pay Transaction.",
                    vi: "Chạm Create New Shortcut (hoặc New Blank Automation) → tìm Tally → chạm Log Apple Pay Transaction.",
                    zh: "点“创建新快捷指令”（或“新建空白自动化”）→ 搜索 Tally → 点“Log Apple Pay Transaction”。"
                ))
                .font(.appSecondary)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    copyChip("Log Apple Pay Transaction", tagID: "action-applepay", lang: lang)

                    if let helperURL = settings.shortcutICloudURL(for: .applePayHelper) {
                        Button {
                            openURL(helperURL)
                        } label: {
                            HStack(spacing: 5) {
                                CozyUIIcon(.bolt, size: 13, color: Color.textPrimary)
                                Text(L10n.text(lang, en: "1-Tap Helper", vi: "Phím tắt phụ", zh: "一键辅助"))
                            }
                        }
                        .pillButton()
                    }
                }

                HStack(spacing: 6) {
                    Text("Log Apple Pay")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                    tokenPill("Amount", color: .accent)
                    Text("at")
                        .font(.appCaption)
                        .foregroundStyle(Color.textSecondary)
                    tokenPill("Merchant", color: .positive)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.fieldBackground, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(Color.hairline, lineWidth: 1)
                )

                Text(L10n.text(
                    lang,
                    en: "Tap Amount & Merchant → pick Shortcut Input → tap the pill again to choose Amount / Merchant. Leave Card & Currency blank (auto-detected).",
                    vi: "Chạm Amount & Merchant → chọn Shortcut Input → chạm lại vào thẻ đó để chọn Amount / Merchant. Cứ để trống Card & Currency (tự nhận diện).",
                    zh: "点击 Amount 和 Merchant → 选择“快捷指令输入” → 再点一次该胶囊选择“金额 / 商户”。Card 和 Currency 留空即可（自动识别）。"
                ))
                .font(.appCaption)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            case .bankEmail, .bankSMS:
                Text(L10n.text(
                    lang,
                    en: "Tap Create New Shortcut (or New Blank Automation) → search Tally → tap Auto-Log to Tally — it connects to Shortcut Input automatically.",
                    vi: "Chạm Create New Shortcut (hoặc New Blank Automation) → tìm Tally → chạm Auto-Log to Tally — tác vụ tự nối với Shortcut Input.",
                    zh: "点“创建新快捷指令”（或“新建空白自动化”）→ 搜索 Tally → 点“Auto-Log to Tally”，它会自动连接快捷指令输入。"
                ))
                .font(.appSecondary)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

                copyChip("Auto-Log to Tally", tagID: "action-autolog", lang: lang)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    // MARK: - Footer & Bottom Bar

    private func footerNote(lang: AppLanguage) -> some View {
        let text: String
        switch initialGuide {
        case .applePay:
            text = L10n.text(
                lang,
                en: "Tap Done. On your first NFC Apple Pay tap, pick Always Allow if iOS asks once.",
                vi: "Bấm Xong. Ở lần chạm Apple Pay đầu tiên, chọn Luôn cho phép nếu iOS hỏi một lần.",
                zh: "点“完成”。首次 NFC 刷 Apple Pay 时如系统询问一次，请选择“始终允许”。"
            )
        case .bankEmail:
            text = L10n.text(
                lang,
                en: "Tap Done and pick Always Allow on the first alert. For zero-Shortcuts Gmail sync, check Cloud Bank Email Inbox in Settings.",
                vi: "Bấm Xong và chọn Luôn cho phép ở email đầu tiên. Để tự đọc Gmail không cần Phím tắt, xem Hộp thư Email ngân hàng trong Cài đặt.",
                zh: "点“完成”并在首封邮件时选“始终允许”。若想免快捷指令同步 Gmail，请在设置中查看云端银行邮件收件箱。"
            )
        case .bankSMS:
            text = L10n.text(
                lang,
                en: "Tap Done and pick Always Allow on the first SMS alert.",
                vi: "Bấm Xong và chọn Luôn cho phép ở tin nhắn SMS đầu tiên.",
                zh: "点“完成”并在收到首条银行短信时选“始终允许”。"
            )
        }

        return Text(text)
            .font(.appCaption)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private func bottomBar(lang: AppLanguage) -> some View {
        Group {
            if isGuideCompleted {
                Button(L10n.text(lang, en: "Done", vi: "Xong", zh: "完成")) {
                    dismiss()
                }
                .blockButton(prominent: true)
            } else {
                Button {
                    settings.setShortcutGuideCompleted(true, for: initialGuide)
                    CozyHaptics.success()
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        CozyUIIcon(.checkmarkCircle, size: 16, color: Color.onInk)
                        Text(L10n.text(lang, en: "I'm Done", vi: "Tôi đã cài xong", zh: "我已设置完成"))
                    }
                }
                .blockButton(prominent: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color.appBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.hairline).frame(height: 1)
        }
    }

    // MARK: - Subviews & Helpers

    private func breadcrumbRow(items: [(text: String, highlighted: Bool)]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    if idx > 0 {
                        Text("→")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Text(item.text)
                        .font(.appCaption.weight(item.highlighted ? .semibold : .medium))
                        .foregroundStyle(item.highlighted ? Color.accent : Color.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            item.highlighted ? Color.accent.opacity(0.13) : Color.softFill,
                            in: Capsule()
                        )
                }
            }
        }
    }

    private func triggerBreadcrumbs(lang: AppLanguage) -> [(text: String, highlighted: Bool)] {
        let automation = L10n.text(lang, en: "Automation", vi: "Tự động hoá", zh: "自动化")
        let runNow = L10n.text(lang, en: "Run Immediately", vi: "Chạy ngay lập tức", zh: "立即运行")
        let next = L10n.text(lang, en: "Next", vi: "Tiếp", zh: "下一步")

        switch initialGuide {
        case .applePay:
            return [
                (automation, false),
                ("+", false),
                (L10n.text(lang, en: "Transaction", vi: "Giao dịch", zh: "交易"), true),
                (L10n.text(lang, en: "Pick cards", vi: "Chọn thẻ", zh: "选卡"), false),
                (runNow, true),
                (next, false),
            ]
        case .bankEmail:
            return [
                (automation, false),
                ("+", false),
                (L10n.text(lang, en: "Email", vi: "Email", zh: "电子邮件"), true),
                (L10n.text(lang, en: "Subject: Transaction Alert", vi: "Tiêu đề: Transaction Alert", zh: "主题: Transaction Alert"), false),
                (runNow, true),
                (next, false),
            ]
        case .bankSMS:
            return [
                (automation, false),
                ("+", false),
                (L10n.text(lang, en: "Message", vi: "Tin nhắn", zh: "信息"), true),
                (L10n.text(lang, en: "Contains: SGD", vi: "Chứa: SGD", zh: "包含: SGD"), false),
                (runNow, true),
                (next, false),
            ]
        }
    }

    private func tokenPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.appCaption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func copyChip(_ text: String, tagID: String, lang: AppLanguage) -> some View {
        let isCopied = copiedTag == tagID
        return Button {
            copyToPasteboard(text)
            CozyHaptics.light()
            copiedTag = tagID
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.6))
                if copiedTag == tagID {
                    copiedTag = nil
                }
            }
        } label: {
            HStack(spacing: 5) {
                CozyUIIcon(isCopied ? .checkmark : .copy, size: 12, color: isCopied ? Color.positive : Color.textPrimary)
                Text(isCopied ? L10n.text(lang, en: "Copied!", vi: "Đã chép!", zh: "已复制！") : text)
                    .lineLimit(1)
            }
        }
        .pillButton()
    }

    private func openShortcutsAutomations() {
        #if os(macOS)
        if let url = URL(string: "shortcuts://") {
            openURL(url)
        }
        #else
        if let url = URL(string: "shortcuts://create-automation") {
            openURL(url)
        }
        #endif
    }

    private func copyToPasteboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private func sheetTitle(lang: AppLanguage) -> String {
        switch initialGuide {
        case .applePay: return L10n.text(lang, en: "Apple Pay Setup", vi: "Cài Apple Pay", zh: "Apple Pay 设置")
        case .bankEmail: return L10n.text(lang, en: "Bank Email Setup", vi: "Cài Email Ngân hàng", zh: "银行邮件设置")
        case .bankSMS: return L10n.text(lang, en: "Bank SMS Setup", vi: "Cài SMS Ngân hàng", zh: "银行短信设置")
        }
    }

    private func headerTitle(lang: AppLanguage) -> String {
        switch initialGuide {
        case .applePay: return L10n.text(lang, en: "Auto-log Apple Pay", vi: "Tự động ghi Apple Pay", zh: "自动记录 Apple Pay")
        case .bankEmail: return L10n.text(lang, en: "Auto-log Bank Emails", vi: "Tự động ghi Email ngân hàng", zh: "自动记录银行邮件")
        case .bankSMS: return L10n.text(lang, en: "Auto-log Bank SMS", vi: "Tự động ghi SMS ngân hàng", zh: "自动记录银行短信")
        }
    }
}
