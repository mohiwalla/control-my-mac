import AppKit

// Input-transparent cursor overlay view using the exact verified animation timings and glow.
@MainActor final class AgentPointer: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private let arrow = CALayer()
    private let artwork = CALayer()
    private let pulse = CAShapeLayer()
    var viewport = SIMD2<Double>(1440, 900)
    private var target: SIMD2<Double>?
    var persistent = false

    func resizeViewport(to size: SIMD2<Double>) {
        if let target { self.target = target / viewport * size }
        viewport = size
    }

    func finish() {
        fade?.cancel()
        arrow.removeAnimation(forKey: "thinking")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.opacity = 0
        pulse.removeAllAnimations()
        CATransaction.commit()
        if !reduce {
            let exit = CABasicAnimation(keyPath: "opacity")
            exit.fromValue = 1
            exit.toValue = 0
            exit.duration = 0.25
            arrow.add(exit, forKey: "fade")
        }
    }

    private var fade: Task<Void, Never>?
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private static func makeFallbackArtworkImage() -> CGImage? {
        // Original Retina vector fallback (23x24pt @2x = 46x48px) when no custom cursor PNG is installed next to the binary.
        let scale = 2.0
        let width = Int(23 * scale)
        let height = Int(24 * scale)
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Flip to top-left origin and scale to 23x24pt coordinates
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Chunky rounded pointer pointing up-left with tip hotspot at (4.5, 3.8)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 5.5, y: 4.5))
        path.addLine(to: CGPoint(x: 18.8, y: 10.2))
        path.addLine(to: CGPoint(x: 12.6, y: 12.4))
        path.addLine(to: CGPoint(x: 9.8, y: 18.8))
        path.closeSubpath()

        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(4.4)
        ctx.strokePath()

        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()

        return ctx.makeImage()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        let binDir = Bundle.main.executableURL!.deletingLastPathComponent()
        let candidates = [
            binDir.appendingPathComponent("cursor-chat.png"),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".local/share/control-my-mac/cursor/cursor-chat.png"),
        ]
        var loaded: CGImage?
        for url in candidates {
            if let img = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                loaded = img
                break
            }
        }

        let glow = NSColor(srgbRed: 0.2, green: 156.0 / 255, blue: 1, alpha: 1).cgColor
        artwork.contents = loaded ?? Self.makeFallbackArtworkImage()
        artwork.bounds = CGRect(x: 0, y: 0, width: 23, height: 24)
        // Pin the actual pointing tip (4.5, 3.8 in 23x24pt) to (0, 0) so the click point,
        // white ripple center, rotation pivot, and press squash all anchor at the tip.
        artwork.anchorPoint = CGPoint(x: 4.5 / 23.0, y: 3.8 / 24.0)
        artwork.position = .zero
        artwork.setAffineTransform(CGAffineTransform(rotationAngle: 44 * .pi / 180))
        artwork.shadowColor = glow
        artwork.shadowOpacity = 0.9
        artwork.shadowOffset = .zero
        artwork.shadowRadius = 6

        arrow.addSublayer(artwork)
        arrow.shadowColor = glow
        arrow.shadowOpacity = 0.48
        arrow.shadowRadius = 15
        arrow.shadowOffset = .zero
        arrow.opacity = 0

        pulse.path = CGPath(ellipseIn: CGRect(x: -15, y: -15, width: 30, height: 30), transform: nil)
        pulse.fillColor = nil
        pulse.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        pulse.lineWidth = 2
        pulse.opacity = 0

        layer?.addSublayer(pulse)
        layer?.addSublayer(arrow)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    private func project(_ p: SIMD2<Double>) -> CGPoint {
        CGPoint(x: p.x * bounds.width / viewport.x, y: p.y * bounds.height / viewport.y)
    }

    private func transform(_ pose: CursorPose) -> CATransform3D {
        let axis = pose.axis * .pi / 180
        return CATransform3DMakeAffineTransform(
            CGAffineTransform(rotationAngle: axis)
                .scaledBy(x: 1, y: pose.squash)
                .rotated(by: (pose.rotation * .pi / 180) - axis)
                .scaledBy(x: pose.width, y: 1)
        )
    }

    override func layout() {
        super.layout()
        guard let target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.position = project(target)
        pulse.position = arrow.position
        pulse.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }

    private func animate(_ key: String, values: [Any], duration: Double) {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.duration = duration
        animation.calculationMode = .linear
        arrow.add(animation, forKey: key)
    }

    func move(to point: CGPoint) -> TimeInterval {
        fade?.cancel()
        let end = SIMD2(point.x, point.y) * viewport
        let start = target ?? SIMD2(0.58, 0.55) * viewport
        let appearing = arrow.opacity == 0
        let frames = reduce ? [] : CursorPose.frames(from: start, to: end, bounds: viewport)
        let duration = Double(frames.count) / 60
        target = end
        arrow.removeAllAnimations()
        pulse.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.position = project(end)
        pulse.position = arrow.position
        arrow.transform = transform(CursorPose(point: end))
        arrow.opacity = 1
        CATransaction.commit()
        if !reduce {
            let travel = [CursorPose(point: start)] + frames
            if duration > 0 {
                animate("position", values: travel.map { NSValue(point: project($0.point)) }, duration: duration)
            }
            // Two decaying wiggle cycles after the spring settles.
            var poses = travel
            for tick in 1...85 {
                let t = Double(tick) / 60
                let angle = 12.5 * sin(t / 0.66 * 2 * .pi) * sin(min(1, t / 1.41) * .pi)
                poses.append(CursorPose(point: end, rotation: -44 + angle))
            }
            animate("transform", values: poses.map { NSValue(caTransform3D: transform($0)) }, duration: Double(poses.count - 1) / 60)
            if appearing {
                let entry = CABasicAnimation(keyPath: "opacity")
                entry.fromValue = 0
                entry.toValue = 1
                entry.duration = 0.25
                arrow.add(entry, forKey: "appear")
            }
        }
        if persistent {
            if !reduce {
                // Keep the tip fixed. A small alternating tilt repeats between actions.
                let idle = CAKeyframeAnimation(keyPath: "transform")
                idle.values = [0.0, -4.0, 3.5, -1.5, 0.0, 0.0].map { angle in
                    NSValue(caTransform3D: transform(CursorPose(point: end, rotation: -44 + angle)))
                }
                idle.keyTimes = [0, 0.16, 0.38, 0.56, 0.72, 1]
                idle.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 5)
                idle.beginTime = arrow.convertTime(CACurrentMediaTime(), from: nil) + duration + 1.45
                idle.duration = 3.2
                idle.repeatCount = .infinity
                arrow.add(idle, forKey: "thinking")
            }
            return duration
        }
        fade = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration + 3)) } catch { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.25)
            self?.arrow.opacity = 0
            CATransaction.commit()
        }
        return duration
    }

    func click() {
        if !reduce {
            let press = CAKeyframeAnimation(keyPath: "transform.scale")
            press.values = [1, 0.8, 0.8, 1]
            press.keyTimes = [0, 0.46, 0.54, 1]
            press.duration = 0.26
            artwork.add(press, forKey: "press")
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.25
            grow.toValue = 1.5
            grow.duration = 0.6
            grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pulse.add(grow, forKey: "grow")
        }
        let flash = CABasicAnimation(keyPath: "opacity")
        flash.fromValue = 1
        flash.toValue = 0
        flash.duration = 0.6
        flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulse.add(flash, forKey: "flash")
    }
}
