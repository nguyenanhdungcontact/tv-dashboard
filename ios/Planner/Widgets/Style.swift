import SwiftUI
import WidgetKit

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let accent = Color(rgb: 0xff6b2c), gold = Color(rgb: 0xe7b75f), rose = Color(rgb: 0xe0798a)
    static let ink = Color(rgb: 0xf3ede6), ink2 = Color(rgb: 0xa59d94), ink3 = Color(rgb: 0x857d74)
}

extension View {
    /// Black with a faint ember in the corner, like the app.
    func ground() -> some View {
        containerBackground(for: .widget) {
            ZStack {
                Color.black
                RadialGradient(colors: [Color.accent.opacity(0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 210)
            }
        }
    }
    func number(_ size: CGFloat, _ weight: Font.Weight = .light) -> some View {
        font(.system(size: size, weight: weight)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
}

struct Caps: View {
    let text: String
    var color = Color.accent
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.2)
            .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
    }
}

struct Diamond: View {
    let color: Int
    var body: some View {
        Rectangle().fill(Color(rgb: color)).frame(width: 6, height: 6).rotationEffect(.degrees(45)).widgetAccentable()
    }
}

struct TaskLine: View {
    let item: PlannerData.Item
    let data: PlannerData
    var late: Int?
    var size: CGFloat = 13
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(data.color(of: item).map { Color(rgb: $0) } ?? .ink3).frame(width: 6, height: 6).widgetAccentable()
            Text(item.title).font(.system(size: size)).foregroundStyle(Color.ink).lineLimit(1).privacySensitive()
            if let late {
                Spacer(minLength: 4)
                Text("trễ \(late)d").font(.system(size: size - 2)).foregroundStyle(Color.rose).fixedSize()
            }
        }
    }
}

struct EventLine: View {
    let event: PlannerData.Event
    var body: some View {
        HStack(spacing: 8) {
            Diamond(color: event.color)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: 13)).foregroundStyle(Color.ink).lineLimit(1).privacySensitive()
                Text(Day.label(event.day)).font(.system(size: 11)).foregroundStyle(Color.ink3)
            }
            Spacer(minLength: 4)
            Text(event.days == 0 ? "nay" : "\(event.days)").number(17, .regular).foregroundStyle(Color.ink2)
        }
    }
}

struct Moon: View {
    let day: Int
    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2 - 1, c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            context.fill(disc, with: .color(Color(rgb: 0x1c1814)))
            context.stroke(disc, with: .color(.white.opacity(0.14)), lineWidth: 1)
            let phase = (Double(day) - 0.5) / 29.53, k = cos(2 * .pi * phase), waxing = phase < 0.5
            var lit = Path()
            for i in 0...60 {  // outer limb, then back along the terminator
                let a = -Double.pi / 2 + .pi * Double(i) / 60
                let p = CGPoint(x: c.x + (waxing ? 1 : -1) * r * cos(a), y: c.y + r * sin(a))
                if i == 0 { lit.move(to: p) } else { lit.addLine(to: p) }
            }
            for i in 0...60 {
                let a = Double.pi / 2 - .pi * Double(i) / 60
                lit.addLine(to: CGPoint(x: c.x + (waxing ? 1 : -1) * r * k * cos(a), y: c.y + r * sin(a)))
            }
            context.fill(lit, with: .color(Color(rgb: 0xf0e4ce)))
        }
    }
}

struct Empty: View {
    var body: some View {
        Text("Mở Planner một lần để widget lấy dữ liệu.").font(.system(size: 13)).foregroundStyle(Color.ink2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
