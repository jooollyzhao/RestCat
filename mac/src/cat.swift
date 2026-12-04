// 像素小暹罗猫：32×32 网格程序化绘制 + 自动描边；动作库 + 节日装 + 节日背景
import SwiftUI

// MARK: - 节日

enum Festival: String, CaseIterable {
    case none, christmas, newYear, springFestival, midAutumn, halloween, valentine, birthday

    var tag: String? {
        switch self {
        case .none: return nil
        case .christmas: return "🎄 圣诞限定"
        case .newYear: return "🎉 新年限定"
        case .springFestival: return "🧧 春节限定"
        case .midAutumn: return "🥮 中秋限定"
        case .halloween: return "🎃 万圣节限定"
        case .valentine: return "💗 情人节限定"
        case .birthday: return "🎂 生日快乐"
        }
    }

    static var override: Festival? = nil
    /// 生日（月, 日），nil = 未设置
    static var birthdayMD: (Int, Int)? = nil   // 由设置页写入

    // 农历节日的公历日期（2026–2030）
    static let springDates = ["2026-02-17", "2027-02-06", "2028-01-26", "2029-02-13", "2030-02-03"]
    static let midAutumnDates = ["2026-09-25", "2027-09-15", "2028-10-03", "2029-09-22", "2030-09-12"]

    static func today(_ d: Date = Date()) -> Festival {
        if let o = override { return o }
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.month, .day], from: d)
        let m = c.month!, day = c.day!
        func near(_ list: [String], before: Int, after: Int) -> Bool {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            let today = cal.startOfDay(for: d)
            return list.contains { s in
                guard let fd = f.date(from: s),
                      let diff = cal.dateComponents([.day], from: fd, to: today).day else { return false }
                return diff >= -before && diff <= after
            }
        }
        if let b = birthdayMD, b.0 == m, b.1 == day { return .birthday }
        if near(springDates, before: 3, after: 7) { return .springFestival }
        if near(midAutumnDates, before: 2, after: 1) { return .midAutumn }
        if (m == 12 && day == 31) || (m == 1 && day <= 2) { return .newYear }
        if m == 12 && day <= 26 { return .christmas }
        if m == 10 && day >= 25 { return .halloween }
        if m == 2 && day == 14 { return .valentine }
        return .none
    }
}

// MARK: - 动作库

enum CatAction: String, CaseIterable {
    case lookFar, wave, stretch, yawn, walk, tailPlay   // 护眼阶段随机
    case drink, cheer                                     // 喝水阶段
    static let eyeSet: [CatAction] = [.lookFar, .wave, .stretch, .yawn, .walk, .tailPlay]
    var name: String {
        switch self {
        case .lookFar: return "看远处"; case .wave: return "挥爪"; case .stretch: return "伸懒腰"
        case .yawn: return "打哈欠"; case .walk: return "散步"; case .tailPlay: return "甩尾巴"
        case .drink: return "喝水"; case .cheer: return "欢呼"
        }
    }
}

enum EyeState { case open, lookL, lookR, closed, happy }
enum ArmState { case none, waveA, waveB, bothUp, cup, cupSip }

/// 以用户设计的原型为底（正面坐姿暹罗猫），动作只在原型上叠加改动
struct CatPose {
    var eyes: EyeState = .open
    var mouth = false        // 张嘴（哈欠）
    var tongue = false
    var arms: ArmState = .none
    var tail = 0             // 0 原型 / 1 向右甩 / 2 向左甩
    var hop: CGFloat = 0     // 整体跳起 0~1（视图层偏移）
    var walking = false

