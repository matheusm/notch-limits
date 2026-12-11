import SwiftUI

enum ActivityControl: Hashable {
    case tab(QuotaPanelSection), meeting(String), transport(CatalogTransportAction), inbox, notice(String), clear
}

struct ActivityFocus {
    let keyboard: FocusState<ActivityControl?>.Binding
    let accessibility: AccessibilityFocusState<ActivityControl?>.Binding

    func restore(remaining: [ActivityControl], former: [ActivityControl], fallback: ActivityControl) {
        if let control = keyboard.wrappedValue, former.contains(control), !remaining.contains(control) {
            keyboard.wrappedValue = next(after: control, remaining: remaining, former: former) ?? fallback
        }
        if let control = accessibility.wrappedValue, former.contains(control), !remaining.contains(control) {
            accessibility.wrappedValue = next(after: control, remaining: remaining, former: former) ?? fallback
        }
    }

    private func next(after control: ActivityControl, remaining: [ActivityControl], former: [ActivityControl]) -> ActivityControl? {
        guard let index = former.firstIndex(of: control) else { return remaining.first }
        return former.dropFirst(index + 1).first { remaining.contains($0) } ?? remaining.first
    }
}

extension View {
    @ViewBuilder
    func activityFocus(_ bindings: ActivityFocus?, _ target: ActivityControl?) -> some View {
        if let bindings, let target {
            self.focused(bindings.keyboard, equals: target)
                .accessibilityFocused(bindings.accessibility, equals: target)
        } else {
            self
        }
    }
}

struct LiveActivityDetail: View {
    @ObservedObject var store: Store
    @ObservedObject var player: CatalogMediaPlayer
    let host: ActivityHost?
    let section: QuotaPanelSection
    let focus: ActivityFocus
    let beforeOpening: () -> Void
    let navigate: (ActivityDestination) -> Void
    @Binding var inboxOpen: Bool
    @State private var routeError = false

    private var generation: UUID? { host.flatMap { store.activityHosts[$0] } }
    private var isInteractive: Bool { generation != nil }
    private var inbox: NotificationInboxSnapshot { store.activities.inbox }
    private var displayedIDs: Set<String>? {
        inboxOpen && inbox.isEnabled && isInteractive ? Set(inbox.items.map(\.id)) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let workflow = store.workflow, host == nil || isInteractive {
                WorkflowMeetingRow(
                    model: workflow,
                    beforeOpening: beforeOpening,
                    meeting: store.activities.meeting,
                    focus: focus,
                    detailVisible: isInteractive,
                    permitsHandoff: store.meetingHandoff(from: host)
                )
            }
            CatalogNowPlayingView(
                snapshot: store.activities.track,
                controlsEnabled: isInteractive && player.canControlNowPlaying,
                perform: { id, action in
                    if let host { store.performActivityTransport(host: host, id: id, action: action) }
                },
                feedback: player.feedback,
                focus: focus
            )
            if inbox.isEnabled { inboxControls }
        }
        .padding(.horizontal, hasContent ? 10 : 0)
        .padding(.vertical, hasContent ? 8 : 0)
        .background {
            if hasContent { RoundedRectangle(cornerRadius: 12).fill(Theme.surface) }
        }
        .onChange(of: displayedIDs, initial: true) { _, ids in
            if let host { store.setActivityInbox(host, displayedIDs: ids) }
        }
        .onChange(of: generation) { _, generation in
            if generation == nil { inboxOpen = false; routeError = false }
        }
        .onChange(of: inbox.isEnabled) { _, enabled in
            if !enabled { inboxOpen = false; routeError = false }
        }
        .onChange(of: controls) { previous, remaining in
            if isInteractive { focus.restore(remaining: remaining, former: previous, fallback: .tab(section)) }
        }
        .onDisappear {
            if let host { store.setActivityInbox(host, displayedIDs: nil) }
        }
    }

    var hasContent: Bool {
        store.activities.meeting != nil || store.activities.meetingIssue != nil || store.activities.track != nil || inbox.isEnabled
    }

    private var controls: [ActivityControl] {
        var targets: [ActivityControl] = []
        if let meeting = store.activities.meeting { targets.append(.meeting(meeting.id)) }
        if store.activities.track != nil { targets += [.transport(.previous), .transport(.pause), .transport(.next)] }
        if inbox.isEnabled {
            targets.append(.inbox)
            if inboxOpen {
                targets += inbox.items.filter { $0.action != nil && $0.availability == .enabled }.map { .notice($0.id) }
                if !inbox.items.isEmpty { targets.append(.clear) }
            }
        }
        return targets
    }

    private var inboxControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            Chip(tr("Notification inbox", "Caixa de notificações", "Bandeja de notificaciones"), on: inboxOpen) {
                inboxOpen.toggle()
            }
            .activityFocus(focus, .inbox)
            if inboxOpen {
                if inbox.items.isEmpty {
                    Text(tr("No recent events", "Nenhum evento recente", "Sin eventos recientes")).secondaryText()
                }
                ForEach(inbox.items) { item in noticeRow(item) }
                if !inbox.items.isEmpty {
                    IconButton("trash", label: tr("Clear alerts", "Limpar alertas", "Borrar alertas")) {
                        store.protectedTools.clearNotices()
                        routeError = false
                    }
                    .activityFocus(focus, .clear)
                }
                if let message = inbox.actionError { WarningLine(message) }
                if routeError {
                    WarningLine(tr("This destination is unavailable.",
                                   "Este destino está indisponível.",
                                   "Este destino no está disponible."))
                }
            }
        }
    }

    private func noticeRow(_ item: InboxEvent) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol).font(Theme.icon).foregroundStyle(Theme.ring).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(Theme.body)
                Text(item.context).secondaryText()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue(item.accessibilityStatus)
            Spacer(minLength: 0)
            if let action = item.action {
                PresentationAction(action.title) { perform(item.id, action: action) }
                    .accessibilityLabel(action.accessibilityTitle(for: item))
                    .disabled(item.availability != .enabled || !isInteractive)
                    .activityFocus(focus, .notice(item.id))
            }
        }
    }

    private func perform(_ id: String, action: InboxAction) {
        guard let host, store.activityHosts[host] != nil else { return }
        routeError = false
        switch store.protectedTools.performInboxAction(id: id, action: action, beforeHandoff: beforeOpening) {
        case .route(let route):
            guard let destination = store.activityDestination(route) else { routeError = true; return }
            inboxOpen = false
            navigate(destination)
        case .unavailable: routeError = true
        case .handedOff: break
        }
    }
}
