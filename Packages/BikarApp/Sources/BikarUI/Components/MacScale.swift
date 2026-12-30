import SwiftUI
import UIKit
import BikarApp

/// On the Mac the interface grows with the window, as a game's would: everything is laid out at an
/// iPad-sized logical size and scaled up to fill the window, drawn at the scaled-up resolution so text and
/// lines stay sharp. A window up to the size of an 11-inch iPad in landscape isn't scaled; a bigger one scales
/// everything up (to at most 3×). The layouts (`Room`) go by the logical size, so a narrow window still gets the
/// phone's.
///
/// The window, the ride screens and the sheets are separate UIKit presentations, so each one's content is
/// wrapped (`.macScaled()`), and sheets take `sheetSizing(page:)`, which grows the sheet by the same factor.
/// On iPhone and iPad none of this applies.
@MainActor @Observable
final class MacScale {
    static let shared = MacScale()

    /// The window's current scale (1 on iPhone and iPad) and size in the app's points, for sizing sheets.
    private(set) var factor: CGFloat = 1
    private(set) var window: CGSize = .zero

    /// The logical size a window has to outgrow before it scales: an 11-inch iPad in landscape, in the app's
    /// points (909 × 631 Mac points, as the Mac draws the iPad interface at 77%).
    nonisolated static let reference = CGSize(width: 1180, height: 820)
    nonisolated static let maximum: CGFloat = 3

    /// The scale for a window this size (in the app's points): as big as fits both ways, never below 1.
    nonisolated static func factor(for window: CGSize) -> CGFloat {
        guard window.width > 0, window.height > 0 else { return 1 }
        return min(max(1, min(window.width / reference.width, window.height / reference.height)), maximum)
    }

    fileprivate func update(_ factor: CGFloat, window: CGSize) {
        if abs(self.factor - factor) > 0.001 { self.factor = factor }
        if abs(self.window.width - window.width) + abs(self.window.height - window.height) > 1 { self.window = window }
    }
}