    static func make(_ a: CatAction, _ t: Double) -> CatPose {
        var p = CatPose()
        p.tail = [0, 1, 0, 2][Int(t * 1.6) % 4]
        let blink = fmod(t, 3.7) < 0.16
        switch a {
        case .lookFar:
            let ph = fmod(t, 6)
            p.eyes = ph < 2 ? .lookL : ph < 3 ? .open : ph < 5 ? .lookR : .open
        case .wave:
            p.arms = Int(t * 4) % 2 == 0 ? .waveA : .waveB
            p.eyes = fmod(t, 4) < 2 ? .happy : .open
        case .stretch:
            let ph = fmod(t, 4.5)
            if ph > 2 { p.arms = .bothUp; p.eyes = .closed; p.mouth = ph > 2.6 && ph < 4 }
        case .yawn:
            let ph = fmod(t, 5)
            if ph > 3 && ph < 4.6 { p.mouth = true; p.eyes = .closed }
        case .walk:
            p.walking = true
            p.hop = CGFloat(abs(sin(t * 5))) * 0.35
            p.tail = [0, 1, 0, 2][Int(t * 5) % 4]
        case .tailPlay:
            p.tail = [0, 1, 0, 2][Int(t * 5) % 4]
            p.eyes = .lookR
        case .drink:
            let ph = fmod(t, 3)
            let sip = ph > 1.8
            p.arms = sip ? .cupSip : .cup
            p.eyes = sip ? .happy : .open
        case .cheer:
            p.arms = .bothUp
            p.eyes = .happy
            p.hop = CGFloat(max(0, sin(fmod(t, 1.0) * .pi * 2)))
        }
        if blink && p.eyes == .open { p.eyes = .closed }
        return p
    }
}

// MARK: - 像素网格

struct PixelGrid {
    static let N = 24
    var p = [UInt8](repeating: 0, count: 24 * 24)
    func get(_ x: Int, _ y: Int) -> UInt8 {
        guard x >= 0, x < 24, y >= 0, y < 24 else { return 0 }
        return p[y * 24 + x]
    }
    mutating func set(_ x: Int, _ y: Int, _ c: UInt8) {
        guard x >= 0, x < 24, y >= 0, y < 24 else { return }
        p[y * 24 + x] = c
    }
    mutating func rect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: UInt8) {
        for y in y0...y1 { for x in x0...x1 { set(x, y, c) } }
    }
    /// 给后加的配件补描边（猫本体原型自带描边色 3，跳过）
    mutating func outline() {
        var q = p
        for y in 0..<24 { for x in 0..<24 where get(x, y) == 0 {
            let touch = [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { d in
                let c = get(x + d.0, y + d.1); return c != 0 && c != 3
            }
            if touch { q[y * 24 + x] = 3 }
        } }
        p = q
    }
}

enum Pal {
    static let colors: [UInt8: Color] = [
        1: Color(hex: 0xFEFEFE),  // 白（原型）
        2: Color(hex: 0xB69890),  // 浅棕面罩圈（原型）
        3: Color(hex: 0x4C3126),  // 深棕描边（原型）
        4: Color(hex: 0x8A6650),  // 中棕面罩/爪（原型）
        5: Color(hex: 0xF3D5CD),  // 腿间浅粉（原型）
        7: Color(hex: 0xF4A3AF),  // 粉（嘴/腮红）
        8: Color(hex: 0x120C0A),  // 眼睛（原型）
        9: Color(hex: 0xE0464E),  // 红
        10: Color(hex: 0xF2C14E), // 金
        12: Color(hex: 0xF08A3C), // 橙
        13: Color(hex: 0xE4F3FF), // 杯子
        14: Color(hex: 0x86C7FA), // 水
        15: Color(hex: 0xC98B4A), // 月饼
        16: Color(hex: 0x7E5AA6), // 紫
    ]
}

