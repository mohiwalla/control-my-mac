import Foundation

// All motion is evaluated in viewport pixels.
private typealias V = SIMD2<Double>
private func length(_ v: V) -> Double { hypot(v.x, v.y) }
private func unit(_ v: V) -> V { length(v) < 0.001 ? V(1, 0) : v / length(v) }
private func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y }
private func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
private let heading = V(sin(-44 * Double.pi / 180), -cos(-44 * Double.pi / 180))

private struct Cubic {
    let a, b, c, d: V
    init(_ a: V, _ b: V, _ c: V, _ d: V) { self.a = a; self.b = b; self.c = c; self.d = d }
    func sample(_ t: Double) -> (V, V) {
        let u = 1 - t
        // In small typed steps: older Swift compilers give up on the one-line form.
        let w0: Double = u * u * u, w1: Double = 3 * u * u * t, w2: Double = 3 * u * t * t, w3: Double = t * t * t
        var point: V = a * w0
        point += b * w1
        point += c * w2
        point += d * w3
        let s0: Double = 3 * u * u, s1: Double = 6 * u * t, s2: Double = 3 * t * t
        var tangent: V = (b - a) * s0
        tangent += (c - b) * s1
        tangent += (d - c) * s2
        return (point, tangent)
    }
}

private struct Flight {
    let curves: [Cubic]
    let response: Double
    init(from start: V, to end: V, bounds: V) {
        let distance = length(end - start), axis = unit(end - start)
        let reach = clamp(distance * 0.41960295031576633, 48, 640)
        let landing = clamp(distance * 0.15, 48, 640)
        func handle(_ point: V, _ direction: V, _ size: Double) -> V {
            var span = size
            for i in 0..<2 {
                let limit = direction[i] < 0 ? 0 : bounds[i]
                span = min(span, (limit - point[i]) / direction[i])
            }
            return point + direction * max(0, span)
        }
        let first = handle(start, heading, reach), last = handle(end, -heading, landing)
        var choices = [
            [Cubic(start, first, last, end)],
            [Cubic(start, handle(start, heading, reach * 0.65), handle(end, -heading, landing * 0.65), end)],
        ]
        let normal = V(-axis.y, axis.x)
        let side = dot(normal, heading) >= 0 ? normal : -normal
        let center = (start + end) * 0.5 + heading * (reach * 0.16)
        for height in [0.55, 0.8, 1.05] {
            for flow in [0.65, 1.0, 1.35] {
                let offset = axis * (flow * clamp(distance * 0.5783555327868779, 38, 440))
                for sign in [1.0, -1.0] {
                    let mid = center + side * (sign * height * clamp(distance * 0.2765523188064277, 50, 520))
                    choices.append([Cubic(start, first, mid - offset, mid), Cubic(mid, mid + offset, last, end)])
                }
            }
        }
        // Prefer routes inside the margin. Near an edge keep the smoothest available route.
        func inside(_ p: V) -> Bool { p.x >= 20 && p.y >= 20 && p.x <= bounds.x - 20 && p.y <= bounds.y - 20 }
        let reverse = clamp((-dot(axis, heading) - 0.08) / 0.92)
        var best = Double.infinity, selected = choices[0], period = 0.0, foundInside = false
        for path in choices {
            var prev = start, safe = inside(start), angle: Double?
            var total = 0.0, turn = 0.0, energy = 0.0, peak = 0.0
            for curve in path {
                for i in 1...24 {
                    let p = curve.sample(Double(i) / 24).0
                    let delta = p - prev, span = length(delta)
                    total += span
                    safe = safe && inside(p)
                    if span > 0.01 {
                        let next = atan2(delta.y, delta.x)
                        if let angle {
                            let change = abs((next - angle).remainder(dividingBy: 2 * .pi))
                            turn += change
                            energy += change * change
                            peak = max(peak, change)
                        }
                        angle = next
                    }
                    prev = p
                }
            }
            let excess = max(0, total / max(1, distance) - 1)
            let arc = path.count == 2
            let cost = total + excess * 320 + energy * 140 + peak * 180 + turn * 18 + (arc ? 45 : 0)
            guard safe != foundInside ? safe : cost < best else { continue }
            foundInside = safe
            selected = path
            best = cost
            let effort = clamp(excess / 0.55) * 0.42 + clamp(turn / (1.4 * .pi)) * 0.38 + clamp(energy / 1.25) * 0.2
            let base = 0.42 + clamp((total - 180) / 760) * 0.22 + effort * 0.12 + reverse * 0.28
            period = clamp((base + (arc ? 0.04 : 0)) * 0.7 * (arc ? 0.9 : 1), 0.12, 2.2)
        }
        curves = selected
        response = period
    }
    func sample(_ t: Double) -> (V, V) {
        let scaled = clamp(t) * Double(curves.count)
        let i = min(Int(scaled), curves.count - 1)
        return curves[i].sample(scaled - Double(i))
    }
}

