// 歇会儿 RestCat 🐱（像素小暹罗猫）— 工作 40 分钟强制护眼 20 秒 + 提醒喝水走动
// 判定：连续键鼠活动计时；空闲/锁屏/睡眠 ≥ 3 分钟视为已经离开休息过 → 清零
// 看视频：播放器持有防息屏断言时，空闲不清零，照样计时
// 开会：麦克风被占用 / 会议 app 持续出声 / 摄像头开启 / 屏幕镜像投屏 → 推迟，结束 30 秒后再休息
import Cocoa
import SwiftUI
import CoreAudio
import CoreMediaIO
import ServiceManagement
import IOKit.pwr_mgt

// MARK: - 配置

struct Config {
    static var workSeconds: Double = 40 * 60      // 连续工作多久触发
    static var breakSeconds: Double = 20          // 强制护眼时长
    static var restResetSeconds: Double = 180     // 空闲/锁屏超过这么久 = 已休息，清零
    static var warnBeforeSeconds: Double = 60     // 提前多久小提示
    static var meetingGraceSeconds: Double = 30   // 会议结束后缓冲
    static var dailyWaterGoal = 2000              // 每日喝水目标 ml
    // 这些进程用麦克风不算开会（听写/系统语音等），按需添加
    static var micIgnore: Set<String> = ["com.apple.SpeechRecognitionCore", "com.apple.corespeechd",
                                          "com.apple.assistantd", "com.apple.siri"]
    // 这些 app 持续出声 = 在开会/通话（前缀匹配，含其 helper 进程）
    static let meetingApps: [String: String] = [
        // 飞书不在列：实测 com.electron.lark.helper 不开会时也一直占着输出，会误判
        "com.tencent.meeting": "腾讯会议", "us.zoom": "Zoom",
        "com.microsoft.teams": "Teams", "com.tencent.xinWeChat": "微信", "com.alibaba.DingTalk": "钉钉"]
}

// MARK: - 日志

enum Log {
    static let url: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("RestCat", isDirectory: true)
        let old = base.appendingPathComponent("RestCrab", isDirectory: true)   // 早期版本目录，迁移过来
        if !FileManager.default.fileExists(atPath: dir.path), FileManager.default.fileExists(atPath: old.path) {
            try? FileManager.default.moveItem(at: old, to: dir)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("log.txt")
    }()
    static func write(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let line = "\(f.string(from: Date()))  \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - 检测：空闲 / 会议

enum Sensors {
    static func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                eventType: CGEventType(rawValue: ~0)!)
    }

