import SwiftUI

/// The countdown: a dial of sixty ticks that burns down around the time left. Everything else stays out of the way.
struct FocusView: View {
    let store: Store
    @State private var crown = 1.0
    @State private var picking = false
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let timer = store.timer
        VStack(spacing: 6) {
            if let done = store.finished { finished(done) } else {
                TimelineView(.periodic(from: timer.end ?? .now, by: timer.running ? 1 : 60)) { time in
                    dial(timer, left: timer.remaining(at: time.date))
                }
                controls(timer)
            }
        }
        .padding(.top, 20)  // the dial reaches up beside the clock
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
        .focusable(timer.idle && store.finished == nil)
        .digitalCrownRotation($crown, from: 0, through: Double(FocusTimer.choices.count - 1), by: 1, sensitivity: .low)
        .onChange(of: crown) { store.pick(minutes: FocusTimer.choices[Int(crown.rounded())]) }
        .onAppear { crown = Double(FocusTimer.choices.firstIndex(of: timer.minutes) ?? 1) }
        .sheet(isPresented: $picking) { picker }
    }

    private func dial(_ timer: FocusTimer, left: Double) -> some View {
        Button { timer.running ? store.pauseFocus() : store.startFocus() } label: {
            ZStack {
                Ticks(part: left / timer.total, lit: !timer.idle, dimmed: dimmed)
                VStack(spacing: 2) {
                    Text(timer.title ?? "Tập trung").font(.system(size: 11)).foregroundStyle(Color.ink2)
                        .lineLimit(1).frame(maxWidth: 88)
                    // With the wrist down the screen updates once a minute, so seconds would be wrong.
                    Text(dimmed && timer.running ? "\(Int((left / 60).rounded(.up)))′" : FocusTimer.clock(left))
                        .font(.system(size: 38, weight: .light)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(timer.paused ? Color.ink2 : .ink).contentTransition(.numericText(countsDown: true))
                        .frame(maxWidth: 98)
                    Image(systemName: timer.running ? "pause.fill" : "play.fill").font(.system(size: 13))
                        .foregroundStyle(timer.running ? Color.ink3 : .accent).opacity(dimmed ? 0 : 1)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(timer.running ? "Tạm dừng" : "Bắt đầu")
        .accessibilityValue(FocusTimer.clock(left))
        .handGestureShortcut(.primaryAction)
    }

    @ViewBuilder private func controls(_ timer: FocusTimer) -> some View {
        HStack(spacing: 0) {
            if timer.idle {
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
            } else if timer.paused {
                Button { store.resetFocus() } label: {
                    Label("Bỏ phiên này", systemImage: "arrow.counterclockwise").font(.system(size: 13))
                        .foregroundStyle(Color.ink2).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
        .frame(height: 30)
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
        .padding(.top, 14)
        .padding(.bottom, 12)  // clear of the page dots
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

/// Sixty fine marks; the ones still ahead are lit.
struct Ticks: View {
    let part: Double
    let lit, dimmed: Bool

    var body: some View {
        Canvas { canvas, size in
            let radius = min(size.width, size.height) / 2, count = Int((part * 60).rounded(.up))
            for i in 0..<60 {
                let angle = Double(i) / 60 * 2 * .pi - .pi / 2, on = lit && i < count, edge = on && i == count - 1
                let inner = radius - (edge ? 13 : 9)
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
