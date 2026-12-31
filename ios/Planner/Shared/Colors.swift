import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let accent = Color(rgb: 0xff6b2c), gold = Color(rgb: 0xe7b75f), rose = Color(rgb: 0xe0798a)
    static let ink = Color(rgb: 0xf3ede6), ink2 = Color(rgb: 0xa59d94), ink3 = Color(rgb: 0x857d74)
}
