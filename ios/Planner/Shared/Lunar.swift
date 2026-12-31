import Foundation

/// Vietnamese lunar calendar, ported line by line from LUN in the Tempo page so both always agree.
enum Lunar {
    struct Date { let day, month, year: Int; let leap: Bool }

    static func of(_ key: String) -> Date {
        let p = Day.parts(key), dn = jd(p.d, p.m, p.y)
        let k = fl((Double(dn) - 2415021.076998695) / 29.530588853)
        var ms = newMoon(k + 1)
        if ms > dn { ms = newMoon(k) }
        var a11 = month11(p.y), b11 = a11, ly: Int
        if a11 >= ms { ly = p.y; a11 = month11(p.y - 1) } else { ly = p.y + 1; b11 = month11(p.y + 1) }
        let diff = (ms - a11) / 29
        var lm = diff + 11, leap = false
        if b11 - a11 > 365 {
            let off = leapOffset(a11)
            if diff >= off { lm = diff + 10; leap = diff == off }
        }
        if lm > 12 { lm -= 12 }
        if lm >= 11 && diff < 4 { ly -= 1 }
        return Date(day: dn - ms + 1, month: lm, year: ly, leap: leap)
    }

    static func key(_ day: Int, _ month: Int, _ year: Int) -> String? {
        let k = solar(day, month, year)
        return day == 30 && of(k).day != 30 ? solar(29, month, year) : k
    }

    static func yearName(_ y: Int) -> String {
        ["Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý"][(y + 6) % 10] + " " +
        ["Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi"][(y + 8) % 12]
    }

    private static func fl(_ x: Double) -> Int { Int(x.rounded(.down)) }

    private static func solar(_ ld: Int, _ lm: Int, _ ly: Int) -> String {
        let a11 = month11(lm < 11 ? ly - 1 : ly), b11 = month11(lm < 11 ? ly : ly + 1)
        let k = fl(0.5 + (Double(a11) - 2415021.076998695) / 29.530588853)
        var off = lm - 11
        if off < 0 { off += 12 }
        if b11 - a11 > 365, off >= leapOffset(a11) { off += 1 }
        let a = newMoon(k + off) + ld - 1 + 32044
        let b = (4 * a + 3) / 146097, c = a - b * 146097 / 4
        let d = (4 * c + 3) / 1461, e = c - 1461 * d / 4, m = (5 * e + 2) / 153
        return String(format: "%04d-%02d-%02d", b * 100 + d - 4800 + m / 10, m + 3 - 12 * (m / 10), e - (153 * m + 2) / 5 + 1)
    }

    private static func jd(_ d: Int, _ m: Int, _ y: Int) -> Int {
        let a = (14 - m) / 12, yy = y + 4800 - a, mm = m + 12 * a - 3
        return d + (153 * mm + 2) / 5 + 365 * yy + yy / 4 - yy / 100 + yy / 400 - 32045
    }

    private static func newMoon(_ n: Int) -> Int {
        let k = Double(n), T = k / 1236.85, T2 = T * T, T3 = T2 * T, dr = Double.pi / 180
        var J = 2415020.75933 + 29.53058868 * k + 0.0001178 * T2 - 0.000000155 * T3
        J += 0.00033 * sin((166.56 + 132.87 * T - 0.009173 * T2) * dr)
        let M = 359.2242 + 29.10535608 * k - 0.0000333 * T2 - 0.00000347 * T3
        let Mp = 306.0253 + 385.81691806 * k + 0.0107306 * T2 + 0.00001236 * T3
        let F = 21.2964 + 390.67050646 * k - 0.0016528 * T2 - 0.00000239 * T3
        var C = (0.1734 - 0.000393 * T) * sin(M * dr) + 0.0021 * sin(2 * dr * M)
        C += -0.4068 * sin(Mp * dr) + 0.0161 * sin(dr * 2 * Mp)
        C -= 0.0004 * sin(dr * 3 * Mp)
        C += 0.0104 * sin(dr * 2 * F) - 0.0051 * sin(dr * (M + Mp))
        C += -0.0074 * sin(dr * (M - Mp)) + 0.0004 * sin(dr * (2 * F + M))
        C += -0.0004 * sin(dr * (2 * F - M)) - 0.0006 * sin(dr * (2 * F + Mp))
        C += 0.0010 * sin(dr * (2 * F - Mp)) + 0.0005 * sin(dr * (2 * Mp + M))
        let dt = -0.000278 + 0.000265 * T + 0.000262 * T2
        return fl(J + C - dt + 0.5 + 7.0 / 24)
    }

    private static func sunSector(_ n: Int) -> Int {
        let T = (Double(n) - 0.5 - 7.0 / 24 - 2451545.0) / 36525, T2 = T * T, dr = Double.pi / 180
        let M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2
        let L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2
        var DL = (1.914600 - 0.004817 * T - 0.000014 * T2) * sin(dr * M)
        DL += (0.019993 - 0.000101 * T) * sin(dr * 2 * M) + 0.000290 * sin(dr * 3 * M)
        var L = (L0 + DL) * dr
        L -= Double.pi * 2 * (L / (Double.pi * 2)).rounded(.down)
        return fl(L / Double.pi * 6)
    }

    private static func month11(_ y: Int) -> Int {
        let k = fl(Double(jd(31, 12, y) - 2415021) / 29.530588853), n = newMoon(k)
        return sunSector(n) >= 9 ? newMoon(k - 1) : n
    }

    private static func leapOffset(_ a11: Int) -> Int {
        let k = fl((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5)
        var last = 0, i = 1, arc = sunSector(newMoon(k + i))
        repeat { last = arc; i += 1; arc = sunSector(newMoon(k + i)) } while arc != last && i < 14
        return i - 1
    }
}
