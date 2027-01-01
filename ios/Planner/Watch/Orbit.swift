import SwiftUI

/// The phone's Focus clock, pared down for the wrist: rings of minutes and seconds turn past a pill that reads the time
/// left, tonight's moon sits in the middle, and a fuse burns round the edge as the session goes.
struct Orbit: View, Animatable {
    /// Seconds left. Animatable, so picking other minutes turns the dial to them.
    var left: Double
    let total: Double
    let now: Date
    let idle, running, dimmed, sparkling: Bool
    /// Play or pause, shown in place of the moon.
    let glyph: String?

    var animatableData: Double {
        get { left }
        set { left = newValue }
    }

    /// Room around the dial for the sparks.
    static let margin = 14.0

    var body: some View {
        Canvas { canvas, size in
            let radius = min(size.width, size.height) / 2 - Self.margin
            canvas.translateBy(x: size.width / 2, y: size.height / 2)
            rings(canvas, radius)
            pill(canvas, radius)
            if let glyph {
                canvas.draw(Text(Image(systemName: glyph)).font(.system(size: radius * 0.2)).foregroundStyle(running ? Color.ink2 : .accent), at: .zero)
            } else { moon(canvas, radius * 0.13) }
            fuse(canvas, radius)
        }
        .padding(-Self.margin)
    }

    private var shown: Int { Int(left.rounded(.up)) }
    private var dim: Double { dimmed ? 0.55 : 1 }

    private func at(_ angle: Double, _ radius: Double) -> CGPoint { CGPoint(x: cos(angle) * radius, y: sin(angle) * radius) }

    /// Brightest beside the pill, gone on the far side.
    private func light(_ angle: Double) -> Double {
        let x = min(1, max(0, (cos(angle) + 1) / (1 - 0.5.squareRoot())))
        return (0.12 + 0.88 * pow((1 + cos(angle)) / 2, 1.7)) * x * x * (3 - 2 * x) * dim
    }

    /// Fades a mark out as it slides under the pill.
    private func clear(_ angle: Double, _ ring: Double, _ half: Double, _ radius: Double) -> Double {
        guard cos(angle) > 0 else { return 1 }
        return min(1, max(0, (abs(sin(angle) * ring) - radius * 0.14 - half) / (half * 1.4)))
    }

