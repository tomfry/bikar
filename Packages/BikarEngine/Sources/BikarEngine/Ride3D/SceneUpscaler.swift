import Metal
#if canImport(MetalFX)
import MetalFX
#endif
import QuartzCore
import SceneKit
import Synchronization
import UIKit
import BikarCore

/// The ride's scene drawn below the screen's resolution and brought up to it with MetalFX's spatial scaler.
///
/// Without it, SceneKit draws into a drawable of the render scale's size (`BudgetedSCNView`) and Core Animation
/// stretches that over the view: two or three screen pixels to each one drawn, every edge and every letter on a sign
/// smeared across them. Here SceneKit's own renderer (`SCNRenderer`) draws the same scene, with the same delegate and
/// camera, into a colour texture of the render scale's size, anti-aliased, on a thread of its own at the display's
/// pace; the spatial scaler brings it up to the screen's pixels, finding the edges in it and sharpening them, straight
/// into the drawable of a Metal layer the size of the view (`display`). The ride's view stays the SCNView everything
/// else talks to: it hands its scene, delegate and camera to `renderer` and answers what's asked of it from here (where
/// a point is on screen, a snapshot). Where the render scale reaches the screen's, the picture is copied across as
/// drawn.
final class SceneUpscaler: NSObject, @unchecked Sendable {
    /// Whether the ride view draws through it: on a GPU that can run the spatial scaler (`supports`), where the level
    /// renders below the screen's resolution (`belowScreen`). `-bikar-metalfx on` draws through it even where the level
    /// renders at the screen's own, and `off` never.
    @MainActor static func wanted(belowScreen: Bool) -> Bool {
        if LaunchFlags.metalFX == false { return false }
        guard supports(MTLCreateSystemDefaultDevice()) else { return false }
        return LaunchFlags.metalFX == true || belowScreen
    }

    /// Whether a GPU can run MetalFX's spatial scaler: Apple's chips can, an Intel Mac's can't, and the simulator has no
    /// MetalFX at all.
    static func supports(_ device: MTLDevice?) -> Bool { device.map(Scaler.supports) ?? false }

    /// SceneKit's renderer, drawing the ride's scene with its delegate and camera (set through the ride view).
    let renderer: SCNRenderer
    /// The view the upscaled picture is shown in, under the ride view's overlays.
    let display: Display
    /// Its layer, which the render thread takes its drawables from.
    private let layer: CAMetalLayer
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    /// The drawable's pixel format, and the colour texture's: what SceneKit's own view draws into.
    private let format: MTLPixelFormat = .bgra8Unorm_srgb
    private let depthFormat: MTLPixelFormat = .depth32Float

    /// What to draw, set on the main thread and read by the render thread each frame.
    struct Plan: Equatable, Sendable {
        /// The render scale's pixels, and the screen's.
        var input = SIMD2<Int>(0, 0)
        var output = SIMD2<Int>(0, 0)
        /// Samples a pixel: 1 without anti-aliasing.
        var samples = 1
        /// Its edges smoothed before it's brought up (`EdgeSmoothing`).
        var edges = false
        var framesPerSecond = 60
        /// The picture's numbers are P3's.
        var p3 = false
        /// On screen and the app in front: off, the render thread draws nothing.
        var shown = false
        var foreground = true
        /// The scaler couldn't be made for these sizes: the picture is shown as drawn, stretched by Core Animation.
        var unscaled = false
    }
    private let plan = Mutex(Plan())

    /// The textures a frame is drawn into, for one size and sample count (the render thread's alone).
    private struct Targets {
        let plan: Plan
        let colour: MTLTexture
        /// `colour` with its edges smoothed, where they are.
        let smoothed: MTLTexture?
        let multisample: MTLTexture?
        let depth: MTLTexture
        let scaler: Scaler?
        /// The scaler's own output, copied to the drawable, where the drawable can't take it directly.
        let output: MTLTexture?
    }
    private var targets: Targets?
    /// The edges' pass, made when it's first wanted (the render thread's alone).
    private var smoothing: MTLRenderPipelineState?
    private var linkRate = 0

    /// The last frame drawn, for a snapshot.
    private struct Drawn: @unchecked Sendable {
        let colour: MTLTexture
        let input: SIMD2<Int>
        let output: SIMD2<Int>
    }
    private let drawn = Mutex<Drawn?>(nil)

