import Foundation

public enum Format {
    /// 秒 → "m:ss",负数归零
    public static func mmss(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// 暂停时长文案:不足 1 分钟 → "N 秒";整小时 → "N 小时";整分钟 → "N 分钟";其余 → "1.5 分钟"
    public static func pauseLabel(minutes: Double) -> String {
        if minutes < 1 {
            return "\(Int((minutes * 60).rounded())) 秒"
        }
        if minutes == minutes.rounded() {
            let whole = Int(minutes)
            return whole % 60 == 0 ? "\(whole / 60) 小时" : "\(whole) 分钟"
        }
        return String(format: "%g", minutes) + " 分钟"
    }
}
