import Combine
import SwiftUI
import ServiceManagement

// MARK: - Modelo

enum WindowKind: Codable, Hashable {
    case session(hours: Int)
    case weekly
    case weeklyModel(String)
    case days(Int)
}

struct LimitWindow: Codable, Equatable, Identifiable {
    var id: WindowKind { kind }
    let kind: WindowKind
    let percent: Double
    let resetsAt: Date?

    var label: String {
        switch kind {
        case .session(let hours): tr("\(hours)h session", "Sessão \(hours)h", "Sesión \(hours)h")
        case .weekly: tr("Weekly", "Semana", "Semanal")
        case .weeklyModel(let model): "\(tr("Weekly", "Semana", "Semanal")) · \(model)"
        case .days(let days): "\(days)d"
        }
    }

    /// Versão compacta usada no notch
    var shortLabel: String {
        switch kind {
        case .session(let hours): "\(hours)h"
        case .weeklyModel(let model): model
        default: label
        }
    }

    /// Sessão mostra contagem regressiva; as demais mostram dia e hora do reset
    var isSession: Bool {
        if case .session = kind { true } else { false }
    }
}

struct Usage {
    var windows: [LimitWindow] = []
    var plan: String?
    var error: String?
    var updatedAt: Date?
    var isRestored = false

    var peak: Double? { windows.map(\.percent).max() }

    /// Dado com mais de 15 min fica destacado na UI
    var isStale: Bool { isStale(at: Date()) }

    func isStale(at now: Date) -> Bool { updatedAt.map { now.timeIntervalSince($0) > 900 } ?? true }

    /// Os sinais exigem uma leitura real de no máximo 15 min.
    func isUsable(at now: Date) -> Bool { !isRestored && !windows.isEmpty && !isStale(at: now) }

    /// Mostra o erro só quando não há dado útil para exibir no lugar
    var visibleError: String? { isUsable(at: Date()) ? nil : error }

    static func newest(_ first: Self?, _ second: Self?) -> Self? {
        [first, second]
            .compactMap { $0 }
            .filter { !$0.isRestored && !$0.windows.isEmpty && $0.updatedAt != nil }
            .max { ($0.updatedAt ?? .distantPast) < ($1.updatedAt ?? .distantPast) }
    }
}