enum CatArt {
    // 用户原型（不含尾巴），坐标 i=列 j=行；画到网格时 x=i-2, y=j+4
    // D 深棕描边 M 中棕 L 浅棕 W 白 K 眼睛 P 腿间浅粉
    static let base: [String] = [
        "..D.......D....",   // j2  (i 6…)
        ".DMD.....DMD...",
        ".DMLDDDDDLMD...",
        ".DLWWWWWWWLD...",
        ".DWWLLLLLWWD...",
        "DWWLMMMMMLWWD..",
        "DWWLKMMMKLWWD..",
        "DWWLKMMMKLWWD..",
        "DWWLMMDMMLWWD..",
        ".DWWLLLLLWWD...",
        "..DWWWWWWWD....",
        ".DWWWLLLWWWD...",
        ".DWWWWWWWWWD...",
        ".DWWWWWWWWWD...",
        ".DWDPPDPPDWD...",
        "..DDMMDMMDD....",
        "....DD.DD......",   // j18
    ]
    static let code: [Character: UInt8] = ["D": 3, "M": 4, "L": 2, "W": 1, "K": 8, "P": 5]

    // 尾巴三帧（原型 + 左右甩），(i, j, 色)
    static let tails: [[(Int, Int, UInt8)]] = [
        [(20, 11, 3), (21, 11, 3), (19, 12, 3), (20, 12, 4), (21, 12, 4), (22, 12, 3),
         (19, 13, 3), (20, 13, 2), (21, 13, 2), (22, 13, 3), (18, 14, 3), (19, 14, 1), (20, 14, 1), (21, 14, 3),
         (18, 15, 1), (19, 15, 1), (20, 15, 3), (18, 16, 3), (19, 16, 3)],
        [(21, 11, 3), (22, 11, 3), (20, 12, 3), (21, 12, 4), (22, 12, 4), (23, 12, 3),
         (20, 13, 3), (21, 13, 2), (22, 13, 2), (23, 13, 3), (18, 14, 3), (19, 14, 1), (20, 14, 1), (21, 14, 1), (22, 14, 3),
         (18, 15, 1), (19, 15, 1), (20, 15, 3), (21, 15, 3), (18, 16, 3), (19, 16, 3)],
        [(19, 11, 3), (20, 11, 3), (18, 12, 3), (19, 12, 4), (20, 12, 4), (21, 12, 3),
         (18, 13, 3), (19, 13, 2), (20, 13, 2), (21, 13, 3), (18, 14, 3), (19, 14, 1), (20, 14, 3),
         (18, 15, 1), (19, 15, 1), (20, 15, 3), (18, 16, 3), (19, 16, 3)],
    ]