    /// 正在用麦克风 / 正在出声的进程 bundle id（macOS 14+ 进程级，不会把耳机听歌误判为开会）
    static func audioProcesses() -> (input: [String], output: [String]) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else { return ([], []) }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &ids) == noErr else { return ([], []) }
        func flag(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> Bool {
            var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
            var v: UInt32 = 0; var s = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(id, &a, 0, nil, &s, &v) == noErr && v != 0
        }
        var ins: [String] = [], outs: [String] = []
        for id in ids {
            let i = flag(id, kAudioProcessPropertyIsRunningInput)
            let o = flag(id, kAudioProcessPropertyIsRunningOutput)
            guard i || o else { continue }
            var bAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>? = nil
            var bs = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var name = "?"
            if AudioObjectGetPropertyData(id, &bAddr, 0, nil, &bs, &cf) == noErr, let c = cf {
                name = c.takeRetainedValue() as String
            }
            if name == Bundle.main.bundleIdentifier { continue }
            if i && !Config.micIgnore.contains(name) { ins.append(name) }
            if o { outs.append(name) }
        }
        return (ins, outs)
    }

    /// 播放器/浏览器放视频时会持有"防止屏幕休眠"断言 → 人在看，不算离开
    static func displayKeptAwakeBy() -> String? {
        var dict: Unmanaged<CFDictionary>? = nil
        guard IOPMCopyAssertionsByProcess(&dict) == kIOReturnSuccess,
              let d = dict?.takeRetainedValue() as NSDictionary? else { return nil }
        for (k, v) in d {
            guard let pid = (k as? NSNumber)?.int32Value, let list = v as? [NSDictionary] else { continue }
            for a in list {
                let type = a["AssertType"] as? String ?? ""
                guard type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion" else { continue }
                if pid == getpid() { continue }
                return NSRunningApplication(processIdentifier: pid)?.localizedName
                    ?? (a["AssertName"] as? String) ?? "pid \(pid)"
            }
        }
        return nil
    }

    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        let sys = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == 0, size > 0 else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(sys, &addr, 0, nil, size, &used, &ids) == 0 else { return false }
        for id in ids {
            var rAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var v: UInt32 = 0; var u: UInt32 = 0
            if CMIOObjectGetPropertyData(id, &rAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &u, &v) == 0, v != 0 {
                return true
            }
        }
        return false
    }

    static func mirroring() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16); var n: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &n) == .success else { return false }
        return ids.prefix(Int(n)).contains { CGDisplayIsInMirrorSet($0) != 0 }
    }

    /// 会议 app 持续出声 ≥ 15 秒（静音开会时麦克风可能被释放，但对方的声音一直在放）
    static var outputSince: [String: Date] = [:]
    static func meetingAppPlaying(_ outs: [String]) -> String? {
        let now = Date()
        let hits = Set(outs.compactMap { o in Config.meetingApps.first { o.hasPrefix($0.key) }?.value })
        outputSince = outputSince.filter { hits.contains($0.key) }
        for h in hits where outputSince[h] == nil { outputSince[h] = now }
        return outputSince.first { now.timeIntervalSince($0.value) >= 15 }?.key
    }

    /// 返回开会原因；nil = 没在开会
    static func meetingReason() -> String? {
        let au = audioProcesses()
        let playing = meetingAppPlaying(au.output)
        if !au.input.isEmpty { return "麦克风使用中（\(au.input.joined(separator: ", "))）" }
        if let p = playing { return "\(p) 会议声音播放中" }
        if cameraInUse() { return "摄像头使用中" }
        if mirroring() { return "屏幕镜像/投屏中" }
        return nil
    }
}

// MARK: - 配色

extension Color {
    init(hex: UInt32, a: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: a)
    }
    static let ink = Color(hex: 0x6B4E4A)
    static let inkSoft = Color(hex: 0x9A7F78)
    static let coral = Color(hex: 0xFF9C86)
    static let coralDeep = Color(hex: 0xF5826C)
}

// MARK: - 休息主界面