/// "atualizado há 3 min" no idioma da interface
func ageText(_ date: Date?) -> String {
    guard let date else { return "" }
    if Date().timeIntervalSince(date) < 60 { return tr("updated just now", "atualizado agora", "actualizado ahora") }
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = uiLocale
    formatter.unitsStyle = .short
    return "\(tr("updated", "atualizado", "actualizado")) \(formatter.localizedString(for: date, relativeTo: Date()))"
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    static let shared = Store(
        onRefresh: LimitNotifier.shared.update,
        history: QuotaHistory(
            file: URL(fileURLWithPath: configFile).deletingLastPathComponent().appendingPathComponent("quota-history.json"),
            defaults: .standard
        ),
        restoreQuotas: UserDefaults.standard.bool(forKey: restoreQuotasKey),
        focusTimer: .live(defaults: .standard),
        focusUtility: .live(),
        clipboardHistory: .live(defaults: .standard),
        workflow: .live(defaults: .standard),
        protectedTools: .shared,
        activityDefaults: .standard,
        activitySessionActive: false
    )

    @Published private(set) var accounts: [Account]   // só as visíveis, na ordem dos Ajustes
    @Published var usage: [String: Usage] = [:]          // por Account.id (provider:path)
    @Published var loading = false
    private var blockedUntil: [String: Date] = [:]   // backoff por conta após 429
    private var localPending = false                 // releitura local pedida durante outra atualização

    private(set) var restoreQuotas: Bool
    private var quotaCache: QuotaCache
    let history: QuotaHistory
    let focusTimer: FocusTimer
    let focusUtility: FocusUtility
    let fileShelf = FileShelf()
    let developerTools = DeveloperTools()
    let clipboardHistory: ClipboardHistory
    let workflow: WorkflowModel?
    let protectedTools: ProtectedTools
    let mediaPlayer: CatalogMediaPlayer
    let activityDefaults: UserDefaults?
    let activityNow: () -> Date
    let activityInstant: () -> ContinuousClock.Instant
    @Published var activities = LiveActivityProjection()
    @Published var activityHosts: [ActivityHost: UUID] = [:]
    var activityObservation: AnyCancellable?
    var activityProjectionTask: Task<Void, Never>?
    var upperActivitySurface = false
    var activitySessionActive: Bool
    var periodicRefresh: Task<Void, Never>?
    var manualMediaHosts: Set<ActivityHost> = []
    var inboxHosts: [ActivityHost: Set<String>] = [:]
    private let local: (Account) -> Usage?
    private let remote: (Account) async throws -> Usage
    private let onRefresh: @MainActor ([Account], [String: Usage]) -> Void

    /// Fontes injetáveis para teste; o app usa as contas encontradas na home e do accounts.json e os leitores reais.
    /// onRefresh recebe o uso final uma vez ao fim de cada atualização (o app passa o notificador)
    init(accounts: [Account] = loadAccounts(from: configFile, home: home),
         local: @escaping (Account) -> Usage? = localUsage,
         remote: @escaping (Account) async throws -> Usage = remoteUsage,
         onRefresh: @escaping @MainActor ([Account], [String: Usage]) -> Void = { _, _ in },
         history: QuotaHistory? = nil,
         autoRefresh: Bool = true,
         restoreQuotas: Bool = false,
         quotaCacheDirectory: URL = QuotaCache.directory,
         focusTimer: FocusTimer? = nil,
         focusUtility: FocusUtility? = nil,
         clipboardHistory: ClipboardHistory? = nil,
         workflow: WorkflowModel? = nil,
         protectedTools: ProtectedTools? = nil,
         mediaPlayer: CatalogMediaPlayer? = nil,
         activityDefaults: UserDefaults? = nil,
         activitySessionActive: Bool = true,
         activityNow: (() -> Date)? = nil,
         activityInstant: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.accounts = accounts.filter(\.enabled)
        self.local = local
        self.remote = remote
        self.onRefresh = onRefresh
        self.history = history ?? QuotaHistory()
        self.focusTimer = focusTimer ?? FocusTimer()
        self.focusUtility = focusUtility ?? FocusUtility()
        self.clipboardHistory = clipboardHistory ?? ClipboardHistory()
        self.workflow = workflow
        self.protectedTools = protectedTools ?? ProtectedTools()
        self.mediaPlayer = mediaPlayer ?? CatalogMediaPlayer()
        self.activityDefaults = activityDefaults
        self.activityNow = activityNow ?? { workflow?.calendarNow ?? Date() }
        self.activityInstant = activityInstant
        self.activitySessionActive = activitySessionActive
        self.restoreQuotas = restoreQuotas
        quotaCache = QuotaCache(directory: quotaCacheDirectory)
        if restoreQuotas { usage = quotaCache.hydrate(accounts: accounts, now: Date()) }

        developerTools.useInbox(self.protectedTools)
        if !activitySessionActive { setActivitySession(false) }
        observeLiveActivities()
        readActivityPreferences()

        guard autoRefresh else { return }
        // a cada minuto relê os arquivos locais; a API só é chamada quando o dado local passa de 10 min
        periodicRefresh = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    deinit { periodicRefresh?.cancel() }

    /// network: false só relê os arquivos locais (usado ao abrir o notch/menu, sem nenhuma requisição)
    /// force: consulta a API mesmo com dado fresco (botão de atualizar), respeitando o backoff
    func refresh(network: Bool = true, force: Bool = false) async {
        guard !loading else {
            if !network { localPending = true }   // roda quando a atual terminar (ex.: conta nova nos Ajustes)
            return
        }
        loading = true
        let now = Date()
        let current = usage
        let blocked = blockedUntil
        let local = local, remote = remote

        await withTaskGroup(of: Outcome.self) { group in
            for acc in accounts {
                let previous = current[acc.id]
                let replacingRestored = previous?.isRestored == true
                let canCall = network && (blocked[acc.id] ?? .distantPast) <= now
                group.addTask {
                    let localReading = local(acc)
                    let usableLocal = replacingRestored && localReading?.validatedQuota(at: Date()) == nil ? nil : localReading
                    let best = Usage.newest(previous, usableLocal)
                    let fresh = best?.updatedAt.map { now.timeIntervalSince($0) < staleAfter } ?? false
                    guard canCall, force || !fresh else { return Outcome(id: acc.id, usage: best, error: nil, calledAPI: false) }
                    do {
                        let reading = try await remote(acc)
                        let actual = replacingRestored && reading.validatedQuota(at: Date()) == nil ? best : reading
                        return Outcome(id: acc.id, usage: actual, error: nil, calledAPI: true)
                    } catch {
                        return Outcome(id: acc.id, usage: best, error: error, calledAPI: true)
                    }
                }
            }
            for await outcome in group {
                record(outcome, previous: current[outcome.id])
            }
        }
        if restoreQuotas { quotaCache.save(usage, now: Date()) }
        loading = false
        onRefresh(accounts, usage)
        history.record(accounts: accounts, usage: usage)
        if localPending {
            localPending = false
            await refresh(network: false)
        }
    }

    /// Resultado de uma conta numa atualização
    private struct Outcome {
        let id: String
        let usage: Usage?
        let error: Error?
        let calledAPI: Bool
    }

    /// O Retry-After vale mesmo se a conta foi escondida durante a chamada;
    /// o uso só é gravado se a conta ainda está na lista
    private func record(_ outcome: Outcome, previous: Usage?) {
        if outcome.calledAPI, let wait = (outcome.error as? UsageError)?.retryAfter {
            blockedUntil[outcome.id] = Date().addingTimeInterval(wait)
        }
        guard accounts.contains(where: { $0.id == outcome.id }) else { return }
        let displayed = usage[outcome.id]
        let restored = displayed?.isRestored == true ? displayed : nil
        var updated = outcome.usage ?? restored ?? Usage()
        if updated.plan == nil { updated.plan = previous?.plan }
        // sem nova tentativa, mantém o último erro conhecido
        updated.error = outcome.calledAPI ? outcome.error?.localizedDescription : previous?.error
        usage[outcome.id] = updated
    }

    func setQuotaRestoration(_ enabled: Bool) {
        guard restoreQuotas != enabled else { return }
        restoreQuotas = enabled
        if enabled {
            quotaCache.save(usage, now: Date())
        } else {
            quotaCache.clear()
            usage = usage.compactMapValues { reading in
                reading.isRestored ? reading.error.map { Usage(error: $0) } : reading
            }
        }
    }

    /// Troca a lista na hora (Ajustes) e só relê os arquivos locais, sem nenhuma requisição.
    /// O uso de contas que saíram é descartado; o backoff fica, para esconder e mostrar não furar o Retry-After
    @discardableResult
    func setAccounts(_ list: [Account]) -> Task<Void, Never> {
        accounts = list.filter(\.enabled)
        let ids = Set(accounts.map(\.id))
        usage = usage.filter { ids.contains($0.key) }
        protectedTools.invalidateQuotaNotices(except: ids)
        reconcileActivities()
        return Task { await refresh(network: false) }
    }

    /// Um anel por conta, preenchido com o maior uso entre as janelas de limite
    var menuBarImage: NSImage {
        renderStrip(accounts.map { (usage[$0.id]?.peak, $0.glyph) }, hasIndicator: activities.hasIndicator)
    }
}

// MARK: - UI

/// Liga/desliga o app como item de login (falha silenciosa: o toggle reflete o pedido do usuário)
func setLaunchAtLogin(_ enabled: Bool) {
    if enabled {
        try? SMAppService.mainApp.register()
    } else {
        try? SMAppService.mainApp.unregister()
    }
}

/// Níveis de alerta: laranja a partir de 70%; vermelho e notificação a partir de 90%
let warningLevel: Double = 70
let nearLimitLevel: Double = 90

/// Cor só para alerta; abaixo de warningLevel fica neutro
func alertColor(for pct: Double) -> Color? {
    pct >= nearLimitLevel ? Theme.critical : pct >= warningLevel ? Theme.warning : nil
}

/// Janela de sessão mostra contagem regressiva; as semanais mostram dia e hora do reset
func resetText(_ date: Date?, short: Bool = false, countdown: Bool = false) -> String {
    guard let date else { return "" }
    let secs = date.timeIntervalSinceNow
    if secs <= 0 { return tr("reset", "resetou", "reiniciado") }
    if countdown {
        let hours = Int(secs) / 3600, minutes = Int(secs) % 3600 / 60
        let left = hours > 0 ? "\(hours)h\(String(format: "%02d", minutes))" : "\(minutes)min"
        return short
            ? tr("in \(left)", "em \(left)", "en \(left)")
            : tr("resets in \(left)", "reseta em \(left)", "se reinicia en \(left)")
    }
    let when = dayTimeText(date)
    return short ? when : tr("resets \(when)", "reseta \(when)", "se reinicia \(when)")
}

/// "hoje 16:20", "amanhã 09:00", "ter 14:00" (12h/24h conforme o idioma); usado no reset e no ritmo
func dayTimeText(_ date: Date) -> String {
    // arredonda pro minuto mais próximo (a API manda 00:59:59.9 para resets "às 01:00")
    let rounded = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded() * 60)
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.locale = uiLocale
    formatter.dateFormat = "EEE"
    let day = calendar.isDateInToday(rounded) ? tr("today", "hoje", "hoy")
        : calendar.isDateInTomorrow(rounded) ? tr("tomorrow", "amanhã", "mañana") : formatter.string(from: rounded)
    formatter.setLocalizedDateFormatFromTemplate("jmm")   // respeita 12h/24h do idioma
    return "\(day) \(formatter.string(from: rounded))"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notch: NotchController?
    private var activityLifecycle: ActivityLifecycle?

    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            activityLifecycle = ActivityLifecycle(store: .shared) { SystemMaintenanceWindow.shared.reconcileChargeAlert() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            let notch = NotchController(store: .shared)
            self.notch = notch
            activityLifecycle?.finishLaunching(notch: notch)
            let shortcut = QuotaShortcut.shared
            shortcut.onPress = { [weak notch] in
                QuotaPanel.shared.toggle(store: .shared) { notch?.dismiss() }
            }
            shortcut.openFromSettings = { [weak notch] in
                QuotaPanel.shared.openFromSettings(store: .shared) { notch?.dismiss() }
            }
            shortcut.setOn(UserDefaults.standard.bool(forKey: QuotaShortcut.preferenceKey))
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            activityLifecycle?.stop()
            SystemMaintenanceWindow.shared.disable()
        }
    }
}

@main
struct NotchLimitsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store.shared
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        // some da barra enquanto o notch estiver visível
        MenuBarExtra(isInserted: Binding(get: { appState.sessionActive && !appState.quotaPanelVisible }, set: { _ in })) {
            let screenHeight = NSScreen.screens.map(\.visibleFrame.height).min() ?? 800
            ContentView(store: store, activityHost: .menu)
                .scrollable(maxHeight: max(160, screenHeight - 60))
                .background(MenuBarContentAnchor(store: store))
        } label: {
            Image(nsImage: store.menuBarImage).accessibilityLabel(store.menuBarActivityLabel)
        }
        .menuBarExtraStyle(.window)
    }
}