private struct Spring {
    var value: Double
    var speed = 0.0, force = 0.0, elapsed = 0.0, simulated = 0.0
    init(_ x: Double) { value = x }
    mutating func step(_ goal: Double, _ period: Double, _ damping: Double, angle: Bool = false) {
        let dest = angle ? value + (goal - value).remainder(dividingBy: 360) : goal
        let frequency = 2 * Double.pi / period
        let stiffness = min(frequency * frequency, 28800)
        let drag = 2 * damping * sqrt(stiffness)
        // Fixed 240 Hz integrator and 60 Hz presentation clock.
        elapsed += 1.0 / 60
        while simulated < elapsed {
            simulated += 1.0 / 240
            let v = speed + force / 480
            value += v / 240
            force = stiffness * (dest - value) - drag * v
            speed = v + force / 480
        }
        if max(abs(speed), abs(force)) <= 0.06 && (dest == 0 || abs(dest - value) <= abs(dest) * 0.01) {
            value = dest
        }
    }
}

struct CursorPose {
    var point: SIMD2<Double>
    var rotation = -44.0, axis = 0.0, squash = 1.0, width = 1.0

    static func frames(from start: SIMD2<Double>, to end: SIMD2<Double>, bounds: SIMD2<Double>) -> [CursorPose] {
        let delta = end - start, distance = length(delta)
        if distance < 0.5 { return [] }
        let flight = distance > 196 ? Flight(from: start, to: end, bounds: bounds) : nil
        let direction = unit(delta)
        let lean = clamp(dot(direction, V(0.75, -0.62)), -1, 1) * 70
        let axisAngle = atan2(direction.y, direction.x) * 180 / .pi
        let response = flight.map { clamp($0.response * 0.18, 0.035, 0.12) } ?? 0.19
        var x = Spring(start.x), y = Spring(start.y), progress = Spring(0)
        var rotation = Spring(-44), axis = Spring(0), tilt = Spring(0), squash = Spring(1), width = Spring(1)
        var result: [CursorPose] = []
        for _ in 0..<120 {
            let previous = V(x.value, y.value)
            progress.step(1, flight?.response ?? 0.19, flight == nil ? 0.94 : 0.9)
            let (target, tangent) = flight?.sample(progress.value) ?? (end, heading)
            x.step(target.x, response, 0.9)
            y.step(target.y, response, 0.9)
            let p = V(x.value, y.value)
            let angle = length(tangent) < 0.001 ? -44 : atan2(tangent.y, tangent.x) * 180 / .pi + 90
            rotation.step(angle, 0.12, 0.9, angle: true)
            axis.step(flight == nil ? axisAngle : 0, 0.12, 0.9, angle: true)
            let fraction = clamp(dot(p - start, delta) / (distance * distance))
            let hump = flight == nil ? sin(fraction * .pi) : 0
            tilt.step(lean * hump, 0.055, 0.82)
            squash.step(1 - 0.15 * hump, 0.12, 0.86)
            width.step(flight == nil ? 1 : clamp(1 - length(p - previous) * 60 / 5500, 0.65, 1), 0.2, 0.85)
            if (flight == nil ? fraction : progress.value) >= 0.999 && abs(progress.speed) < 0.01 &&
                length(target - p) <= 0.85 && max(abs(x.speed), abs(y.speed)) <= 12 {
                break
            }
            result.append(CursorPose(point: p, rotation: rotation.value + tilt.value, axis: axis.value, squash: squash.value, width: width.value))
        }
        result.append(CursorPose(point: end))
        return result
    }
}