    private func rings(_ canvas: GraphicsContext, _ radius: Double) {
        let minuteRing = radius * 0.46, secondRing = radius * 0.78
        // The minutes turn over just after the pill changes; before a session they follow the value being picked.
        let base = shown / 60, since = Double(base * 60 + 59) - left, turn = max(0, 1 - since / 0.7)
        let minute = dimmed ? (left / 60).rounded(.up) : idle ? left / 60 : Double(base) + turn * turn * (3 - 2 * turn)
        for i in max(0, Int(minute) - 6)...(Int(minute) + 6) {
            let angle = (Double(i) - minute) / 12 * 2 * .pi
            guard abs(angle) < .pi else { continue }
            let shade = light(angle) * clear(angle, minuteRing, radius * 0.045, radius)
            guard shade > 0.02 else { continue }
            canvas.draw(Text(String(format: "%02d", i)).font(.system(size: radius * 0.145, weight: .medium, design: .rounded))
                .foregroundStyle(Color.ink.opacity(shade)), at: at(angle, minuteRing))
        }
        guard !dimmed else { return }
        let second = left.truncatingRemainder(dividingBy: 60)
        for i in 0..<60 {
            let angle = (Double(i) - second) / 60 * 2 * .pi, point = at(angle, secondRing)
            if i % 5 == 0 {
                let shade = light(angle) * clear(angle, secondRing, radius * 0.06, radius)
                guard shade > 0.02 else { continue }
                canvas.draw(Text(String(format: "%02d", i)).font(.system(size: radius * 0.1, design: .rounded))
                    .foregroundStyle(Color.ink2.opacity(shade)), at: point)
            } else {
                let shade = light(angle) * clear(angle, secondRing, radius * 0.02, radius), dot = radius * 0.011
                guard shade > 0.02 else { continue }
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - dot, y: point.y - dot, width: dot * 2, height: dot * 2)),
                            with: .color(.ink2.opacity(shade * 0.75)))
            }
        }
    }

    private func pill(_ canvas: GraphicsContext, _ radius: Double) {
        let height = radius * 0.29, start = radius * (dimmed ? 0.24 : 0.29), end = radius * (dimmed ? 0.71 : 0.94)
        let shape = Path(roundedRect: CGRect(x: start, y: -height / 2, width: end - start, height: height), cornerRadius: height / 2)
        canvas.fill(shape, with: .color(.black))
        if !dimmed { for width in [7.0, 4.5] { canvas.stroke(shape, with: .color(.accent.opacity(0.13)), lineWidth: width) } }
        canvas.stroke(shape, with: .color(.accent.opacity(dim)), lineWidth: 1.5)
        let quiet = !idle && !running
        // With the wrist down the screen updates once a minute, so seconds would be wrong.
        let minutes = dimmed ? "\(Int((left / 60).rounded(.up)))′" : String(format: "%02d", shown / 60)
        canvas.draw(Text(minutes).font(.system(size: radius * 0.215, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(quiet ? Color.ink2 : .white), at: CGPoint(x: radius * (dimmed ? 0.48 : 0.465), y: 0))
        if !dimmed {
            canvas.draw(Text(String(format: "%02d", shown % 60)).font(.system(size: radius * 0.155, weight: .medium, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.accent), at: CGPoint(x: radius * 0.765, y: 0))
        }
    }

    private func moon(_ canvas: GraphicsContext, _ radius: Double) {
        let disc = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        canvas.fill(disc, with: .color(Color(rgb: 0x16130f)))
        canvas.stroke(disc, with: .color(.ink.opacity(0.14)), lineWidth: 1)
        let phase = (Double(Lunar.of(Day.key(now)).day - 1) + Double(Calendar.current.component(.hour, from: now)) / 24) / 29.53
        let side = phase < 0.5 ? 1.0 : -1.0, bulge = cos(2 * .pi * phase)
        var lit = Path()
        for i in 0...24 {
            let angle = Double(i) / 24 * .pi - .pi / 2, point = CGPoint(x: side * cos(angle) * radius, y: sin(angle) * radius)
            if i == 0 { lit.move(to: point) } else { lit.addLine(to: point) }
        }
        for i in 0...24 {
            let angle = .pi / 2 - Double(i) / 24 * .pi
            lit.addLine(to: CGPoint(x: side * bulge * cos(angle) * radius, y: sin(angle) * radius))
        }
        canvas.fill(lit, with: .color(Color(rgb: 0xf0e4ce).opacity(0.92 * dim)))
    }

    private func fuse(_ canvas: GraphicsContext, _ radius: Double) {
        let ring = radius - 1.5, top = -Double.pi / 2, burnt = idle ? 0 : min(1, max(0, 1 - left / total)), head = top + burnt * 2 * .pi
        func arc(_ from: Double, _ to: Double) -> Path {
            Path { $0.addArc(center: .zero, radius: ring, startAngle: .radians(from), endAngle: .radians(to), clockwise: false) }
        }
        canvas.stroke(arc(head + (idle ? 0 : 0.03), top + 2 * .pi), with: .color(Color(rgb: 0xd6c4a8).opacity(0.42 * dim)),
                      style: StrokeStyle(lineWidth: 2, dash: [2.2, 1.5]))
        guard !idle else { return }
        canvas.stroke(arc(top, head), with: .color(.accent.opacity(0.24)), lineWidth: 1.6)
        var glow = canvas
        glow.blendMode = .plusLighter
        let trail = min(head - top, 0.5), steps = 14
        for i in 0..<steps {
            let t = Double(i) / Double(steps)
            glow.stroke(arc(head - trail * (t + 1 / Double(steps)), head - trail * t),
                        with: .color(Color(red: 1, green: (150 - t * 90) / 255, blue: (60 - t * 40) / 255).opacity((1 - t) * (1 - t) * 0.9 * dim)),
                        lineWidth: 2.6 - t)
        }
        let tip = at(head, ring), clock = now.timeIntervalSinceReferenceDate
        if sparkling {
            for i in 0..<38 {
                let span = 0.2 + 0.45 * Self.chance(i, 0, 0), beat = clock / span + Self.chance(i, 1, 0), round = Int(beat), age = (beat - Double(round)) * span
                let angle = head - .pi / 2 + (Self.chance(i, 2, round) - 0.5) * 2.6, speed = radius * (0.3 + 0.95 * Self.chance(i, 3, round))
                let fade = 1 - age / span, slow = 1 - 0.7 * age
                let vx = cos(angle) * speed, vy = sin(angle) * speed - radius * 0.2
                let point = CGPoint(x: tip.x + vx * age * slow, y: tip.y + vy * age * slow + radius * 0.8 * age * age)
                let back = min(age, 0.04)
                var line = Path()
                line.move(to: point)
                line.addLine(to: CGPoint(x: point.x - vx * back, y: point.y - (vy + radius * 1.6 * age) * back))
                glow.stroke(line, with: .color(Color(red: 1, green: (140 + 115 * fade) / 255, blue: (60 + 160 * fade * fade) / 255).opacity(fade)),
                            lineWidth: 0.5 + 0.6 * fade)
            }
        }
        let flare = sparkling ? 0.8 + 0.4 * Self.chance(7, 4, Int(clock * 15)) : 0.55, size = radius * 0.12 * flare
        glow.fill(Path(ellipseIn: CGRect(x: tip.x - size, y: tip.y - size, width: size * 2, height: size * 2)),
                  with: .radialGradient(Gradient(stops: [
                    .init(color: Color(red: 1, green: 0.98, blue: 0.92).opacity(min(1, 0.95 * flare) * dim), location: 0),
                    .init(color: Color(red: 1, green: 0.78, blue: 0.43).opacity(0.7 * flare * dim), location: 0.18),
                    .init(color: .accent.opacity(0.28 * flare * dim), location: 0.5), .init(color: .accent.opacity(0), location: 1),
                  ]), center: tip, startRadius: 0, endRadius: size))
        canvas.fill(Path(ellipseIn: CGRect(x: tip.x - 1.4, y: tip.y - 1.4, width: 2.8, height: 2.8)), with: .color(.white.opacity(dimmed ? 0.7 : 1)))
    }

    /// The same number for the same spark every time, so nothing has to be remembered between frames.
    private static func chance(_ a: Int, _ b: Int, _ c: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: a &* 73_856_093 ^ b &* 19_349_663 ^ c &* 83_492_791) &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((x ^ (x >> 31)) >> 11) / Double(1 << 53)
    }
}