struct BreakView: View {
    let start: Date
    let isPrimary: Bool
    var frozenT: Double? = nil
    var today: Int = 0
    var action: CatAction = .lookFar
    var festival: Festival = .none
    var onDone: (Int?) -> Void = { _ in }     // ml；nil = 今日已达标只走动
    var onEmergency: () -> Void = {}
    @ObservedObject var water = WaterModel()

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = frozenT ?? ctx.date.timeIntervalSince(start)
            ZStack {
                SoftBackground(t: t, festival: festival)
                if isPrimary {
                    if t < Config.breakSeconds { eyePhase(t) } else { waterPhase(t) }
                    emergency
                    if let tag = festival.tag { festivalTag(tag) }
                } else {
                    VStack(spacing: 16) {
                        PixelCat(t: t, action: t >= Config.breakSeconds ? .drink : .walk, festival: festival, size: 160)
                        Text(t < Config.breakSeconds ? "看看远处，歇一下眼睛" : "起来喝口水吧")
                            .font(.system(size: 22, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.inkSoft)
                    }
                }
            }
        }
    }

    func eyePhase(_ t: Double) -> some View {
        let remain = max(0, Config.breakSeconds - t)
        let progress = min(1, t / Config.breakSeconds)
        let breathIn = fmod(t, 8) < 4
        let breath = 1 + 0.08 * sin(t * .pi / 4 - .pi / 2)
        // 内容在开头 1.2 秒内轻轻浮上来
        let enter = min(1, t / 1.2)
        return VStack(spacing: 22) {
            Text("眼睛歇一下吧")
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text("看看窗外或 6 米外的东西，慢慢眨眨眼")
                .font(.system(size: 22, weight: .regular, design: .rounded))
                .foregroundStyle(Color.inkSoft)
            ZStack {
                Circle().fill(.white.opacity(0.45)).frame(width: 330, height: 330).scaleEffect(breath)
                Circle().stroke(.white.opacity(0.8), lineWidth: 2).frame(width: 330, height: 330).scaleEffect(breath)
                PixelCat(t: t, action: action, festival: festival, size: 256)
            }
            .padding(.vertical, 6)
            ZStack {
                Circle().stroke(Color.white.opacity(0.7), lineWidth: 8)
                Circle().trim(from: 0, to: progress)
                    .stroke(Color.coral, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(ceil(remain)))")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .monospacedDigit()
            }
            .frame(width: 92, height: 92)
            Text(breathIn ? "吸气～" : "呼气～")
                .font(.system(size: 20, weight: .medium, design: .rounded))
                .foregroundStyle(Color.inkSoft)
                .opacity(0.5 + 0.5 * abs(sin(t * .pi / 4)))
        }
        .opacity(enter)
        .offset(y: (1 - enter) * 24)
    }

    // 喝水页：记了喝多少才放行（不能跳过；今日达标后可直接去走动）
    func waterPhase(_ t: Double) -> some View {
        let enter = min(1, (t - Config.breakSeconds) / 0.8)
        let goal = Config.dailyWaterGoal
        let reached = today >= goal
        return VStack(spacing: 20) {
            Text(reached ? "今天的水喝够啦 🎉" : "去倒杯水喝吧 💧")
                .font(.system(size: 42, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text(reached ? "起来走两步、伸个懒腰再回来～" : "喝完回来记一下才能继续哦，顺便走两步～")
                .font(.system(size: 21, weight: .regular, design: .rounded))
                .foregroundStyle(Color.inkSoft)
            PixelCat(t: t, action: .drink, festival: festival, size: 224)
            waterProgress(goal: goal)
            waterChips
            waterInputRow(reached: reached)
        }
        .opacity(enter)
        .scaleEffect(0.96 + 0.04 * enter)
    }

    func waterProgress(goal: Int) -> some View {
        let frac = min(1, Double(today) / Double(goal))
        return VStack(spacing: 8) {
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.7)).frame(width: 380, height: 16)
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0xA8DAFF), Color(hex: 0x74B9F5)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(16, 380 * frac), height: 16)
            }
            Text(today >= goal ? "今天 \(today) / \(goal) ml · 达标 ✓"
                               : "今天 \(today) / \(goal) ml · 还差 \(goal - today) ml")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.inkSoft)
                .monospacedDigit()
        }
    }

    var waterChips: some View {
        HStack(spacing: 12) {
            ForEach([100, 200, 300, 500], id: \.self) { ml in waterChip(ml) }
        }
    }

    func waterChip(_ ml: Int) -> some View {
        let on = water.picked == ml
        return Text("\(ml) ml")
            .font(.system(size: 18, weight: .medium, design: .rounded))
            .foregroundStyle(on ? Color.white : Color.ink)
            .frame(width: 96, height: 46)
            .background(Capsule().fill(on ? Color.coral : Color.white.opacity(0.85)))
            .overlay(Capsule().stroke(Color.coral.opacity(0.35), lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture { water.picked = ml; water.custom = "" }
    }

    func waterInputRow(reached: Bool) -> some View {
        HStack(spacing: 12) {
            TextField("其他 ml", text: $water.custom)
                .textFieldStyle(.plain)
                .font(.system(size: 18, design: .rounded))
                .padding(.horizontal, 16)
                .frame(width: 150, height: 46)
                .background(Capsule().fill(Color.white.opacity(0.85)))
                .overlay(Capsule().stroke(Color.coral.opacity(0.35), lineWidth: 1))
                .onChange(of: water.custom) { _, v in if !v.isEmpty { water.picked = nil } }
                .onSubmit { if let v = water.value { onDone(v) } }
            Text("喝好啦，记下")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .frame(width: 160, height: 46)
                .background(Capsule().fill(Color.coral.opacity(water.value == nil ? 0.4 : 1))
                    .shadow(color: Color.coralDeep.opacity(water.value == nil ? 0 : 0.3), radius: 10, y: 5))
                .contentShape(Capsule())
                .onTapGesture { if let v = water.value { onDone(v) } }
            if reached {
                Text("不喝了，去走走")
                    .font(.system(size: 15, design: .rounded))
                    .foregroundStyle(Color.inkSoft)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                    .onTapGesture { onDone(nil) }
            }
        }
    }

    func festivalTag(_ tag: String) -> some View {
        VStack {
            Text(tag)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.7)))
                .padding(.top, 28)
            Spacer()
        }
    }

    var emergency: some View {
        VStack {
            Spacer()
            Text("开会/紧急情况：长按这里 3 秒退出")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Color.inkSoft.opacity(0.45))
                .padding(10)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 3) { onEmergency() }
                .padding(.bottom, 18)
        }
    }
}

