import SwiftUI

/// The countdown: a dial of sixty ticks that burns down around the time left. Before a session it makes room for the
/// minutes; once started it grows into the exact centre of the screen. The two buttons sit in the corners the dial leaves
/// free, and show for a moment after a tap or a raised wrist.
struct FocusView: View {
    let store: Store
    let style: Store.Tab
    @State private var crown = 1.0
    @State private var picking = false
    @State private var discarding = false
    @State private var awake = true
    /// Changes whenever the buttons should show again, which restarts their time on screen.
    @State private var wakes = 0
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let timer = store.timer
        GeometryReader { screen in
            let size = screen.size, full = min(size.width, size.height) - 12, small = full * 0.81
            ZStack {
                if !timer.idle { Color.black.onTapGesture { wakes += 1 } }
                if let done = store.finished { finished(done) } else {
                    TimelineView(schedule(timer)) { time in
                        dial(timer, left: timer.remaining(at: time.date), size: timer.idle ? small : full, now: time.date)
                    }
                    .position(x: size.width / 2, y: timer.idle ? 20 + small / 2 : size.height / 2)
                    if timer.idle {
                        choices(timer).frame(width: size.width - 4, height: 30).position(x: size.width / 2, y: size.height - 41)
                            .transition(.opacity.combined(with: .offset(y: 16)))
                    } else { corners(timer) }
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .animation(.spring(duration: 0.7, bounce: 0.18), value: timer.idle)
        .animation(.easeInOut(duration: 0.35), value: showsButtons)
        .focusable(shown && timer.idle && store.finished == nil)
        .digitalCrownRotation($crown, from: 0, through: Double(FocusTimer.choices.count - 1), by: 1, sensitivity: .low)
        .onChange(of: crown) { store.pick(minutes: FocusTimer.choices[Int(crown.rounded())]) }
        .onAppear { crown = Double(FocusTimer.choices.firstIndex(of: timer.minutes) ?? 1); wakes += 1 }
        .onChange(of: timer.minutes) { crown = Double(FocusTimer.choices.firstIndex(of: timer.minutes) ?? 1) }
        .onChange(of: store.tab) { if shown { wakes += 1 } }
        .onChange(of: dimmed) { if !dimmed { wakes += 1 } }
        .onChange(of: timer.running) { wakes += 1 }
        .task(id: wakes) {
            awake = true
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { awake = false }
        }
        .sheet(isPresented: $picking) { picker }
        .confirmationDialog("Bỏ phiên này?", isPresented: $discarding) {
            Button("Bỏ, không tính", role: .destructive) { store.resetFocus() }
            Button("Làm tiếp", role: .cancel) {}
        }
    }

    private var showsButtons: Bool { !dimmed && (awake || store.timer.paused) }

    /// This page is the one on screen.
    private var shown: Bool { store.tab == style }

    /// The fuse and the rings move all the time while someone is looking; otherwise once a second is enough.
    private func schedule(_ timer: FocusTimer) -> Beat {
        let live = style == .orbit && shown && timer.running && !dimmed && !still
        return Beat(anchor: timer.end ?? .now, step: live ? 1 / 30 : timer.running ? 1 : 60)
    }

    private func dial(_ timer: FocusTimer, left: Double, size: Double, now: Date) -> some View {
        Button {
            if timer.running, !showsButtons { wakes += 1 } else if timer.running { store.pauseFocus() } else { store.startFocus() }
        } label: {
            Group {
                if style == .orbit {
                    Orbit(left: left, total: timer.total, now: now, idle: timer.idle, running: timer.running, dimmed: dimmed,
                          sparkling: timer.running && !dimmed && !still,
                          glyph: timer.idle || showsButtons ? (timer.running ? "pause.fill" : "play.fill") : nil)
                        .animation(.spring(duration: 0.8, bounce: 0.1), value: timer.minutes)
                } else { ticks(timer, left: left, scale: size / 133) }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(!timer.running ? "Bắt đầu" : showsButtons ? "Tạm dừng" : "Hiện nút")
        .accessibilityValue(FocusTimer.clock(left))
        .handGestureShortcut(.primaryAction, isEnabled: shown)
    }

    private func ticks(_ timer: FocusTimer, left: Double, scale: Double) -> some View {
        ZStack {
            Ticks(part: left / timer.total, lit: !timer.idle, dimmed: dimmed)
            ZStack {
                Text(timer.title ?? "Tập trung").font(.system(size: 11 * scale)).foregroundStyle(Color.ink2)
                    .lineLimit(1).frame(maxWidth: 84 * scale).offset(y: -31 * scale)
                // With the wrist down the screen updates once a minute, so seconds would be wrong.
                Text(dimmed && timer.running ? "\(Int((left / 60).rounded(.up)))′" : FocusTimer.clock(left))
                    .font(.system(size: 38 * scale, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(timer.paused ? Color.ink2 : .ink).contentTransition(.numericText(countsDown: true))
                    .frame(maxWidth: 98 * scale)
                Image(systemName: timer.running ? "pause.fill" : "play.fill").font(.system(size: 13 * scale))
                    .foregroundStyle(timer.running ? Color.ink3 : .accent)
                    .opacity(timer.idle || showsButtons ? 1 : 0).offset(y: 31 * scale)
            }
        }
    }

    private func corners(_ timer: FocusTimer) -> some View {
        HStack {
            corner("xmark", "Bỏ phiên", .ink2) {
                if store.focusedMinutes > 0 { discarding = true } else { store.resetFocus() }
            }
            Spacer()
            corner("checkmark", "Xong sớm", .accent) { store.finishFocusEarly() }
        }
        .padding(.horizontal, 6).padding(.bottom, 6)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .opacity(showsButtons ? 1 : 0).scaleEffect(showsButtons ? 1 : 0.9, anchor: .bottom)
        .allowsHitTesting(showsButtons).accessibilityHidden(!showsButtons)
        .transition(.opacity)
    }

    private func corner(_ icon: String, _ name: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
                .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.12))).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }

    private func choices(_ timer: FocusTimer) -> some View {
        HStack(spacing: 0) {
            ForEach(FocusTimer.choices, id: \.self) { minutes in
                Button { crown = Double(FocusTimer.choices.firstIndex(of: minutes)!) } label: {
                    Text("\(minutes)").font(.system(size: 15, weight: timer.minutes == minutes ? .semibold : .regular))
                        .foregroundStyle(timer.minutes == minutes ? Color.accent : .ink3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .accessibilityLabel("\(minutes) phút")
            }
            Button { picking = true } label: {
                Image(systemName: timer.task == nil ? "scope" : "checklist.checked").font(.system(size: 15))
                    .foregroundStyle(timer.task == nil ? Color.ink3 : .accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .accessibilityLabel("Chọn việc")
        }
        .buttonStyle(.plain)
    }

    private func finished(_ done: FocusTimer) -> some View {
        let today = store.focusToday
        return VStack(spacing: 4) {
            Text("\(done.minutes)′").font(.system(size: 44, weight: .light)).foregroundStyle(Color.accent)
            Text(done.title ?? "Xong phiên tập trung").font(.system(size: 14)).foregroundStyle(Color.ink).lineLimit(2)
                .multilineTextAlignment(.center)
            Text("Hôm nay \(today.count) phiên · \(today.minutes) phút").font(.system(size: 12)).foregroundStyle(Color.ink2)
            Spacer(minLength: 4)
            HStack {
                Button("Tiếp") { store.startFocus() }
                if done.task != nil { Button("Xong việc") { store.dismissFinished(taskDone: true) }.tint(.accent) }
                else { Button("Nghỉ") { store.dismissFinished() } }
            }
            .font(.system(size: 14)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .padding(.top, 42)
        .padding(.bottom, 16)  // clear of the page dots
        .contentShape(Rectangle())
        .onTapGesture { store.dismissFinished() }
    }

    private var picker: some View {
        let today = Day.key(.now), open = (store.data?.open(on: today) ?? []) + (store.data?.overdue(before: today) ?? [])
        return List {
            row("Không gắn việc", on: store.timer.task == nil) { store.pick(task: nil) }
            ForEach(open) { item in row(item.title, on: store.timer.task == item.id) { store.pick(task: item) } }
        }
        .navigationTitle("Tập trung vào")
    }

    private func row(_ title: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button { pick(); picking = false } label: {
            HStack {
                Text(title).lineLimit(2)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(Color.accent) }
            }
        }
    }
}

/// Steps counted from the moment the timer ends, so the seconds change on time.
struct Beat: TimelineSchedule {
    let anchor: Date
    let step: Double

    func entries(from start: Date, mode: Mode) -> AnyIterator<Date> {
        let step = mode == .lowFrequency ? max(1, step) : step
        var next = anchor.addingTimeInterval((start.timeIntervalSince(anchor) / step).rounded(.down) * step)
        return AnyIterator {
            defer { next += step }
            return next
        }
    }
}

/// Sixty fine marks; the ones still ahead are lit.
struct Ticks: View {
    let part: Double
    let lit, dimmed: Bool

    var body: some View {
        Canvas { canvas, size in
            let radius = min(size.width, size.height) / 2, count = Int((part * 60).rounded(.up))
            for i in 0..<60 {
                let angle = Double(i) / 60 * 2 * .pi - .pi / 2, on = lit && i < count, edge = on && i == count - 1
                let inner = radius * (edge ? 0.81 : 0.865)
                var mark = Path()
                mark.move(to: CGPoint(x: size.width / 2 + cos(angle) * inner, y: size.height / 2 + sin(angle) * inner))
                mark.addLine(to: CGPoint(x: size.width / 2 + cos(angle) * (radius - 1), y: size.height / 2 + sin(angle) * (radius - 1)))
                let color = edge ? Color.ink : on ? Color.accent : lit ? Color.white.opacity(0.14) : Color.white.opacity(0.3)
                canvas.stroke(mark, with: .color(color.opacity(dimmed ? 0.6 : 1)), style: StrokeStyle(lineWidth: edge ? 2 : 1.5, lineCap: .round))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