extension View {
    /// Mac: lays this out at the window's logical size and scales it up to fill (see `MacScale`). Wrap the
    /// window's content and each full-screen cover's and sheet's; elsewhere it does nothing.
    @ViewBuilder func macScaled() -> some View {
        #if targetEnvironment(macCatalyst)
        MacScaledView(content: self)
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct MacScaledView<Content: View>: View {
    let content: Content

    var body: some View {
        MacScaledHost(content: content, windowFactor: MacScale.shared.factor).ignoresSafeArea()
    }
}

/// Hosts the content in a hosting controller of its own, laid out at the logical size, transformed up by
/// the scale, and told the display is that much denser (`traitOverrides.displayScale`), so it's drawn at
/// the size it's shown rather than blown up from a smaller drawing. UIKit's hit-testing goes through the
/// transform, so clicks, drags and the scroll wheel land where they look.
private struct MacScaledHost<Content: View>: UIViewControllerRepresentable {
    let content: Content
    /// The main window's scale, for a sheet (on the Mac a sheet is a window of its own).
    let windowFactor: CGFloat

    func makeUIViewController(context: Context) -> MacScaledController { MacScaledController() }

    func updateUIViewController(_ controller: MacScaledController, context: Context) {
        controller.show(AnyView(content), environment: context.environment, windowFactor: windowFactor)
    }
}

final class MacScaledController: UIViewController {
    private let host = MacScaledHostingController(rootView: AnyView(EmptyView()))
    private var content = AnyView(EmptyView())
    private var environment = EnvironmentValues()
    private var windowFactor: CGFloat = 1
    private var displayScale: CGFloat = 0
    /// The window's safe area (the title bar's strip), in logical points.
    private var safeArea = EdgeInsets()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        host.safeAreaChanged = { [weak self] in self?.view.setNeedsLayout() }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    /// The content takes the environment it's placed in (the app model, dismiss, the scene phase…), as
    /// a hosting controller of its own wouldn't otherwise; only the display scale is its own.
    /// SwiftUI calls this only when the content's inputs or its environment change (a few times as a screen
    /// appears, not as the ride ticks: the content observes the app model itself).
    func show(_ content: AnyView, environment: EnvironmentValues, windowFactor: CGFloat) {
        self.content = content
        self.environment = environment
        if windowFactor != self.windowFactor {
            self.windowFactor = windowFactor
            view.setNeedsLayout()
        }
        render()
    }

    private func render() {
        var env = environment
        if displayScale > 0 { env.displayScale = displayScale }
        host.rootView = AnyView(content.environment(\.self, env).safeAreaPadding(safeArea))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let s: CGFloat
        if let window = view.window, window.windowScene?.session.role != .windowApplication {
            // A sheet, in a window of its own: it scales with the window it's over (and is sized to match).
            s = windowFactor
        } else {
            // The window's content, or a ride covering it: the window's size sets the scale, for its sheets too.
            let window = view.window?.bounds.size ?? size
            s = MacScale.factor(for: window)
            Task { @MainActor in MacScale.shared.update(s, window: window) }
        }
        host.view.bounds = CGRect(x: 0, y: 0, width: size.width / s, height: size.height / s)
        host.view.center = CGPoint(x: size.width / 2, y: size.height / 2)
        host.view.transform = CGAffineTransform(scaleX: s, y: s)
        // UIKit doesn't pass the safe area (the title bar's strip) into a transformed view, so it's added
        // to the content's, in logical points, less whatever does come through (all of it unscaled).
        let safe = view.safeAreaInsets, got = host.view.safeAreaInsets
        let wanted = EdgeInsets(top: max(0, safe.top / s - got.top), leading: max(0, safe.left / s - got.left),
                                bottom: max(0, safe.bottom / s - got.bottom), trailing: max(0, safe.right / s - got.right))
        var changed = false
        if abs(wanted.top - safeArea.top) + abs(wanted.leading - safeArea.leading) + abs(wanted.bottom - safeArea.bottom)
            + abs(wanted.trailing - safeArea.trailing) > 0.25 {
            safeArea = wanted
            changed = true
        }
        // Drawn at a quarter step at or above the scale, so a live resize doesn't redraw everything at
        // every pixel.
        let screen = view.window?.screen.scale ?? traitCollection.displayScale
        let display = screen * (s * 4).rounded(.up) / 4
        if display != displayScale {
            displayScale = display
            host.traitOverrides.displayScale = display
            changed = true
        }
        if changed { render() }
    }
}

private final class MacScaledHostingController: UIHostingController<AnyView> {
    var safeAreaChanged: (() -> Void)?

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        safeAreaChanged?()
    }
}
#endif

#if targetEnvironment(macCatalyst)
/// A sheet on the Mac: the iPad's form or page size, grown by the window's scale, so its content (laid out
/// at the logical size by `macScaled()`) looks as it would on an iPad that size.
struct MacSheetSizing: ViewModifier {
    let page: Bool

    func body(content: Content) -> some View {
        let scale = MacScale.shared
        content.presentationSizing(MacScaledSizing(page: page, scale: scale.factor, window: scale.window))
    }
}

private struct MacScaledSizing: PresentationSizing {
    let page: Bool
    let scale: CGFloat
    /// The main window, which the sheet stays inside (the iPad's page size is taller than most Mac windows).
    let window: CGSize

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        let base = page ? PagePresentationSizing.page.proposedSize(for: root, context: context)
                        : FormPresentationSizing.form.proposedSize(for: root, context: context)
        let maxWidth = window.width > 0 ? window.width - 80 : .infinity
        let maxHeight = window.height > 0 ? window.height - 100 : .infinity
        return ProposedViewSize(width: base.width.map { min($0 * scale, maxWidth) },
                                height: base.height.map { min($0 * scale, maxHeight) })
    }
}
#endif
