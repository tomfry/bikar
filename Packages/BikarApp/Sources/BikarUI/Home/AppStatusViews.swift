import SwiftUI
import BikarCore
import BikarApp

// What the status file on bikar.app has to say, on the home screen (BikarApp/Services/AppStatus.swift): a welcome, an
// update to download, or, below the oldest supported version, a screen that asks you to update before you ride.

extension View {
    /// Checks bikar.app at launch, in the background, and shows what it says over the home screen. Never over a
    /// ride: a message waits for the ride and its results to close.
    func appStatusPrompts() -> some View { modifier(AppStatusPrompts()) }
}

private struct AppStatusPrompts: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let status = app.status
        // The check starts under the startup screen, but what it finds waits for that to have gone (`Startup`).
        let started = Startup.shared.finished
        let busy = !started || app.ride != nil || app.mpRide != nil || app.summary != nil
        content
            .overlay {
                ZStack {
                    if started, let offer = status.required {
                        UpdateRequiredView(offer: offer) { await status.check(bypassCDN: true) }
                            .transition(.opacity)
                    } else if !busy, let prompt = status.prompts.first {
                        StatusPromptOverlay(prompt: prompt) { status.dismiss(prompt) }
                            .id(prompt.id)
                            .transition(.opacity)
                    }
                }
                .animation(.snappy(duration: 0.22), value: status.required)
                .animation(.snappy(duration: 0.22), value: status.prompts.first)
                .animation(.snappy(duration: 0.22), value: started)
            }
            .task { status.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { status.refreshIfStale() }
            }
    }
}

// MARK: - Welcome and "Update available"

/// A message in the app's dialog style (`BikarDialog`): tapping outside closes it, as "Later" or "Let's ride" does.
private struct StatusPromptOverlay: View {
    let prompt: AppStatusService.Prompt
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            card.padding(24)
        }
    }

    @ViewBuilder private var card: some View {
        switch prompt {
        case .welcome(let w):
            StatusCard(title: w.title, identifier: "welcomeMessage") {
                Text(w.body)
                    .font(Theme.body(15, .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } buttons: {
                if let link = w.link {
                    button(w.linkTitle, .plain) { openURL(link); close() }
                }
                button(tr("Let's ride", comment: "A welcome message from bikar.app: the button that closes it."), .primary, action: close)
            }
        case .update(let offer):
            StatusCard(title: tr("Update available"), identifier: "updateAvailable") {
                VStack(spacing: 16) {
                    Text(offer.belowMinimum ? tr("Bikar \(offer.current.text) is no longer supported. Update to \(offer.latest.text) to keep riding.",
                                                 comment: "Update available: %1$@ is this version (0.9.1), %2$@ the new one.")
                                            : offer.versionLine)
                        .font(Theme.body(15, .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    WhatsNewList(lines: offer.whatsNew)
                }
            } buttons: {
                button(offer.downloadTitle, .primary) { openURL(offer.download); close() }
                button(tr("Later", comment: "Update available: the button that puts the update off. Short."), .cancel, action: close)
            }
        }
    }

    private func button(_ title: String, _ role: BikarDialogButton.Role, action: @escaping () -> Void) -> DialogButton {
        DialogButton(button: BikarDialogButton(title, role: role, action: action), action: action)
    }
}

/// The dialog's card: a title in the sunset type, what it says (scrolling if it's long), then its buttons.
private struct StatusCard<Content: View, Buttons: View>: View {
    let title: String
    let identifier: String
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                message
                ScrollView { message }.scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 10) { buttons }
        }
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(maxWidth: 420)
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
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(.isModal)
    }

    private var message: some View {
        VStack(spacing: 0) {
            Text(title.uppercased(with: Localizer.shared.locale))
                .font(Theme.display(24))
                .foregroundStyle(Theme.sunset)
                .multilineTextAlignment(.center)
                .shadow(color: Theme.magenta.opacity(0.5), radius: 10)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            content.padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The release's "what's new" lines, if it has any.
private struct WhatsNewList: View {
    let lines: [String]

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("WHAT'S NEW").font(Theme.mono(11, .bold)).labelTracking(2).foregroundStyle(Theme.cyan)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "•").foregroundStyle(Theme.magenta)
                        Text(line).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Theme.body(14, .medium))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cyan.opacity(0.25)))
        }
    }
}

// MARK: - Update required

/// Below the oldest supported version: the whole home screen asks you to update, and can't be closed. A ride
/// already under way finishes first (its cover sits above this), and "Check again" reads the file straight from
/// bikar.app, in case it has changed.
private struct UpdateRequiredView: View {
    let offer: UpdateOffer
    let checkAgain: () async -> Void
    @Environment(\.openURL) private var openURL
    @State private var checking = false

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            RetroBackdrop()
                .frame(height: 360)
                .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
            ScrollView {
                VStack(spacing: 20) {
                    Wordmark(size: 48).padding(.top, 48)
                    Text("PLEASE UPDATE TO KEEP RIDING")
                        .font(Theme.display(26))
                        .foregroundStyle(Theme.sunset)
                        .multilineTextAlignment(.center)
                        .shadow(color: Theme.magenta.opacity(0.5), radius: 10)
                        .accessibilityAddTraits(.isHeader)
                    Text("This version of Bikar (\(offer.current.text)) is no longer supported. Bikar \(offer.latest.text) is ready for your \(offer.device.title).")
                        .font(Theme.body(16, .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    WhatsNewList(lines: offer.whatsNew)
                    download
                    if offer.device == .mac {
                        Text("It downloads in your browser. Open the disk image and drag Bikar into Applications to replace this version.")
                            .font(Theme.body(13, .medium))
                            .foregroundStyle(Theme.dim)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        Task {
                            checking = true
                            await checkAgain()
                            checking = false
                        }
                    } label: {
                        Text(checking ? "CHECKING…" : "CHECK AGAIN")
                            .font(Theme.mono(13, .bold))
                            .labelTracking(1)
                            .foregroundStyle(Theme.cyan)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 18)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(checking)
                    .accessibilityLabel("Check again")
                    .accessibilityIdentifier("Check again")
                    Text("You have \(offer.current.description). Bikar \((offer.minimum ?? offer.latest).text) or later is needed.")
                        .font(Theme.mono(11, .semibold))
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("updateRequired")
        .accessibilityAddTraits(.isModal)
    }

    private var download: some View {
        Button { openURL(offer.download) } label: {
            HStack(spacing: 10) {
                Image(systemName: offer.device == .mac ? "arrow.down.circle.fill" : "arrow.up.forward.app.fill")
                Text(offer.downloadTitle.inCapitals).lineLimit(1).minimumScaleFactor(0.6)
            }
            .font(Theme.mono(20, .black))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .foregroundStyle(.black)
            .background(Capsule().fill(Theme.sunset))
            .shadow(color: Theme.magenta.opacity(0.7), radius: 16)
        }
        .buttonStyle(PressScale())
        .keyboardShortcut(.defaultAction)
        .accessibilityLabel(offer.downloadTitle)
        .accessibilityIdentifier(offer.downloadTitle)
    }
}
