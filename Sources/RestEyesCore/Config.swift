import Foundation

public enum UnlockAfter: Equatable {
    case seconds(Int)
    case never
}

public struct Config: Equatable {
    public var workMinutes: Double = 20
    public var restMinutes: Double = 3
    public var warnSeconds: Int = 10
    public var unlockAfter: UnlockAfter = .seconds(60)
    public var message: String = "休息一下,眺望远方 🌿"
    public var showCountdown: Bool = true
    public var lockAfterRest: Bool = true
    public var wakeEndsRest: Bool = true
    public var launchAtLogin: Bool = true
    public var lockOnUnlock: Bool = true
    public var maxConsecutiveSkips: Int = 2
    public var requireFullRest: Bool = true
    public var pauseMinutes: [Double] = [60]     // 非空、升序、无重复、≤ 6 项
    public var allowPauseSkip: Bool = true

    public init() {}

    public static let defaultFileContent = """
    # RestEyes 配置文件
    # 修改后在状态栏菜单点「重新加载配置」生效
    # 注意:# 起为注释,message 内容不能包含 #

    work_minutes = 20      # 工作时长(分钟,可用小数,如 0.5)
    rest_minutes = 3       # 休息时长(分钟,可用小数)
    warn_seconds = 10      # 黑屏前预警秒数,0 = 不预警直接黑屏
    unlock_after = 60      # 解锁按钮出现时机:秒数;0 = 一开始就显示;never = 永不显示
    message = 休息一下,眺望远方 🌿
    show_countdown = on    # 遮罩上是否显示剩余时间倒计时(on/off)
    lock_after_rest = on   # 休息自然结束后进入系统锁屏;手动解锁不触发(on/off)
    wake_ends_rest = on    # 睡眠/锁屏/熄屏/屏保/合盖后唤醒或解锁时,直接结束休息回到工作(on/off)
    launch_at_login = on   # 开机自动启动(on/off)
    lock_on_unlock = on    # 点击「解锁」或 ESC×10 后进入系统锁屏,需输开机密码才回桌面(on/off)
    max_consecutive_skips = 2   # 连续暂停/跳过几次后必须先完成一次休息;1 = 不允许连续;0 = 不限
    require_full_rest = on      # 必须完整休息完才清零连续计数;off = 中途点「解锁」或被唤醒掐断也算(on/off)
    pause_minutes = 60          # 菜单里的暂停时长(分钟,可用小数),逗号分隔多个,如 2, 10, 60
    allow_pause_skip = on       # off = 菜单不提供暂停与跳过(ESC×10 紧急后门不受影响)
    """

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/resteyes/config.txt")
    }

    public static func parse(_ text: String) -> Config {
        var c = Config()
        // Swift 将 "\r\n" 视为单个 grapheme cluster,与单独的 "\n" 不相等,
        // 直接 split(separator: "\n") 无法在 CRLF 处断行,需先归一化行尾。
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(rawLine)
            if let hash = line.firstIndex(of: "#") {
                line = String(line[..<hash])
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)

            switch key {
            case "work_minutes":
                if let v = Double(value), v > 0, v <= 1440 { c.workMinutes = v }
            case "rest_minutes":
                if let v = Double(value), v > 0, v <= 1440 { c.restMinutes = v }
            case "warn_seconds":
                if let v = Int(value), (0...600).contains(v) { c.warnSeconds = v }
            case "unlock_after":
                if value == "never" {
                    c.unlockAfter = .never
                } else if let v = Int(value), (0...86400).contains(v) {
                    c.unlockAfter = .seconds(v)
                }
            case "message":
                c.message = value
            case "show_countdown":
                if value == "on" { c.showCountdown = true }
                else if value == "off" { c.showCountdown = false }
            case "lock_after_rest":
                if value == "on" { c.lockAfterRest = true }
                else if value == "off" { c.lockAfterRest = false }
            case "wake_ends_rest":
                if value == "on" { c.wakeEndsRest = true }
                else if value == "off" { c.wakeEndsRest = false }
            case "launch_at_login":
                if value == "on" { c.launchAtLogin = true }
                else if value == "off" { c.launchAtLogin = false }
            case "lock_on_unlock":
                if value == "on" { c.lockOnUnlock = true }
                else if value == "off" { c.lockOnUnlock = false }
            case "max_consecutive_skips":
                if let v = Int(value), (0...100).contains(v) { c.maxConsecutiveSkips = v }
            case "require_full_rest":
                if value == "on" { c.requireFullRest = true }
                else if value == "off" { c.requireFullRest = false }
            case "pause_minutes":
                if let v = parsePauseMinutes(value) { c.pauseMinutes = v }
            case "allow_pause_skip":
                if value == "on" { c.allowPauseSkip = true }
                else if value == "off" { c.allowPauseSkip = false }
            default:
                continue
            }
        }
        return c
    }

    /// 逗号(半角/全角)分隔的分钟数列表;空段忽略(容忍尾随逗号)。
    /// 每项按整秒取整后再去重(免得 0.5 与 0.501 生成两个同名「暂停 30 秒」),取整后不足 1 秒算非法。
    /// 任一项非法、整体为空、或去重后超过 6 项 → nil(整键回退默认,不做部分接受)。
    private static func parsePauseMinutes(_ value: String) -> [Double]? {
        var result: [Double] = []
        for part in value.split(whereSeparator: { $0 == "," || $0 == "，" }) {
            let item = part.trimmingCharacters(in: .whitespaces)
            if item.isEmpty { continue }
            guard let v = Double(item), v > 0, v <= 1440 else { return nil }
            let seconds = (v * 60).rounded()
            guard seconds >= 1 else { return nil }
            result.append(seconds / 60)
        }
        let unique = Array(Set(result)).sorted()
        guard !unique.isEmpty, unique.count <= 6 else { return nil }
        return unique
    }

    public static func load(from url: URL = Config.defaultURL) -> Config {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)
            try? defaultFileContent.write(to: url, atomically: true, encoding: .utf8)
            return Config()
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return Config()
        }
        return parse(text)
    }
}