    private let stepper = Stepper()
    private var thread: Thread?
    private var observers: [NSObjectProtocol] = []

    /// nil where the GPU can't run the spatial scaler.
    @MainActor init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, Scaler.supports(device), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        renderer = SCNRenderer(device: device, options: nil)
        display = Display()
        layer = display.metalLayer
        super.init()
        renderer.isPlaying = true
        layer.device = device
        layer.pixelFormat = format
        // Colour-matched from sRGB, as SceneKit's own view's layer is, or from P3 (`setP3`).
        layer.colorspace = WideColour.space(.srgb)
        // The scaler writes the drawable, and a frame drawn at the screen's own resolution is copied into it.
        layer.framebufferOnly = false
        layer.isOpaque = true
        display.isOpaque = true
        display.isUserInteractionEnabled = false
        display.isAccessibilityElement = false
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.plan.withLock { $0.foreground = false }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.plan.withLock { $0.foreground = true }
            },
        ]
        start()
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        stop()
    }

    // MARK: Main thread

    /// The view's size and the scales it's drawn at: the render scale's pixels, brought up to the screen's.
    @MainActor func resize(points: CGSize, scale: CGFloat, screen: CGFloat) {
        layout = (points, scale, screen)
        let input = SIMD2(Int((points.width * scale).rounded()), Int((points.height * scale).rounded()))
        // At (or above) the screen's scale there's nothing to bring up: the picture is shown as drawn.
        let unscaled = scale >= screen - 0.01 || plan.withLock { $0.unscaled }
        let output = unscaled ? input : SIMD2(Int((points.width * screen).rounded()), Int((points.height * screen).rounded()))
        guard output.x > 0, output.y > 0 else { return }
        display.contentScaleFactor = CGFloat(output.x) / max(points.width, 1)
        let size = CGSize(width: output.x, height: output.y)
        if layer.drawableSize != size { layer.drawableSize = size }
        plan.withLock {
            $0.input = input
            $0.output = output
        }
    }
    /// The last size and scales given (`resize`).
    @MainActor private var layout: (points: CGSize, scale: CGFloat, screen: CGFloat)?

    @MainActor func setShown(_ shown: Bool) { plan.withLock { $0.shown = shown } }
    @MainActor func setSamples(_ samples: Int) { plan.withLock { $0.samples = samples } }
    @MainActor func setEdges(_ on: Bool) { plan.withLock { $0.edges = on } }
    @MainActor var edges: Bool { plan.withLock { $0.edges } }
    @MainActor func setFramesPerSecond(_ fps: Int) { plan.withLock { $0.framesPerSecond = fps } }
    /// The picture's numbers are P3's from now on, or sRGB's.
    @MainActor func setP3(_ p3: Bool) {
        plan.withLock { $0.p3 = p3 }
        layer.colorspace = WideColour.space(p3 ? .p3 : .srgb)
    }
    @MainActor var samples: Int { plan.withLock { $0.samples } }
    @MainActor var framesPerSecond: Int { plan.withLock { $0.framesPerSecond } }

    /// The pixels the scene is drawn at and shown at now (for the perf log).
    var sizes: (input: SIMD2<Int>, output: SIMD2<Int>) { plan.withLock { ($0.input, $0.output) } }

    /// The last frame as it's shown: brought up to the screen's pixels again from what was drawn (the drawable itself
    /// is gone once it's on screen). Waits for the GPU, which never waits for the main thread.
    @MainActor func snapshot() -> UIImage? { capture()?.image() }

    /// The last frame on its way from the GPU: asked for on the main thread, waited for wherever `image` is called.
    struct Capture: @unchecked Sendable {
        fileprivate let commands: MTLCommandBuffer
        fileprivate let buffer: MTLBuffer
        fileprivate let row: Int
        fileprivate let scale: CGFloat
        /// The layer's colours, sRGB or P3: the picture says which, so other apps read it right.
        fileprivate let space: CGColorSpace?
        /// Its size in pixels.
        let pixels: SIMD2<Int>

        /// Waits for the GPU and makes the picture. The texture's bytes are BGRA with sRGB's curve (P3's too), as a CGImage reads them.
        func image() -> UIImage? {
            commands.waitUntilCompleted()
            guard commands.status == .completed else { return nil }
            let data = Data(bytes: buffer.contents(), count: row * pixels.y)
            guard let provider = CGDataProvider(data: data as CFData), let space,
                  let image = CGImage(width: pixels.x, height: pixels.y, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                                      space: space,
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            return UIImage(cgImage: image, scale: scale, orientation: .up)
        }
    }

    /// Asks the GPU for the last frame (`Capture`), before the next is drawn over it, without waiting for it.
    @MainActor func capture() -> Capture? {
        guard let d = drawn.withLock({ $0 }), let cb = queue.makeCommandBuffer() else { return nil }
        var source = d.colour
        if d.output != d.input {
            guard let scaler = Scaler(d.input, d.output, format, device), let out = texture(d.output, usage: scaler.outputUsage) else {
                return nil
            }
            scaler.encode(d.colour, d.input, into: out, cb)
            source = out
        }
        let row = d.output.x * 4
        guard let buffer = device.makeBuffer(length: row * d.output.y, options: .storageModeShared),
              let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: source, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                  sourceSize: MTLSize(width: d.output.x, height: d.output.y, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * d.output.y)
        blit.endEncoding()
        cb.commit()
        return Capture(commands: cb, buffer: buffer, row: row, scale: display.contentScaleFactor, space: layer.colorspace, pixels: d.output)
    }

    /// Stops the render thread (the ride has closed); it lets go of the scene once the frame it's drawing is done.
    func stop() {
        guard let thread else { return }
        self.thread = nil
        stepper.perform(#selector(Stepper.finish), on: thread, with: nil, waitUntilDone: false)
    }

    // MARK: Render thread

    /// Runs the display link on a thread of its own, as SceneKit's view does: the main thread is the ride's.
    private func start() {
        stepper.owner = self
        let stepper = stepper
        let t = Thread {
            let link = CADisplayLink(target: stepper, selector: #selector(Stepper.step(_:)))
            link.add(to: .current, forMode: .default)
            stepper.link = link
            while !stepper.done { _ = RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        t.name = "com.bikar.scene-upscaler"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
    }

    /// The display link's target, holding the upscaler weakly (a link holds its target).
    private final class Stepper: NSObject, @unchecked Sendable {
        weak var owner: SceneUpscaler?
        var link: CADisplayLink?
        var done = false

        @objc func step(_ link: CADisplayLink) {
            guard let owner else { finish(); return }
            owner.frame(link)
        }

        @objc func finish() {
            link?.invalidate()
            link = nil
            done = true
        }
    }

    fileprivate func frame(_ link: CADisplayLink) {
        let p = plan.withLock { $0 }
        if p.framesPerSecond != linkRate {
            linkRate = p.framesPerSecond
            let f = Float(p.framesPerSecond)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, f), maximum: f, preferred: f)
        }
        guard p.shown, p.foreground, p.input.x > 0, p.input.y > 0, p.output.x >= p.input.x, p.output.y >= p.input.y else { return }
        // Animate for the intended refresh. nextDrawable can wait for GPU
        // work and its return time jitters even on a steady display link.
        let presentation = link.targetTimestamp
        autoreleasepool { draw(p, at: presentation) }
    }

    private func draw(_ p: Plan, at presentation: CFTimeInterval) {
        guard let drawable = layer.nextDrawable() else { return }
        // The layer is being resized: its drawables catch up with the plan in a frame.
        guard drawable.texture.width == p.output.x, drawable.texture.height == p.output.y,
              let t = targets(for: p, drawable: drawable.texture), let cb = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        let colour = pass.colorAttachments[0]!
        if let ms = t.multisample {
            colour.texture = ms
            colour.resolveTexture = t.colour
            colour.storeAction = .multisampleResolve
        } else {
            colour.texture = t.colour
            colour.storeAction = .store
        }
        colour.loadAction = .clear
        colour.clearColor = clearColour()
        pass.depthAttachment.texture = t.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = renderer.usesReverseZ ? 0 : 1
        pass.depthAttachment.storeAction = .dontCare
        renderer.render(atTime: presentation, viewport: CGRect(x: 0, y: 0, width: p.input.x, height: p.input.y),
                        commandBuffer: cb, passDescriptor: pass)
        var picture = t.colour
        if let to = t.smoothed, let smoothing {
            EdgeSmoothing.encode(smoothing, picture, into: to, cb)
            picture = to
        }
        let size = MTLSize(width: p.output.x, height: p.output.y, depth: 1)
        if let scaler = t.scaler {
            scaler.encode(picture, p.input, into: t.output ?? drawable.texture, cb)
            if let out = t.output, let blit = cb.makeBlitCommandEncoder() {
                blit.copy(from: out, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: size,
                          to: drawable.texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
                blit.endEncoding()
            }
        } else if let blit = cb.makeBlitCommandEncoder() {
            blit.copy(from: picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: size,
                      to: drawable.texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
            blit.endEncoding()
        }
        cb.present(drawable)
        if LaunchFlags.perf {
            let direct = t.scaler != nil && t.output == nil
            cb.addCompletedHandler { [weak self] cb in self?.note(cb, p, direct: direct) }
        }
        cb.commit()
        let shown = Drawn(colour: picture, input: p.input, output: p.output)
        drawn.withLock { $0 = shown }
    }

    /// The scene's background where it's a colour (the ride's sky at the horizon), which SceneKit's own view clears to
    /// and its renderer leaves to the pass: in linear light, as the texture stores it (the camera's effects, where it has
    /// them, take it from sRGB to the layer's colours with the rest).
    private func clearColour() -> MTLClearColor {
        let contents = renderer.scene?.background.contents as AnyObject?
        let p3 = plan.withLock { $0.p3 } && renderer.pointOfView?.camera?.wantsHDR != true
        if contents === background.contents, p3 == background.p3 { return background.clear }
        var clear = MTLClearColorMake(0, 0, 0, 1)
        let cg: CGColor? = if let c = contents as? UIColor { c.cgColor } else if let c = contents, CFGetTypeID(c) == CGColor.typeID {
            (c as! CGColor)
        } else { nil }
        if let space = CGColorSpace(name: p3 ? CGColorSpace.linearDisplayP3 : CGColorSpace.extendedLinearSRGB),
           let linear = cg?.converted(to: space, intent: .defaultIntent, options: nil)?.components, linear.count >= 4 {
            clear = MTLClearColorMake(Double(linear[0]), Double(linear[1]), Double(linear[2]), 1)
        }
        background = (contents, p3, clear)
        return clear
    }
    private var background: (contents: AnyObject?, p3: Bool, clear: MTLClearColor) = (nil, false, MTLClearColorMake(0, 0, 0, 1))

    /// For `-bikar-perf`: the GPU's time a frame (the scene and bringing it up), every five seconds.
    private let gpu = Mutex<(seconds: Double, frames: Int, since: Double)>((0, 0, 0))
    private func note(_ cb: MTLCommandBuffer, _ p: Plan, direct: Bool) {
        let now = CACurrentMediaTime()
        let line: String? = gpu.withLock {
            $0.seconds += cb.gpuEndTime - cb.gpuStartTime
            $0.frames += 1
            if $0.since == 0 { $0.since = now }
            guard now - $0.since >= 5 else { return nil }
            let average = $0.seconds / Double($0.frames) * 1000
            $0 = (0, 0, now)
            return String(format: "[metalfx] GPU %.1f ms a frame: drawn %dx%d at %d×, shown %dx%d%@", average, p.input.x, p.input.y,
                          p.samples, p.output.x, p.output.y, p.output == p.input ? " as drawn" : direct ? " (into the drawable)" : " (copied to the drawable)")
        }
        if let line { print(line) }
    }

    /// The textures for this plan: kept while its sizes and samples hold.
    private func targets(for p: Plan, drawable: MTLTexture) -> Targets? {
        if let t = targets, t.plan.input == p.input, t.plan.output == p.output, t.plan.samples == p.samples, t.plan.edges == p.edges { return t }
        targets = nil
        var scaler: Scaler?
        if p.output != p.input {
            guard let s = Scaler(p.input, p.output, format, device) else {
                // Never a black screen: shown as drawn from here, without the upscaler.
                plan.withLock { $0.unscaled = true }
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, let l = self.layout else { return }
                        self.resize(points: l.points, scale: l.scale, screen: l.screen)
                    }
                }
                return nil
            }
            scaler = s
        }
        let colourUsage: MTLTextureUsage = [.renderTarget, .shaderRead]
        guard let colour = texture(p.input, usage: colourUsage.union(scaler?.colourUsage ?? [])) else { return nil }
        let samples = p.samples > 1 && device.supportsTextureSampleCount(p.samples) ? p.samples : 1
        var multisample: MTLTexture?
        if samples > 1 {
            guard let ms = texture(p.input, usage: .renderTarget, samples: samples) else { return nil }
            multisample = ms
        }
        guard let depth = texture(p.input, format: depthFormat, usage: .renderTarget, samples: samples) else { return nil }
        var smoothed: MTLTexture?
        if p.edges {
            if smoothing == nil { smoothing = EdgeSmoothing.pipeline(device, format) }
            if smoothing != nil { smoothed = texture(p.input, usage: colourUsage.union(scaler?.colourUsage ?? [])) }
        }
        // The scaler writes the drawable directly where it can (private, with the usage it asks for); otherwise its own
        // texture, copied across.
        var output: MTLTexture?
        if let scaler, !(drawable.storageMode == .private && drawable.usage.contains(scaler.outputUsage)) {
            guard let o = texture(p.output, usage: scaler.outputUsage) else { return nil }
            output = o
        }
        let t = Targets(plan: p, colour: colour, smoothed: smoothed, multisample: multisample, depth: depth, scaler: scaler, output: output)
        targets = t
        return t
    }

    private func texture(_ size: SIMD2<Int>, format: MTLPixelFormat? = nil, usage: MTLTextureUsage, samples: Int = 1) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format ?? self.format, width: size.x, height: size.y, mipmapped: false)
        if samples > 1 {
            d.textureType = .type2DMultisample
            d.sampleCount = samples
        }
        d.usage = usage
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    /// MetalFX's spatial scaler for one input and output size. Where the SDK has no MetalFX (the simulator's) there's
    /// never one, and SceneKit draws the ride view itself.
    private struct Scaler {
        static func supports(_ device: MTLDevice) -> Bool {
            #if canImport(MetalFX)
            return MTLFXSpatialScalerDescriptor.supportsDevice(device)
            #else
            return false
            #endif
        }

        #if canImport(MetalFX)
        private let fx: MTLFXSpatialScaler

        init?(_ input: SIMD2<Int>, _ output: SIMD2<Int>, _ format: MTLPixelFormat, _ device: MTLDevice) {
            let d = MTLFXSpatialScalerDescriptor()
            d.inputWidth = input.x
            d.inputHeight = input.y
            d.outputWidth = output.x
            d.outputHeight = output.y
            d.colorTextureFormat = format
            d.outputTextureFormat = format
            // SceneKit's picture is tone-mapped and sRGB-encoded, as the screen shows it.
            d.colorProcessingMode = .perceptual
            guard let fx = d.makeSpatialScaler(device: device) else { return nil }
            self.fx = fx
        }

        /// The usage its input texture and its output texture need.
        var colourUsage: MTLTextureUsage { fx.colorTextureUsage }
        var outputUsage: MTLTextureUsage { fx.outputTextureUsage }

        /// Brings `size` pixels of `colour` up to the whole of `output`.
        func encode(_ colour: MTLTexture, _ size: SIMD2<Int>, into output: MTLTexture, _ cb: MTLCommandBuffer) {
            fx.colorTexture = colour
            fx.inputContentWidth = size.x
            fx.inputContentHeight = size.y
            fx.outputTexture = output
            fx.encode(commandBuffer: cb)
        }
        #else
        init?(_ input: SIMD2<Int>, _ output: SIMD2<Int>, _ format: MTLPixelFormat, _ device: MTLDevice) { nil }
        var colourUsage: MTLTextureUsage { [] }
        var outputUsage: MTLTextureUsage { [] }
        func encode(_ colour: MTLTexture, _ size: SIMD2<Int>, into output: MTLTexture, _ cb: MTLCommandBuffer) {}
        #endif
    }

    /// The view the upscaled picture is shown in: a Metal layer at the screen's resolution.
    final class Display: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
        var metalLayer: CAMetalLayer {
            guard let l = layer as? CAMetalLayer else { preconditionFailure("SceneUpscaler.Display's layer is a CAMetalLayer") }
            return l
        }
    }
}
