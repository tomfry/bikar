import UIKit
import BikarCore
import BikarApp
import BikarEngine

/// What each app does first at launch, before its model is made and before anything is drawn: starts the engine, and
/// gives the app's logic (BikarApp, which imports no UIKit) what it asks of the device's screens (`AppPlatform`).
@MainActor
public enum AppShell {
    public static func start() {
        // The engine's models read their pictures through it (BikarEngine's `Engine.start`).
        Engine.start()
        TextSize.shared.follow()
        // UIKit's views (navigation bars, text fields) mirror for Arabic, Urdu and Persian as SwiftUI's do.
        AppPlatform.mirror = { rightToLeft in
            UIView.appearance().semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        }
        // Every window's layout direction, through its scene's traits: sheets and covers take theirs from the window,
        // not from the SwiftUI environment of the view that presents them.
        AppPlatform.mirrorWindows = { rightToLeft in
            let direction: UITraitEnvironmentLayoutDirection = rightToLeft ? .rightToLeft : .leftToRight
            // Set, never read: reading an override that was never set is an assertion in UIKit.
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.traitOverrides.layoutDirection = direction
            }
        }
        AppPlatform.canOpen = { UIApplication.shared.canOpenURL($0) }
        AppPlatform.open = { UIApplication.shared.open($0) }
        AppPlatform.isTablet = { UIDevice.current.userInterfaceIdiom == .pad }
        AppPlatform.releaseModels = { ModelLibrary.release() }
        // The ride's figures on its screenshots, as the ride screen draws them (PhotoCaption).
        AppPlatform.caption = { PhotoCaption.overlay($0, width: $1, height: $2) }
    }
}