    static func draw(_ ps: CatPose, _ fest: Festival) -> PixelGrid {
        var g = PixelGrid()
        func s(_ i: Int, _ j: Int, _ c: UInt8) { g.set(i - 2, j + 4, c) }
        func r(_ i0: Int, _ j0: Int, _ i1: Int, _ j1: Int, _ c: UInt8) { g.rect(i0 - 2, j0 + 4, i1 - 2, j1 + 4, c) }

        // 尾巴（在身体后面）
        for (i, j, c) in tails[ps.tail] { s(i, j, c) }
        // 原型本体
        for (row, line) in base.enumerated() {
            for (col, ch) in line.enumerated() {
                if let c = code[ch] { s(col + 6, row + 2, c) }
            }
        }

        // 眼睛（原型：K 在 i10 / i14，j8–9）
        func clearEyes() { for i in [10, 14] { s(i, 8, 4); s(i, 9, 4) } }
        switch ps.eyes {
        case .open: break
        case .lookL: clearEyes(); for (i, j) in [(10, 8), (10, 9), (13, 8), (13, 9)] { s(i, j, 8) }
        case .lookR: clearEyes(); for (i, j) in [(11, 8), (11, 9), (14, 8), (14, 9)] { s(i, j, 8) }
        case .closed: clearEyes(); for i in [10, 11, 13, 14] { s(i, 9, 8) }
        case .happy:
            clearEyes(); for i in [10, 11, 13, 14] { s(i, 9, 8) }
            s(8, 10, 7); s(16, 10, 7)       // 开心时腮红
        }
        if ps.mouth { s(11, 11, 7); s(12, 11, 7); s(13, 11, 7) }
        if ps.tongue { s(12, 11, 7) }

        // 前爪
        func leftUp(_ hi: Bool) {
            if hi { s(7, 12, 1); s(6, 11, 1); r(4, 9, 5, 10, 4) }
            else { s(7, 12, 1); s(6, 12, 1); s(5, 11, 1); r(3, 10, 4, 11, 4) }
        }
        func rightUp() { s(17, 12, 1); s(18, 11, 1); r(19, 9, 20, 10, 4) }
        switch ps.arms {
        case .none: break
        case .waveA: leftUp(true)
        case .waveB: leftUp(false)
        case .bothUp: leftUp(true); rightUp()
        case .cup, .cupSip:
            let j0 = ps.arms == .cupSip ? 10 : 12
            r(10, j0, 14, j0 + 4, 3)
            r(11, j0, 13, j0 + 3, 13)
            r(11, j0 + 1, 13, j0 + 3, 14)
            s(9, j0 + 2, 4); s(15, j0 + 2, 4)
        }

        // 节日装（戴在两耳之间 / 脖子 / 身边）
        switch fest {
        case .christmas:
            r(7, 4, 17, 4, 1)
            r(8, 3, 16, 3, 9); r(9, 2, 15, 2, 9); r(10, 1, 14, 1, 9); r(12, 0, 16, 0, 9); r(15, -1, 17, -1, 9)
            r(18, -2, 19, -1, 1)
        case .newYear, .birthday:
            r(10, 3, 14, 3, 10); r(11, 2, 13, 2, 9); r(11, 1, 13, 1, 10); s(12, 0, 9); s(12, -1, 7); s(12, -2, 7)
        case .halloween:
            r(5, 3, 19, 3, 16); r(9, 2, 15, 2, 12); r(10, 1, 14, 1, 16); r(11, 0, 13, 0, 16)
            r(12, -1, 14, -1, 16); r(14, -2, 15, -2, 16)
        case .springFestival:
            r(8, 12, 16, 12, 9); s(10, 12, 10); s(14, 12, 10)
            r(15, 13, 15, 15, 9); s(15, 16, 10)
            r(16, 3, 17, 4, 9); s(16, 3, 10)
        case .midAutumn:
            r(2, 15, 5, 18, 15); s(3, 16, 10); s(4, 17, 10)
        case .valentine:
            let heart: [(Int, Int)] = [(18, 0), (19, 0), (21, 0), (22, 0), (17, 1), (18, 1), (19, 1), (20, 1), (21, 1), (22, 1), (23, 1),
                                       (18, 2), (19, 2), (20, 2), (21, 2), (22, 2), (19, 3), (20, 3), (21, 3), (20, 4)]
            for (i, j) in heart { s(i, j, 9) }
        case .none: break
        }

        g.outline()
        return g
    }
}

// MARK: - 视图

struct PixelCat: View {
    var t: Double
    var action: CatAction
    var festival: Festival = .none
    var size: CGFloat

    var body: some View {
        let ps = CatPose.make(action, t)
        let g = CatArt.draw(ps, festival)
        // 散步：一蹦一蹦来回走，往左时水平翻转
        let dx = ps.walking ? CGFloat(sin(t * 0.5)) * size * 0.45 : 0
        let facingLeft = ps.walking && cos(t * 0.5) < 0
        let n = PixelGrid.N
        return Canvas { ctx, sz in
            let s = sz.width / CGFloat(n)
            for y in 0..<n { for x in 0..<n {
                let c = g.get(x, y)
                guard c != 0, let col = Pal.colors[c] else { continue }
                ctx.fill(Path(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s + 0.4, height: s + 0.4)),
                         with: .color(col))
            } }
        }
        .frame(width: size, height: size)
        .scaleEffect(x: facingLeft ? -1 : 1, y: 1)
        .overlay(alignment: .topTrailing) {
            if ps.mouth {
                Text("z z").font(.system(size: size * 0.08, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.inkSoft.opacity(0.7))
                    .offset(x: -size * 0.12, y: size * 0.18)
            }
        }
        .offset(x: dx, y: -ps.hop * size * 0.1)
    }
}

// MARK: - 背景：渐变柔光 + 节日粒子（平时是泡泡）