// MARK: - 提前 1 分钟的小气泡

struct WarnPill: View {
    var text: String
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 10) {
                PixelCat(t: t, action: .lookFar, festival: Festival.today(), size: 40)
                Text(text)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.ink)
            }
            .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8)
            .background(
                Capsule().fill(Color(hex: 0xFFF4EC))
                    .overlay(Capsule().stroke(Color.coral.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            )
            .padding(12)
        }
    }
}

// MARK: - 喝水记录

enum Water {
    static let url = Log.url.deletingLastPathComponent().appendingPathComponent("water.csv")
    static func add(_ ml: Int) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd,HH:mm"
        let line = "\(f.string(from: Date())),\(ml)\n"
        if !FileManager.default.fileExists(atPath: url.path) {
            try? "date,time,ml\n".write(to: url, atomically: true, encoding: .utf8)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        }
        Log.write("喝水 \(ml) ml（今日 \(today()) ml）")
    }
    static func today() -> Int {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let d = f.string(from: Date())
        guard let txt = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        return txt.split(separator: "\n").reduce(0) { sum, line in
            let c = line.split(separator: ",")
            return c.count == 3 && c[0] == d ? sum + (Int(c[2]) ?? 0) : sum
        }
    }
}

final class WaterModel: ObservableObject {
    @Published var custom = ""
    @Published var picked: Int? = nil
    var value: Int? {
        if let p = picked { return p }
        if let v = Int(custom.trimmingCharacters(in: .whitespaces)), v > 0, v <= 3000 { return v }
        return nil
    }
}

struct WaterAskView: View {
    var today: Int
    var onDone: (Int?) -> Void
    @ObservedObject var m = WaterModel()

    var body: some View {
        TimelineView(.animation) { ctx in
            card(ctx.date.timeIntervalSinceReferenceDate)
        }
    }

    func card(_ t: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(t)
            chips
            inputRow
        }
        .padding(18)
        .frame(width: 330)
        .background(
            RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0xFFF6EF))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.coral.opacity(0.3), lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
        )
        .padding(16)
    }

    func header(_ t: Double) -> some View {
        HStack(spacing: 10) {
            PixelCat(t: t, action: .drink, festival: Festival.today(), size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text("喝了多少水呀？")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text(today > 0 ? "今天已经喝了 \(today) ml" : "今天第一杯～")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Color.inkSoft)
            }
            Spacer()
        }
    }

    var chips: some View {
        HStack(spacing: 8) {
            ForEach([100, 200, 300, 500], id: \.self) { ml in chip(ml) }
        }
    }

    func chip(_ ml: Int) -> some View {
        let on = m.picked == ml
        return Text("\(ml) ml")
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundStyle(on ? Color.white : Color.ink)
            .frame(width: 66, height: 34)
            .background(Capsule().fill(on ? Color.coral : Color.white.opacity(0.85)))
            .overlay(Capsule().stroke(Color.coral.opacity(0.35), lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture { m.picked = ml; m.custom = "" }
    }

    var inputRow: some View {
        HStack(spacing: 8) {
            TextField("其他 ml", text: $m.custom)
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .rounded))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Capsule().fill(Color.white.opacity(0.85)))
                .overlay(Capsule().stroke(Color.coral.opacity(0.35), lineWidth: 1))
                .onChange(of: m.custom) { _, v in if !v.isEmpty { m.picked = nil } }
                .onSubmit(submit)
            Text("记下")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .frame(width: 64, height: 34)
                .background(Capsule().fill(Color.coral.opacity(m.value == nil ? 0.4 : 1)))
                .contentShape(Capsule())
                .onTapGesture(perform: submit)
            Text("没喝")
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(Color.inkSoft)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
                .onTapGesture { onDone(nil) }
        }
    }

    func submit() { if let v = m.value { onDone(v) } }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - 窗口

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // 吞掉 ⌘Q/⌘W 等快捷键；普通按键（数字、回车）放行给喝水输入框
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            ? super.performKeyEquivalent(with: event) : true
    }
    override func keyDown(with event: NSEvent) {}
    override func cancelOperation(_ sender: Any?) {}                         // 吞掉 Esc
}

