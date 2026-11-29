import AppServices
import AssistantUI
import BudgetsUI
import BudgetKit
import CloudKit
import Combine
import DesignSystem
import GoalsUI
import MCPKit
import OverviewUI
import Persistence
import SettingsUI
import SharedUI
import SwiftData
import SwiftUI
import TallyCore
import TransactionsUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@main
struct TallyApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(TallyAppDelegate.self) private var appDelegate
    #elseif os(macOS)
    @NSApplicationDelegateAdaptor(TallyMacAppDelegate.self) private var macAppDelegate
    #endif

    @State private var settings = AppSettings()
    @State private var store = BudgetStore()
    @State private var cloudSync = CloudSync()
    @State private var emailInbox = EmailInboxSync()
    @State private var assistant = AssistantService()
    @State private var mcpServer = MCPServer()
    @State private var remoteMCP = RemoteMCPSync()
    @State private var exchangeRates = ExchangeRateService.shared
    @State private var router = TabRouter()
    @State private var pendingMCPPairing: MCPDeviceInvitation?
    @State private var pendingTransaction: ParsedTransactionDraft?
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabs(router: router)
                .appTint()
                .environment(settings)
                .environment(store)
                .environment(cloudSync)
                .environment(emailInbox)
                .environment(assistant)
                .environment(mcpServer)
                .environment(remoteMCP)
                .environment(exchangeRates)
                .environment(\.hideSalary, settings.hideSalary)
                #if os(macOS)
                .frame(minWidth: 780, minHeight: 580)
                #endif
                .task {
                    settings.refreshKeychain()
                    cloudSync.start(settings: settings, store: store)
                    store.reconcileMemberIdentities(settings: settings, notifyCloud: true)
                    store.deduplicateExistingTransactions(notifyCloud: true)
                    emailInbox.syncIfConfigured(settings: settings, store: store)
                    remoteMCP.attach(settings: settings, store: store)
                    remoteMCP.syncIfConfigured(settings: settings, store: store)
                    Task { await exchangeRates.refreshIfStale() }
                    #if os(macOS)
                    // The local MCP server runs only in the Mac app when turned on in Settings.
                    mcpServer.apply(settings: settings, store: store)
                    #endif
                }
                .onChange(of: scenePhase) { _, phase in
                    // Re-lock salary when the app leaves the foreground for real. `.inactive`
                    // (the Face ID sheet, Control Centre, an incoming call) deliberately does not.
                    if phase == .background {
                        settings.salaryGate.appDidEnterBackground()
                    }
                    if phase == .active {
                        store.reload()
                        settings.refreshKeychain()
                        cloudSync.appBecameActive()
                        emailInbox.syncIfConfigured(settings: settings, store: store)
                        remoteMCP.syncIfConfigured(settings: settings, store: store)
                        Task { await exchangeRates.refreshIfStale() }
                    }
                }
                .onChange(of: store.ledgerID) { _, _ in
                    pendingMCPPairing = nil
                    pendingTransaction = nil
                    settings.isShowingQuickAdd = false
                    settings.isShowingAskTally = false
                    assistant.startNewChat()
                    remoteMCP.resetStateOnDisconnect()
                    #if os(macOS)
                    settings.mcpServerEnabled = false
                    mcpServer.stop()
                    #endif
                }
                // Day rollover while the app stays open (e.g. left running past midnight):
                // `reload()` notices the new day and books plan payments that just fell due.
                .onReceive(Self.dayChangePublisher) { _ in
                    store.reload()
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                .sheet(item: $pendingMCPPairing) { payload in
                    MCPPairingConfirmationSheet(payload: payload)
                }
                .sheet(isPresented: Binding(
                    get: { pendingTransaction != nil },
                    set: { if !$0 { pendingTransaction = nil } }
                )) {
                    if let pendingTransaction { TransactionEditorSheet(draft: pendingTransaction) }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        #endif
        .modelContainer(AppStore.container)
        .commands {
            TallyCommands(router: router, settings: settings, store: store, cloudSync: cloudSync)
            #if os(macOS)
            SidebarCommands()
            #endif
        }
    }

    /// Calendar day changed (posted at local midnight and after clock / time zone changes), plus
    /// UIKit's significant time change on iOS & iPadOS. Delivered on the main run loop.
    private static let dayChangePublisher: AnyPublisher<Notification, Never> = {
        let dayChanged = NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
        #if os(iOS)
        let significant = NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
        return dayChanged.merge(with: significant).receive(on: RunLoop.main).eraseToAnyPublisher()
        #else
        return dayChanged.receive(on: RunLoop.main).eraseToAnyPublisher()
        #endif
    }()

    private func handleDeepLink(_ url: URL) {
        guard pendingMCPPairing == nil, pendingTransaction == nil else { return }
        if let pairing = MCPSetupLink.parseDeviceInvitation(url.absoluteString) {
            pendingMCPPairing = pairing
        } else {
            pendingTransaction = TransactionLink.draft(from: url, currency: settings.currency)
        }
    }
}

#if os(iOS)
final class TallyAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = TallySceneDelegate.self
        return config
    }

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        CloudSync.acceptShareWhenReady(cloudKitShareMetadata)
    }
}

final class TallySceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        CloudSync.acceptShareWhenReady(cloudKitShareMetadata)
    }
}
#elseif os(macOS)
final class TallyMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.registerForRemoteNotifications()
    }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        CloudSync.acceptShareWhenReady(metadata)
    }
}
#endif
