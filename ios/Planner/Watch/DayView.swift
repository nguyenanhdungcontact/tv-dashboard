import SwiftUI

struct DayView: View {
    let store: Store

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { time in list(Day.key(time.date)) }
                .navigationTitle("Hôm nay")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { withAnimation { store.tab = .focus } } label: {
                            Image(systemName: "timer").foregroundStyle(store.timer.idle ? Color.ink2 : .accent)
                        }
                        .tint(Color.white.opacity(0.15)).accessibilityLabel("Tập trung")
                    }
                }
        }
    }

    private func list(_ today: String) -> some View {
        let data = store.data
        let open = data?.open(on: today) ?? [], late = data?.overdue(before: today) ?? [], done = data?.finished(on: today) ?? []
        return List {
            Button { store.dictate() } label: {
                Label("Đọc để thêm việc", systemImage: "mic.fill").font(.headline).foregroundStyle(.black)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(RoundedRectangle(cornerRadius: 22).fill(Color.accent))
            .handGestureShortcut(.primaryAction)

            if store.offline || store.waiting > 0 {
                Label(store.waiting > 0 ? "\(store.waiting) thay đổi chờ gửi" : "Đang mất mạng",
                      systemImage: store.offline ? "wifi.slash" : "arrow.triangle.2.circlepath")
                    .font(.caption2).foregroundStyle(Color.ink2).listRowBackground(Color.clear)
            }
            if data == nil {
                Text(store.offline ? "Cần có mạng cho lần mở đầu tiên." : "Đang lấy dữ liệu…").foregroundStyle(Color.ink2)
            } else if open.isEmpty {
                Text(done.isEmpty ? "Hôm nay chưa có việc nào." : "Hôm nay xong hết rồi").foregroundStyle(Color.ink2)
                    .listRowBackground(Color.clear)
            }
            Section { ForEach(open) { row($0) } }
            if !late.isEmpty {
                Section("Trễ") { ForEach(late) { row($0, late: Day.between($0.date ?? today, today)) } }
            }
            if !done.isEmpty {
                Section("Xong \(done.count)") { ForEach(done) { row($0) } }
            }
        }
    }

    private func row(_ item: PlannerData.Item, late: Int? = nil) -> some View {
        let color = store.data?.color(of: item).map { Color(rgb: $0) } ?? .ink2
        return Button { store.set(item, done: !item.done) } label: {
            HStack(spacing: 10) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).lineLimit(3).strikethrough(item.done).foregroundStyle(item.done ? Color.ink3 : .ink)
                    if let late { Text("trễ \(late) ngày").font(.caption2).foregroundStyle(Color.rose) }
                }
            }
        }
        .accessibilityValue(item.done ? "Đã xong" : "Chưa xong")
    }
}