// MARK: - 主控

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var timer: Timer?
    var workSeconds: Double = 0
    var lastTick = Date()
    var locked = false
    var lockedAt: Date?
    var lastMeetingSeen = Date.distantPast
    var meetingReason: String?
    var watchingBy: String?
    var manualPauseUntil: Date?
    var overlays: [NSWindow] = []
    var pill: NSPanel?
    var pillText = ""
    var inBreak = false
    var waterPanel: KeyPanel?
    var breakStart = Date()

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = Settings.shared
        if !Settings.shared.onboarded {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showSettings(welcome: true) }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(onLock), name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(onUnlock), name: .init("com.apple.screenIsUnlocked"), object: nil)
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(self, selector: #selector(onLock), name: NSWorkspace.willSleepNotification, object: nil)
        wnc.addObserver(self, selector: #selector(onUnlock), name: NSWorkspace.didWakeNotification, object: nil)
        wnc.addObserver(self, selector: #selector(onLock), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wnc.addObserver(self, selector: #selector(onUnlock), name: NSWorkspace.screensDidWakeNotification, object: nil)

        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        Log.write("启动  work=\(Int(Config.workSeconds))s break=\(Int(Config.breakSeconds))s")
        tick()
        if CommandLine.arguments.contains("--break-now") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.startBreak() }
        }
    }

    @objc func onLock() {
        if !locked { locked = true; lockedAt = Date() }
    }
    @objc func onUnlock() {
        guard locked else { return }
        locked = false
        if let at = lockedAt, Date().timeIntervalSince(at) >= Config.restResetSeconds {
            resetWork("锁屏/睡眠 \(Int(Date().timeIntervalSince(at) / 60)) 分钟")
        }
        lockedAt = nil
        lastTick = Date()
    }

    func resetWork(_ why: String) {
        if workSeconds > 60 { Log.write("清零（\(why)），此前连续 \(Int(workSeconds / 60)) 分钟") }
        workSeconds = 0
        hidePill()
    }

    func tick() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        lastTick = now
        defer { refreshMenu() }
        if inBreak { return }
        if locked { return }
        if dt >= Config.restResetSeconds { resetWork("电脑休眠"); return }

        if let until = manualPauseUntil {
            if now < until { return }
            manualPauseUntil = nil
            Log.write("手动暂停结束")
        }

        let idle = Sensors.idleSeconds()
        if idle >= Config.restResetSeconds {
            if let v = Sensors.displayKeptAwakeBy() {
                if watchingBy != v { Log.write("没碰键鼠但 \(v) 在防息屏（看视频），继续计时") }
                watchingBy = v
            } else {
                watchingBy = nil
                resetWork("离开 \(Int(idle / 60)) 分钟"); return
            }
        } else { watchingBy = nil }
        workSeconds += min(dt, 30)

        let nearDue = workSeconds >= Config.workSeconds - Config.warnBeforeSeconds
        meetingReason = nearDue ? Sensors.meetingReason() : nil
        if meetingReason != nil {
            if now.timeIntervalSince(lastMeetingSeen) > 60 { Log.write("会议推迟：\(meetingReason!)") }
            lastMeetingSeen = now
            hidePill()
            return
        }
        guard nearDue else { return }

        let sinceMeeting = now.timeIntervalSince(lastMeetingSeen)
        let due = workSeconds >= Config.workSeconds
        if due && sinceMeeting >= Config.meetingGraceSeconds {
            startBreak()
        } else if due {
            showPill("会议结束啦，\(Int(Config.meetingGraceSeconds - sinceMeeting)) 秒后歇一下～")
        } else {
            let left = Int(Config.workSeconds - workSeconds)
            showPill(left > 45 ? "1 分钟后歇一下眼睛，先收个尾～" : "\(left) 秒后歇一下眼睛～")
        }
    }

    // MARK: 菜单栏

    func refreshMenu() {
        let left = max(0, Config.workSeconds - workSeconds)
        let title: String
        if inBreak { title = "🐱 休息中" }
        else if manualPauseUntil != nil { title = "🐱 暂停" }
        else if meetingReason != nil && workSeconds >= Config.workSeconds { title = "🐱 会后" }
        else { title = "🐱 \(Int(ceil(left / 60)))′" }
        statusItem.button?.title = title

        let m = NSMenu()
        func info(_ s: String) { let i = NSMenuItem(title: s, action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i) }
        info("已连续工作 \(Int(workSeconds / 60)) 分钟 · \(Int(ceil(left / 60))) 分钟后休息")
        if let r = meetingReason { info("会议中，休息已推迟：\(r)") }
        if let u = manualPauseUntil {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            info("已暂停到 \(f.string(from: u))")
        }
        // 实时检测（开会时点开菜单就能看到有没有识别到）
        let au = Sensors.audioProcesses()
        var sig: [String] = []
        if !au.input.isEmpty { sig.append("麦克风:" + au.input.joined(separator: ",")) }
        let apps = Set(au.output.compactMap { o in Config.meetingApps.first { o.hasPrefix($0.key) }?.value })
        if !apps.isEmpty { sig.append("会议app出声:" + apps.joined(separator: ",")) }
        if Sensors.cameraInUse() { sig.append("摄像头") }
        if Sensors.mirroring() { sig.append("镜像投屏") }
        info(sig.isEmpty ? "会议检测：无信号" : "会议检测：" + sig.joined(separator: " · "))
        if let w = watchingBy { info("看视频中（\(w)），继续计时") }
        info("今日喝水 \(Water.today()) ml")
        m.addItem(.separator())
        m.addItem(item("现在就休息一下", #selector(menuBreakNow)))
        m.addItem(item("记一次喝水…", #selector(menuWater)))
        if manualPauseUntil == nil {
            m.addItem(item("我在开会：暂停 1 小时", #selector(menuPause)))
        } else {
            m.addItem(item("恢复提醒", #selector(menuResume)))
        }
        m.addItem(item("我刚休息过：重新计时", #selector(menuReset)))
        m.addItem(.separator())
        let login = item("开机自动启动", #selector(menuToggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(login)
        m.addItem(item("设置…", #selector(menuSettings)))
        m.addItem(item("查看记录", #selector(menuLog)))
        m.addItem(item("退出", #selector(menuQuit)))
        statusItem.menu = m
    }

    func item(_ t: String, _ sel: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: ""); i.target = self; return i
    }
    @objc func menuBreakNow() { startBreak() }
    @objc func menuPause() {
        manualPauseUntil = Date().addingTimeInterval(3600); hidePill(); Log.write("手动暂停 1 小时"); refreshMenu()
    }
    @objc func menuResume() { manualPauseUntil = nil; lastTick = Date(); Log.write("手动恢复"); refreshMenu() }
    @objc func menuReset() { resetWork("手动"); refreshMenu() }
    var settingsWindow: NSWindow?
    @objc func menuSettings() { showSettings(welcome: false) }
    func showSettings(welcome: Bool) {
        settingsWindow?.close()
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "歇会儿"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: SettingsView(welcome: welcome) { [weak self, weak w] in
            Settings.shared.onboarded = true
            w?.close()
            self?.refreshMenu()
        })
        w.setContentSize(w.contentView!.fittingSize)
        w.center()
        w.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        settingsWindow = w
        if welcome { Settings.shared.onboarded = true }
    }
    @objc func menuLog() { NSWorkspace.shared.open(Log.url) }
    @objc func menuQuit() { Log.write("退出"); NSApp.terminate(nil) }
    @objc func menuToggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { Log.write("开机启动设置失败：\(error)") }
        refreshMenu()
    }

    // MARK: 提示气泡

    func showPill(_ text: String) {
        guard let screen = NSScreen.screens.first else { return }
        if pill == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.ignoresMouseEvents = true
            p.alphaValue = 0
            pill = p
        }
        guard let p = pill else { return }
        if text != pillText {
            pillText = text
            let host = NSHostingView(rootView: WarnPill(text: text))
            let size = host.fittingSize
            p.contentView = host
            let vf = screen.visibleFrame
            p.setFrame(NSRect(x: vf.maxX - size.width - 8, y: vf.maxY - size.height - 4,
                              width: size.width, height: size.height), display: true)
        }
        if !p.isVisible {
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.6; p.animator().alphaValue = 1 }
        }
    }

    func hidePill() {
        guard let p = pill, p.isVisible else { return }
        pillText = ""
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; p.animator().alphaValue = 0 },
                                            completionHandler: { p.orderOut(nil) })
    }

    // MARK: 菜单"记一次喝水"（平时自己补记用）

    @objc func menuWater() { askWater(activate: true) }

    func askWater(activate: Bool = false) {
        waterPanel?.orderOut(nil)
        guard let screen = NSScreen.screens.first else { return }
        let p = KeyPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        let host = NSHostingView(rootView: WaterAskView(today: Water.today()) { [weak self, weak p] ml in
            if let ml { Water.add(ml) } else { Log.write("喝水：没喝") }
            guard let p else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; p.animator().alphaValue = 0 },
                                                completionHandler: { p.orderOut(nil) })
            self?.refreshMenu()
        })
        let size = host.fittingSize
        p.contentView = host
        let vf = screen.visibleFrame
        p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2,
                          width: size.width, height: size.height), display: true)
        p.alphaValue = 0
        if activate { NSApp.activate(ignoringOtherApps: true); p.makeKeyAndOrderFront(nil) }
        else { p.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.5; p.animator().alphaValue = 1 }
        waterPanel = p
    }

    // MARK: 全屏休息

    func startBreak() {
        guard !inBreak else { return }
        inBreak = true
        breakStart = Date()
        hidePill()
        waterPanel?.orderOut(nil)
        let action = CatAction.eyeSet.randomElement()!
        let festival = Festival.today()
        Log.write("开始休息（连续 \(Int(workSeconds / 60)) 分钟）动作=\(action.name) 节日=\(festival.rawValue)")

        NSApp.activate(ignoringOtherApps: true)
        let main = NSScreen.screens.first
        for screen in NSScreen.screens {
            let w = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.alphaValue = 0
            w.contentView = NSHostingView(rootView: BreakView(
                start: breakStart, isPrimary: screen == main, today: Water.today(),
                action: action, festival: festival,
                onDone: { [weak self] ml in self?.endBreak("完成", ml: ml) },
                onEmergency: { [weak self] in self?.endBreak("紧急退出") }))
            w.setFrame(screen.frame, display: true)
            w.makeKeyAndOrderFront(nil)
            overlays.append(w)
        }
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching,
                                     .disableForceQuit, .disableSessionTermination, .disableHideApplication]
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 1.6
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for w in overlays { w.animator().alphaValue = 1 }
        }
        refreshMenu()
    }

    func endBreak(_ why: String, ml: Int? = nil) {
        guard inBreak else { return }
        let held = Date().timeIntervalSince(breakStart)
        // 护眼 20 秒内只有"紧急退出"能关
        if why == "完成" && held < Config.breakSeconds { return }
        if let ml { Water.add(ml) } else if why == "完成" { Log.write("今日已达标，本次没喝") }
        Log.write("结束休息：\(why)（\(Int(held)) 秒）")
        let ws = overlays
        overlays = []
        NSApp.presentationOptions = []
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.8
            for w in ws { w.animator().alphaValue = 0 }
        }, completionHandler: {
            MainActor.assumeIsolated {
                for w in ws { w.orderOut(nil) }
                self.inBreak = false
                self.workSeconds = 0
                self.lastTick = Date()
                self.refreshMenu()
            }
        })
    }
}

// MARK: - 启动 & 调试模式

func arg(_ name: String) -> Double? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return Double(a[i + 1])
}
if let m = arg("--work-min") { Config.workSeconds = m * 60; Settings.cliOverride = true }
if let s = arg("--break-sec") { Config.breakSeconds = s; Settings.cliOverride = true }
if let i = CommandLine.arguments.firstIndex(of: "--festival"), i + 1 < CommandLine.arguments.count {
    Festival.override = Festival(rawValue: CommandLine.arguments[i + 1])
}

