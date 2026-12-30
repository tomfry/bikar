import SceneKit
import BikarModelKit

extension SCNView {
    /// `prepare(_:completionHandler:)` that keeps the view alive until SceneKit has finished with it.
    ///
    /// SceneKit's prepare uploads the objects on a background queue of its own, through the view's renderer, but
    /// doesn't keep the view. Close a view while one is in flight (Street View or the map, closed while its tiles
    /// and scenery are still streaming in; the end of a ride) and the queue messages a freed view and the app
    /// crashes: `-[SCNRenderer colorPixelFormat]` on `com.apple.scenekit.prepareQueue`. Here the completion holds
    /// the view, and lets it go on the main thread, where a view must be freed.
    public func prepareKeepingAlive(_ objects: [Any], completion: @escaping @MainActor (Bool) -> Void) {
        prepare(objects) { [self] ok in
            Task { @MainActor in
                completion(ok)
                withExtendedLifetime(self) {}
            }
        }
    }
}
