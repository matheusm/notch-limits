import Combine
import SwiftUI

@MainActor
final class NotchController {
    let model = NotchModel()
    private let panel: NSPanel
    private var placement: PanelPlacement?
    private var showNotch = true
    private var showFloating = false
    private var preferredDisplay = ""
    private var hover = HoverState()
    private var isTransitioning = false
    private let store: Store
    private let defaults: UserDefaults
    private let appState: AppState
    private var observers: [AnyCancellable] = []
    private var pointerTimer: Timer?
    private var openingRefresh: Task<Void, Never>?
    private var completedOpening: UUID?
    private var pointer: CGPoint?
    private var compactWidth: CGFloat?
    private var sessionActive: Bool
    private lazy var viewport: NotchViewport = {
        let view = NotchView(
            store: store,
            model: model,
            openSettings: { [weak self] in self?.openSettings() },
            defaults: defaults,
            beforeOpeningWindow: { [weak self] in self?.dismiss() },
            togglePanel: { [weak self] in self?.toggle() },
            onMotionEnd: { [weak self] expanded, revision in self?.finishMotion(expanded: expanded, revision: revision) }
        )
        let host = NotchHostingView(rootView: view)
        host.sizingOptions = []
        return NotchViewport(canvas: host, canvasSize: .zero)
    }()

    init(store: Store, defaults: UserDefaults = .standard, appState: AppState? = nil, panel: NSPanel? = nil) {
        self.store = store
        self.defaults = defaults
        self.appState = appState ?? .shared
        sessionActive = store.activitySessionActive
        let panel = panel ?? NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        self.panel = panel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        model.surfaceVisible = false
        panel.contentView = viewport

        observeLayout()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
        layout()
    }

    private func observeLayout() {
        let workspace = NSWorkspace.shared
        observers = [
            NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: panel)
                .sink { [weak self] _ in self?.reportVisibility() },
            NotificationCenter.default.publisher(for: NSApplication.didHideNotification)
                .sink { [weak self] _ in self?.reportVisibility() },
            NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)
                .sink { [weak self] _ in self?.reportVisibility() },
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .sink { [weak self] _ in self?.layout() },
            workspace.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification, object: workspace)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.dismiss()
                    self?.layout()
                },
            store.$activities.dropFirst().sink { [weak self] summary in
                guard let self, let placement, panel.isVisible else { return }
                positionPanel(placement, summary: summary)
                updateMousePolicy(placement, summary: summary, pointer: NSEvent.mouseLocation)
            },
        ]
    }

    func stop() {
        pointerTimer?.invalidate()
        pointerTimer = nil
        observers.removeAll()
        openingRefresh?.cancel()
        setSessionActive(false)
    }

    deinit { pointerTimer?.invalidate() }

    func setSessionActive(_ active: Bool) {
        sessionActive = active
        layout()
    }

    private func layout() {
        showNotch = notchEnabled
        showFloating = defaults.bool(forKey: showFloatingQuotaPanelKey)
        preferredDisplay = selectedDisplay
        let screens = NSScreen.screens.map { screen in
            PanelScreen(
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                notch: PanelScreen.hardwareNotch(
                    frame: screen.frame,
                    safeTop: screen.safeAreaInsets.top,
                    left: screen.auxiliaryTopLeftArea,
                    right: screen.auxiliaryTopRightArea
                ),
                id: screen.panelDisplayUUID
            )
        }
        let next = sessionActive ? PanelPlacement.select(
            screens: screens,
            showNotch: showNotch,
            showFloating: showFloating,
            menuBarHeight: NSStatusBar.system.thickness,
            preferredID: preferredDisplay
        ) : nil
        if next != placement {
            hover.collapse()
            if placement != nil { invalidatePointerGeometry() }
            apply(animated: false)
            compactWidth = nil
            placement = next
        }
        guard let next else {
            isTransitioning = false
            panel.orderOut(nil)
            reportVisibility()
            return
        }

        show(next, on: screens)
    }

    private func show(_ next: PanelPlacement, on screens: [PanelScreen]) {
        switch next {
        case .hardware(let rect):
            model.floating = false
            model.notchSize = rect.size
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        case .floating:
            model.floating = true
            panel.level = .floating
        }
        model.panelHeight = max(model.headerHeight, next.availableHeight(on: screens, maximum: NotchModel.maximumHeight))
        positionPanel(next, summary: store.activities)
        panel.orderFrontRegardless()
        reportVisibility()
        updateMousePolicy(next, summary: store.activities, pointer: NSEvent.mouseLocation)
    }

    private func positionPanel(_ placement: PanelPlacement, summary: LiveActivityProjection) {
        let center = placement.topCenter
        let count = summary.accountCount
        let mode = summary.mode
        let width = model.collapsedWidth(accountCount: count, mode: mode)
        if let compactWidth, compactWidth != width { invalidatePointerGeometry() }
        compactWidth = width
        let expandedFrame = model.windowFrame(topCenter: center, accountCount: count, mode: mode, reservesExpandedSpace: true)
        if viewport.canvasSize != expandedFrame.size { viewport.canvasSize = expandedFrame.size }
        let frame = hover.expanded || isTransitioning ? expandedFrame
            : model.windowFrame(topCenter: center, accountCount: count, mode: mode, reservesExpandedSpace: false)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
    }

    private func invalidatePointerGeometry() {
        pointer = NSEvent.mouseLocation
        hover.geometryChanged()
    }

    private var notchEnabled: Bool { defaults.object(forKey: showNotchKey) as? Bool ?? true }
    private var selectedDisplay: String { defaults.string(forKey: PanelOpening.displayKey) ?? "" }

    private func tick() {
        let opening = defaults.string(forKey: PanelOpening.preferenceKey).flatMap(PanelOpening.init(rawValue:)) ?? .hover
        if model.opening != opening {
            model.opening = opening
            hover.collapse()
            apply()
        }
        if showNotch != notchEnabled || showFloating != defaults.bool(forKey: showFloatingQuotaPanelKey)
            || preferredDisplay != selectedDisplay {
            layout()
        }
        reportVisibility()
        guard let placement, appState.quotaPanelVisible, !QuotaPanel.shared.isVisible else { return }

        let location = NSEvent.mouseLocation
        let previous = pointer
        pointer = location
        let summary = store.activities
        let area = interactiveArea(placement, summary: summary)
        let wasExpanded = hover.expanded
        hover.update(
            inside: area.insetBy(dx: -2, dy: -2).contains(location),
            now: Date(),
            slowHover: defaults.bool(forKey: slowNotchHoverKey),
            clickOnly: opening != .hover,
            pointerMoved: previous != location
        )
        if hover.expanded != wasExpanded { apply() }
        updateMousePolicy(placement, summary: summary, pointer: location)
    }

    /// Engrenagem: recolhe antes de abrir, senão o painel (acima do menu) cobre a janela dos Ajustes
    private func openSettings() {
        dismiss()
        SettingsWindow.shared.show(store: store)
    }

    func dismiss() {
        pointer = NSEvent.mouseLocation
        hover.dismiss()
        apply(animated: false)
    }
}

