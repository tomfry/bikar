import SwiftUI
import BikarApp

/// A popup in Bikar's own look, in place of the system alert (which on the Mac is a grey translucent box).
///
///     .bikarDialog("End this ride?", isPresented: $confirmEnd, message: "Saving keeps it in your history.") {
///         BikarDialogButton("End and save", role: .primary) { … }
///         BikarDialogButton("Discard ride", role: .destructive) { … }
///         BikarDialogButton("Keep riding", role: .cancel) {}
///     }
///
/// Return presses the primary button and Escape the cancel one. Tapping outside the card cancels.
struct BikarDialogButton: Identifiable {
    enum Role { case primary, destructive, cancel, plain }

    let title: String
    let role: Role
    let action: () -> Void
    var id: String { title }

    init(_ title: String, role: Role = .plain, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }
}

@resultBuilder enum BikarDialogBuilder {
    static func buildExpression(_ button: BikarDialogButton) -> [BikarDialogButton] { [button] }
    static func buildBlock(_ parts: [BikarDialogButton]...) -> [BikarDialogButton] { parts.flatMap { $0 } }
    // So a dialog can offer different buttons in different cases.
    static func buildEither(first: [BikarDialogButton]) -> [BikarDialogButton] { first }
    static func buildEither(second: [BikarDialogButton]) -> [BikarDialogButton] { second }
    static func buildOptional(_ part: [BikarDialogButton]?) -> [BikarDialogButton] { part ?? [] }
}

extension View {
    func bikarDialog(_ title: String, isPresented: Binding<Bool>, message: String? = nil,
                     @BikarDialogBuilder buttons: () -> [BikarDialogButton]) -> some View {
        modifier(BikarDialogModifier(title: title, message: message, isPresented: isPresented, buttons: buttons()))
    }
}

private struct BikarDialogModifier: ViewModifier {
    let title: String
    let message: String?
    @Binding var isPresented: Bool
    let buttons: [BikarDialogButton]

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.62)
                        .ignoresSafeArea()
                        .onTapGesture { dismiss(running: buttons.first { $0.role == .cancel }) }
                        .accessibilityHidden(true)
                    BikarDialogCard(title: title, message: message, buttons: buttons) { dismiss(running: $0) }
                        .padding(24)
                        .transition(.calm(.scale(scale: 0.92).combined(with: .opacity)))
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: isPresented)
    }

    private func dismiss(running button: BikarDialogButton?) {
        isPresented = false
        button?.action()
    }
}

private struct BikarDialogCard: View {
    let title: String
    let message: String?
    let buttons: [BikarDialogButton]
    let tapped: (BikarDialogButton) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(title.inCapitals)
                .font(Theme.display(24))
                .foregroundStyle(Theme.sunset)
                .multilineTextAlignment(.center)
                .shadow(color: Theme.magenta.opacity(0.5), radius: 10)
                .padding(.bottom, message == nil ? 22 : 10)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .font(Theme.body(15, .medium))
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 22)
            }
            VStack(spacing: 10) {
                ForEach(buttons) { button in
                    DialogButton(button: button) { tapped(button) }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(maxWidth: 400)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Theme.bg2, Theme.panel], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Theme.magenta.opacity(0.8), Theme.violet.opacity(0.3), Theme.cyan.opacity(0.5)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
        )
        .shadow(color: Theme.magenta.opacity(0.35), radius: 30)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// One of the dialog's buttons (also used by the status file's messages, `AppStatusViews`).
struct DialogButton: View {
    let button: BikarDialogButton
    let action: () -> Void

    var body: some View {
        let base = Button(action: action) {
            Text(button.title.inCapitals)
                .font(Theme.mono(15, button.role == .primary ? .black : .bold))
                .labelTracking(1)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .foregroundStyle(foreground)
                .background(background)
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(button.title)
        .accessibilityIdentifier(button.title)

        switch button.role {
        case .primary: base.keyboardShortcut(.defaultAction)
        case .cancel: base.keyboardShortcut(.cancelAction)
        default: base
        }
    }

    private var foreground: Color {
        switch button.role {
        case .primary: .black
        case .destructive: Theme.magenta
        case .cancel: Theme.cyan
        case .plain: .white
        }
    }

    @ViewBuilder private var background: some View {
        switch button.role {
        case .primary:
            Capsule().fill(Theme.sunset).shadow(color: Theme.magenta.opacity(0.5), radius: 12)
        case .destructive:
            Capsule().fill(Theme.magenta.opacity(0.12)).overlay(Capsule().strokeBorder(Theme.magenta.opacity(0.7), lineWidth: 1.5))
        case .cancel:
            Capsule().fill(Theme.cyan.opacity(0.08)).overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6), lineWidth: 1.5))
        case .plain:
            Capsule().fill(Theme.faint).overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        }
    }
}