struct SoftBackground: View {
    var t: Double
    var festival: Festival = .none

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(hex: 0xFFD3C4, a: 0.55)).frame(width: w * 0.5)
                    .blur(radius: 80)
                    .position(x: w * (0.25 + 0.05 * sin(t * 0.3)), y: h * (0.3 + 0.05 * cos(t * 0.25)))
                Circle().fill(Color(hex: 0xD9E8FF, a: 0.6)).frame(width: w * 0.45)
                    .blur(radius: 90)
                    .position(x: w * (0.78 + 0.04 * cos(t * 0.27)), y: h * (0.72 + 0.05 * sin(t * 0.33)))
                if festival == .midAutumn {
                    Circle().fill(Color(hex: 0xFFF3C4)).frame(width: 150)
                        .shadow(color: Color(hex: 0xFFE08A).opacity(0.8), radius: 50)
                        .position(x: w * 0.82, y: h * 0.2)
                }
                ForEach(0..<30) { i in particle(i, w: w, h: h) }
            }
        }
        .ignoresSafeArea()
    }

    var gradient: [Color] {
        switch festival {
        case .christmas: return [Color(hex: 0xFFF6EE), Color(hex: 0xFFE3DC), Color(hex: 0xE3F0EA)]
        case .springFestival: return [Color(hex: 0xFFF3E6), Color(hex: 0xFFDCD0), Color(hex: 0xFFE9C9)]
        case .midAutumn: return [Color(hex: 0xF3EEFF), Color(hex: 0xE6E2FA), Color(hex: 0xFFF1DE)]
        case .halloween: return [Color(hex: 0xFFF1E3), Color(hex: 0xFFE2CC), Color(hex: 0xEBE1F7)]
        default: return [Color(hex: 0xFFF4E8), Color(hex: 0xFFE4DA), Color(hex: 0xEDE6FF)]
        }
    }

    @ViewBuilder
    func particle(_ i: Int, w: CGFloat, h: CGFloat) -> some View {
        let seed = Double(i) * 0.6180339
        let r = fmod(seed * 11, 1.0)
        let x = fmod(seed * 7.3, 1.0) * w + sin(t * 0.8 + Double(i)) * 16
        let speed = 18 + fmod(seed * 13, 1.0) * 26
        let span = h + 80
        let prog = fmod(fmod(seed * 3.1, 1.0) * span + t * speed, span)
        let down = prog - 40, up = span - prog - 40
        switch festival {
        case .christmas:
            pix(6 + r * 8, .white.opacity(0.9)).position(x: x, y: down)
        case .springFestival:
            pix(6 + r * 8, i % 3 == 0 ? Color(hex: 0xF2C14E) : Color(hex: 0xE0464E, a: 0.75)).position(x: x, y: up)
        case .newYear, .birthday:
            let cols: [UInt32] = [0xF2C14E, 0xF4A3AF, 0x86C7FA, 0x9BD39B, 0xC9A7F0]
            pix(6 + r * 7, Color(hex: cols[i % cols.count], a: 0.85))
                .rotationEffect(.degrees(t * 60 + Double(i) * 30)).position(x: x, y: down)
        case .halloween:
            pix(6 + r * 7, i % 2 == 0 ? Color(hex: 0xF08A3C, a: 0.7) : Color(hex: 0x7E5AA6, a: 0.55)).position(x: x, y: up)
        case .valentine:
            Text("♥").font(.system(size: 12 + r * 16)).foregroundStyle(Color(hex: 0xF4A3AF, a: 0.8)).position(x: x, y: up)
        default:
            if i < 18 {
                Circle().stroke(Color.white.opacity(0.75), lineWidth: 1.5)
                    .background(Circle().fill(Color.white.opacity(0.18)))
                    .frame(width: 8 + r * 22, height: 8 + r * 22)
                    .position(x: x, y: up)
            }
        }
    }

    func pix(_ s: Double, _ c: Color) -> some View {
        Rectangle().fill(c).frame(width: s, height: s)
    }
}