private extension NotchController {
    func reportVisibility() {
        let visible = sessionActive && placement != nil && panel.activityOnScreen
        if model.surfaceVisible != visible { model.surfaceVisible = visible }
        if !visible, hover.expanded {
            hover.collapse()
            apply(animated: false)
        }
        guard appState.quotaPanelVisible != visible else { return }
        appState.quotaPanelVisible = visible
        store.setUpperActivitySurface(visible)
    }

    func interactiveArea(_ placement: PanelPlacement, summary: LiveActivityProjection) -> CGRect {
        let top = placement.topCenter
        let width = hover.expanded ? Theme.panelWidth
            : model.collapsedWidth(accountCount: summary.accountCount, mode: summary.mode)
        let height = model.headerHeight + (hover.expanded ? model.contentHeight : 0)
        return CGRect(x: top.x - width / 2, y: top.y - height, width: width, height: height)
    }

    private func updateMousePolicy(_ placement: PanelPlacement, summary: LiveActivityProjection, pointer: CGPoint) {
        if !hover.expanded && model.opening == .hover {
            panel.ignoresMouseEvents = true
        } else {
            panel.ignoresMouseEvents = (hover.expanded || isTransitioning)
                && !interactiveArea(placement, summary: summary).contains(pointer)
        }
    }

    private func toggle() {
        guard appState.quotaPanelVisible, !QuotaPanel.shared.isVisible else { return }
        hover.click()
        apply()
    }

    private func apply(animated: Bool = true) {
        if model.expanded != hover.expanded {
            openingRefresh?.cancel()
            isTransitioning = animated
            model.animatesMotion = animated
            if animated, let placement { positionPanel(placement, summary: store.activities) }
            model.expanded = hover.expanded
            store.setActivityHost(.notch, visible: hover.expanded)
            if !animated, let placement { positionPanel(placement, summary: store.activities) }
        }
        if let placement { updateMousePolicy(placement, summary: store.activities, pointer: NSEvent.mouseLocation) }
    }

    private func finishMotion(expanded: Bool, revision: UUID) {
        guard model.motionRevision == revision, hover.expanded == expanded else { return }
        isTransitioning = false
        if let placement { positionPanel(placement, summary: store.activities) }
        guard expanded, completedOpening != revision else { return }
        completedOpening = revision
        openingRefresh = Task { [weak self] in
            guard !Task.isCancelled, let self, model.motionRevision == revision, hover.expanded, panel.isVisible else { return }
            await store.refresh(network: false)
        }
    }
}
