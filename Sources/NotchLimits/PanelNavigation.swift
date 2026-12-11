import SwiftUI

enum QuotaPanelSection: CaseIterable {
    case quotas, pomodoro, clipboard, tools

    var title: String {
        switch self {
        case .quotas: tr("Quotas", "Cotas", "Cuotas")
        case .pomodoro: tr("Pomodoro", "Pomodoro", "Pomodoro")
        case .clipboard: tr("Clipboard", "Clipboard", "Portapapeles")
        case .tools: tr("Tools", "Ferramentas", "Herramientas")
        }
    }

    var symbol: String {
        switch self {
        case .quotas: "chart.bar.xaxis"
        case .pomodoro: "timer"
        case .clipboard: "clipboard"
        case .tools: "square.grid.2x2"
        }
    }
}

enum SettingsSection: CaseIterable {
    case accounts, notch, pomodoro, clipboard, tools

    var title: String {
        switch self {
        case .accounts: tr("Accounts", "Contas", "Cuentas")
        case .notch: tr("Notch", "Notch", "Notch")
        case .pomodoro: tr("Pomodoro", "Pomodoro", "Pomodoro")
        case .clipboard: tr("Clipboard", "Clipboard", "Portapapeles")
        case .tools: tr("Tools", "Ferramentas", "Herramientas")
        }
    }

    var symbol: String {
        switch self {
        case .accounts: "person.crop.circle"
        case .notch: "macbook"
        case .pomodoro: QuotaPanelSection.pomodoro.symbol
        case .clipboard: QuotaPanelSection.clipboard.symbol
        case .tools: QuotaPanelSection.tools.symbol
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsSection

    init(section: SettingsSection = .accounts) {
        self.section = section
    }
}

struct SectionNavigation<Section: Hashable & CaseIterable>: View {
    @Binding var selection: Section
    private let title: (Section) -> String
    private let symbol: ((Section) -> String)?
    private let activityFocus: ActivityFocus?
    @State private var hovered: Section?
    @State private var trackSize = CGSize.zero
    @GestureState private var dragX: CGFloat?
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.usesLiquidGlass) private var usesLiquidGlass

    private var sections: [Section] { Array(Section.allCases) }
    private var rightToLeft: Bool { layoutDirection == .rightToLeft }

    init(
        selection: Binding<Section>,
        title: @escaping (Section) -> String,
        symbol: ((Section) -> String)? = nil,
        activityFocus: ActivityFocus? = nil
    ) {
        _selection = selection
        self.title = title
        self.symbol = symbol
        self.activityFocus = activityFocus
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sections, id: \.self) { section in
                let selected = selection == section
                Button {
                    selection = section
                } label: {
                    segment(section, selected: selected)
                }
                .buttonStyle(.plain)
                .activityFocus(activityFocus, (section as? QuotaPanelSection).map(ActivityControl.tab))
                .onHover { inside in
                    if inside { hovered = section } else if hovered == section { hovered = nil }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(title(section))
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { trackSize = $0 }
        .background { selectionLens.allowsHitTesting(false).accessibilityHidden(true) }
        .simultaneousGesture(dragSelection)
        .padding(4)
        .background {
            Capsule().fill(Theme.surface)
                .glassChrome(in: Capsule())
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
    }

    private var dragSelection: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($dragX) { value, position, _ in position = value.location.x }
            .onEnded { value in
                let track = SectionTrack(width: trackSize.width, count: sections.count)
                guard (0...trackSize.height).contains(value.location.y),
                      let index = track.index(at: value.location.x, rightToLeft: rightToLeft) else { return }
                selection = sections[index]
            }
    }

    private var selectionLens: some View {
        GeometryReader { geometry in
            if let index = sections.firstIndex(of: selection) {
                let track = SectionTrack(width: geometry.size.width, count: sections.count)
                let center = track.center(of: index, rightToLeft: rightToLeft)
                let x = dragX.map { track.lensCenter(at: $0) } ?? center
                let settle = reduceMotion || dragX != nil ? nil : Animation.easeInOut(duration: 0.22)
                lensMaterial
                    .frame(width: track.segmentWidth, height: geometry.size.height + 10)
                    .position(x: x, y: geometry.size.height / 2)
                    .animation(settle, value: selection)
                    .animation(settle, value: dragX == nil)
            }
        }
    }

    @ViewBuilder
    private var lensMaterial: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), usesLiquidGlass, !reduceTransparency {
            Capsule().fill(Theme.surface)
                .glassEffect(.clear, in: Capsule())
                .overlay {
                    Capsule(style: .circular).strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.40), .white.opacity(0.10), .white.opacity(0.25)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
        } else {
            Capsule().fill(Theme.selection)
        }
        #else
        Capsule().fill(Theme.selection)
        #endif
    }

    private func segment(_ section: Section, selected: Bool) -> some View {
        VStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol(section))
                    .font(.system(size: 14, weight: .medium))
                    .frame(height: 16)
                    .accessibilityHidden(true)
            }
            Text(title(section))
                .font(Theme.control.weight(selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.92)
        }
        .foregroundStyle(selected ? .white : Theme.ring)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 2)
        .padding(.vertical, 6)
        .background(!selected && hovered == section ? Theme.surface : .clear, in: Capsule())
        .contentShape(Rectangle())
    }
}

struct SectionTrack {
    let width: CGFloat
    let count: Int

    var segmentWidth: CGFloat { width / CGFloat(count) }

    func center(of index: Int, rightToLeft: Bool) -> CGFloat {
        let visualIndex = rightToLeft ? count - 1 - index : index
        return segmentWidth * (CGFloat(visualIndex) + 0.5)
    }

    func lensCenter(at x: CGFloat) -> CGFloat {
        min(max(x, segmentWidth / 2), width - segmentWidth / 2)
    }

    func index(at x: CGFloat, rightToLeft: Bool) -> Int? {
        guard width > 0, (0...width).contains(x) else { return nil }
        let visualIndex = min(Int(x / segmentWidth), count - 1)
        return rightToLeft ? count - 1 - visualIndex : visualIndex
    }
}

private enum InitialQuotaPanelSectionKey: EnvironmentKey {
    static let defaultValue = QuotaPanelSection.quotas
}

extension EnvironmentValues {
    var initialQuotaPanelSection: QuotaPanelSection {
        get { self[InitialQuotaPanelSectionKey.self] }
        set { self[InitialQuotaPanelSectionKey.self] = newValue }
    }
}

private enum ActivityScrollProxyKey: EnvironmentKey {
    static let defaultValue: ScrollViewProxy? = nil
}

extension EnvironmentValues {
    var activityScrollProxy: ScrollViewProxy? {
        get { self[ActivityScrollProxyKey.self] }
        set { self[ActivityScrollProxyKey.self] = newValue }
    }
}

struct ActivityScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { content().environment(\.activityScrollProxy, proxy) }
                .scrollBounceBehavior(.basedOnSize)
        }
    }
}
