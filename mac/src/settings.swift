// 设置：工作时长 / 护眼时长 / 每日喝水目标 / 生日（节日装用），存在 UserDefaults
import Cocoa
import SwiftUI

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var workMinutes: Int { didSet { save() } }
    @Published var breakSeconds: Int { didSet { save() } }
    @Published var waterGoal: Int { didSet { save() } }
    @Published var hasBirthday: Bool { didSet { save() } }
    @Published var birthMonth: Int { didSet { save() } }
    @Published var birthDay: Int { didSet { save() } }

    var onboarded: Bool {
        get { d.bool(forKey: "onboarded") }
        set { d.set(newValue, forKey: "onboarded") }
    }

    private init() {
        d.register(defaults: ["workMinutes": 40, "breakSeconds": 20, "waterGoal": 2000,
                              "hasBirthday": false, "birthMonth": 1, "birthDay": 1])
        workMinutes = d.integer(forKey: "workMinutes")
        breakSeconds = d.integer(forKey: "breakSeconds")
        waterGoal = d.integer(forKey: "waterGoal")
        hasBirthday = d.bool(forKey: "hasBirthday")
        birthMonth = d.integer(forKey: "birthMonth")
        birthDay = d.integer(forKey: "birthDay")
        apply()
    }

    private func save() {
        d.set(workMinutes, forKey: "workMinutes"); d.set(breakSeconds, forKey: "breakSeconds")
        d.set(waterGoal, forKey: "waterGoal"); d.set(hasBirthday, forKey: "hasBirthday")
        d.set(birthMonth, forKey: "birthMonth"); d.set(birthDay, forKey: "birthDay")
        apply()
    }

    /// 写进运行时配置（命令行调试参数优先，见 main.swift）
    func apply() {
        if !Settings.cliOverride {
            Config.workSeconds = Double(workMinutes) * 60
            Config.breakSeconds = Double(breakSeconds)
        }
        Config.dailyWaterGoal = waterGoal
        Festival.birthdayMD = hasBirthday ? (birthMonth, birthDay) : nil
    }
    static var cliOverride = false

    static func daysIn(_ month: Int) -> Int { [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][max(0, min(11, month - 1))] }
}

struct SettingsView: View {
    @ObservedObject var s = Settings.shared
    var welcome: Bool
    var onClose: () -> Void

    var body: some View {
        TimelineView(.animation) { ctx in
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    PixelCat(t: ctx.date.timeIntervalSinceReferenceDate, action: .wave, festival: Festival.today(), size: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(welcome ? "你好呀，我是歇会儿 🐾" : "设置")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.ink)
                        Text(welcome ? "先定几个小目标，之后随时能在菜单栏 🐱 → 设置 里改"
                                     : "改完马上生效")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Color.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider()
                row("连续工作多久提醒", "\(s.workMinutes) 分钟") {
                    Stepper("", value: $s.workMinutes, in: 15...120, step: 5).labelsHidden()
                }
                row("每次护眼多久", "\(s.breakSeconds) 秒") {
                    Stepper("", value: $s.breakSeconds, in: 10...120, step: 5).labelsHidden()
                }
                row("每天喝水目标", "\(s.waterGoal) ml") {
                    Stepper("", value: $s.waterGoal, in: 500...5000, step: 100).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $s.hasBirthday) {
                        Text("我的生日（当天小猫会戴派对帽 🎂）")
                            .font(.system(size: 14, design: .rounded)).foregroundStyle(Color.ink)
                    }
                    if s.hasBirthday {
                        HStack(spacing: 8) {
                            Picker("", selection: $s.birthMonth) {
                                ForEach(1...12, id: \.self) { Text("\($0) 月").tag($0) }
                            }.labelsHidden().frame(width: 90)
                            Picker("", selection: $s.birthDay) {
                                ForEach(1...Settings.daysIn(s.birthMonth), id: \.self) { Text("\($0) 日").tag($0) }
                            }.labelsHidden().frame(width: 90)
                        }
                        .onChange(of: s.birthMonth) { _, m in
                            if s.birthDay > Settings.daysIn(m) { s.birthDay = Settings.daysIn(m) }
                        }
                    }
                }
                HStack {
                    Spacer()
                    Text(welcome ? "开始使用" : "好了")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 28).padding(.vertical, 10)
                        .background(Capsule().fill(Color.coral))
                        .contentShape(Capsule())
                        .onTapGesture(perform: onClose)
                }
            }
            .padding(24)
            .frame(width: 420)
            .background(Color(hex: 0xFFF6EF))
        }
    }

    func row<C: View>(_ title: String, _ value: String, @ViewBuilder _ control: () -> C) -> some View {
        HStack {
            Text(title).font(.system(size: 14, design: .rounded)).foregroundStyle(Color.ink)
            Spacer()
            Text(value).font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.ink).monospacedDigit()
            control()
        }
    }
}