func savePNG<V: View>(_ v: V, _ path: String, scale: CGFloat = 1) {
    MainActor.assumeIsolated {
        let r = ImageRenderer(content: v); r.scale = scale
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}

// 应用图标（1024 PNG）
if let i = CommandLine.arguments.firstIndex(of: "--icon"), i + 1 < CommandLine.arguments.count {
    let icon = ZStack {
        RoundedRectangle(cornerRadius: 230, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xFFF1E6), Color(hex: 0xFFD9CC)], startPoint: .top, endPoint: .bottom))
            .frame(width: 824, height: 824)
        PixelCat(t: 2.5, action: .lookFar, size: 860).offset(y: -40)
    }.frame(width: 1024, height: 1024)
    savePNG(icon, CommandLine.arguments[i + 1])
    exit(0)
}

// 托盘小图（Windows 版用）
if let i = CommandLine.arguments.firstIndex(of: "--tray"), i + 1 < CommandLine.arguments.count {
    savePNG(PixelCat(t: 2.5, action: .lookFar, size: 32), CommandLine.arguments[i + 1], scale: 1)
    savePNG(PixelCat(t: 2.5, action: .lookFar, size: 32), CommandLine.arguments[i + 1].replacingOccurrences(of: ".png", with: "@2x.png"), scale: 2)
    exit(0)
}

