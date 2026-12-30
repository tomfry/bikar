import SwiftUI
import UIKit
import BikarCore
import BikarApp

/// The top of a page Bikar draws itself (the workouts, the maps, a ride's results): its title in the app's own type, and
/// the way out. A page opened over the home screen closes with Done, on the right; a page opened from another page goes
/// back with the arrow, on the left (`back`). These pages draw this instead of the system's bar, so they look like the
/// rest of Bikar.
struct PageHeader: View {
    let title: String
    var subtitle: String?
    var done = tr("Done")
    /// A page opened from another: an arrow back at the start of the header, and no Done.
    var back = false
    /// A button or menu of the page's own, at the end of the header (a workout's Share).
    var accessory: AnyView?
    let onDone: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if back { BackButton(action: onDone) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title.uppercased(with: Localizer.shared.locale))
                    .font(Theme.display(24))
                    .foregroundStyle(Theme.sunset)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("page-\(title)")
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle.uppercased(with: Localizer.shared.locale))
                        .font(Theme.mono(10, .bold)).labelTracking(2)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 8)
            accessory
            if !back { DoneButton(title: done, action: onDone) }
        }
        .padding(.horizontal, Space.page)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Theme.bg.opacity(0.94))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.neon.opacity(0.4)).frame(height: 1) }
    }
}

/// The way out of a full-screen page: a lime capsule in the app's type, like its other big buttons, and big enough
/// to hit without looking. Escape does the same on a keyboard.
struct DoneButton: View {
    var title = tr("Done")
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark").font(.system(size: 12 * Theme.textScale, weight: .black))
                Text(title.uppercased(with: Localizer.shared.locale)).font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Capsule().fill(Theme.lime))
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: Theme.lime.opacity(0.45), radius: 10)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel(title)
        .accessibilityIdentifier("done")
    }
}

/// Back to the page this one was opened from: an arrow at the start of its header. Escape does the same on a keyboard,
/// and so does a swipe from the edge, which the system stops when its own bar is hidden.
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward").font(.system(size: 17, weight: .black))
                .foregroundStyle(Theme.cyan)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.faint))
                .overlay(Circle().strokeBorder(Theme.cyan.opacity(0.45)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel(tr("Back", comment: "The button that goes back from a page. Under 10 characters."))
        .accessibilityIdentifier("back")
        .background(SwipeBack())
    }
}

/// Keeps the swipe back from the screen's edge working on a page whose system bar is hidden.
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) {}

    final class Finder: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = Gate.shared
        }
    }

    /// Lets the swipe begin only with a page to go back to: on the first page it would leave the stack stuck. Kept for
    /// good, as the recogniser holds its delegate weakly and outlives the page that set it.
    final class Gate: NSObject, UIGestureRecognizerDelegate {
        static let shared = Gate()
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            ((g.view?.next as? UINavigationController)?.viewControllers.count ?? 0) > 1
        }
    }
}
