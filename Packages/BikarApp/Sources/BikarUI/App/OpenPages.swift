import SwiftUI
import UIKit
import BikarCore
import BikarApp

/// The pages and sheets open over the home screen that `AppModel` doesn't know of. The home screen's map and backdrop
/// stop drawing under them (on a Mac, and round an iPad's sheet, the home screen stays on screen), and they're closed
/// when a link or a file brings another page.
@MainActor @Observable
final class OpenPages {
    static let shared = OpenPages()

    /// The workouts page and the training plan's: kept here rather than by the home screen's cards that open them, which
    /// go when the window is resized to the other layout.
    var workouts = false
    var plan = false
    /// The workout pages open on top of the menu (`-bikar-workout-open <id>` opens one at launch, for testing).
    var workoutPath: [Workout] = LaunchFlags.value("-bikar-workout-open").flatMap(Workout.find).map { [$0] } ?? []
    /// One of the home screen's own sheets, "What's today's ride?", and the full-screen map.
    var sheet = false
    var choosing = false
    var fullMap = false
    /// Goes up when every sheet should close: views that keep their own watch it.
    private(set) var closings = 0

    /// Something's over the home screen, so nothing on it needs to move.
    func cover(_ app: AppModel) -> Bool { app.homeIsCovered || workouts || plan || sheet || choosing || fullMap }

    /// Opens a link or a map file (`AppModel.open`). One page goes before the next comes, or the second never shows: what's
    /// open is closed first, and the new page waits until it has gone.
    func open(_ url: URL, app: AppModel) {
        guard Self.closesPages(for: url, app: app) else { return app.open(url) }
        closings += 1
        workouts = false
        plan = false
        app.summary = nil
        app.mapsOpen = false
        MapView.closeFullMap()
        Task {
            // Three seconds at most: then it's tried whatever is still there.
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(50))
                if !Self.isPresenting { break }
            }
            app.open(url)
        }
    }

    /// Whether opening this shows a page of its own over what's open now. Not in the middle of a ride (it's left alone),
    /// nor for a link that isn't one, nor a map file the page already open asks about itself.
    static func closesPages(for url: URL, app: AppModel) -> Bool {
        guard app.ride == nil, app.mpRide == nil, isPresenting else { return false }
        if url.isFileURL { return app.privateRace == nil && !app.mapsOpen }
        guard let link = RaceLink.parse(url) else { return false }
        return app.privateRace == nil && PrivateCode.read(link: link) != .invalid
    }

    /// Whether any page or sheet is up over the home screen.
    private static var isPresenting: Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }
}