// 设置页截图（自查用）
if let i = CommandLine.arguments.firstIndex(of: "--settings-snap"), i + 1 < CommandLine.arguments.count {
    Festival.override = Festival.none
    savePNG(SettingsView(welcome: true, onClose: {}), CommandLine.arguments[i + 1], scale: 2)
    exit(0)
}

// 动作表 + 节日表（自查用）
if let i = CommandLine.arguments.firstIndex(of: "--gallery"), i + 1 < CommandLine.arguments.count {
    let dir = CommandLine.arguments[i + 1]
    let times: [Double] = [0.5, 2.6, 3.4, 4.2, 5.3]
    let sheet = VStack(alignment: .leading, spacing: 4) {
        ForEach(CatAction.allCases, id: \.self) { a in
            HStack(spacing: 4) {
                Text(a.name).font(.system(size: 14, design: .rounded)).frame(width: 60)
                ForEach(times, id: \.self) { t in PixelCat(t: t, action: a, size: 128).frame(width: 128) .clipped() }
            }
        }
    }.padding(10).background(Color(hex: 0xFFF4E8))
    savePNG(sheet, "\(dir)/actions.png")
    let fests = VStack(spacing: 4) {
        HStack(spacing: 4) {
            ForEach(Festival.allCases, id: \.self) { f in
                VStack { PixelCat(t: 0.5, action: .wave, festival: f, size: 128); Text(f.tag ?? "日常").font(.system(size: 12)) }
            }
        }
    }.padding(10).background(Color(hex: 0xFFF4E8))
    savePNG(fests, "\(dir)/festivals.png")
    for f in [Festival.christmas, .springFestival] {
        savePNG(BreakView(start: Date(), isPrimary: true, frozenT: 7.3, today: 600, action: .lookFar, festival: f)
            .frame(width: 1440, height: 900), "\(dir)/break-\(f.rawValue).png")
    }
    exit(0)
}

if CommandLine.arguments.contains("--probe") {
    print("idle=\(Int(Sensors.idleSeconds()))s mic=\(Sensors.audioProcesses().input) camera=\(Sensors.cameraInUse()) " +
          "mirror=\(Sensors.mirroring()) out=\(Sensors.audioProcesses().output) awake=\(Sensors.displayKeptAwakeBy() ?? "-") → meeting=\(Sensors.meetingReason() ?? "no")")
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    let dir = CommandLine.arguments[i + 1]
    MainActor.assumeIsolated {
        for (name, t, today) in [("eye", 7.3, 600), ("water", 23.0, 600), ("water-done", 23.0, 2100)] {
            let v = BreakView(start: Date(), isPrimary: true, frozenT: t, today: today).frame(width: 1440, height: 900)
            let r = ImageRenderer(content: v); r.scale = 1
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
            }
        }
        let wa = ImageRenderer(content: WaterAskView(today: 600, onDone: { _ in })); wa.scale = 2
        if let img = wa.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(dir)/water-ask.png"))
        }
        let p = WarnPill(text: "1 分钟后歇一下眼睛，先收个尾～")
        let r = ImageRenderer(content: p); r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "\(dir)/pill.png"))
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
