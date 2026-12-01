import Foundation

/// 状态栏菜单里「跳过 / 暂停 / 恢复计时 / 上限提示」各项的显隐与置灰。
/// 纯值类型,放在核心里以便单测;StatusItem 只照着它摆 NSMenuItem。
public struct PauseSkipMenu: Equatable {
    public var showSkip: Bool
    public var skipChecked: Bool
    public var skipEnabled: Bool
    public var pauseOptions: [Double]   // 要显示的暂停项(分钟);空 = 不显示任何暂停项
    public var pauseEnabled: Bool
    public var showResume: Bool         // 「恢复计时」;显示时始终可点,否则会被锁死在暂停里
    public var showExhaustedHint: Bool

    public init(phase: Phase, skipNextArmed: Bool, skipsExhausted: Bool,
                allowPauseSkip: Bool, pauseMinutes: [Double]) {
        showSkip = allowPauseSkip
        skipChecked = skipNextArmed
        // 已勾选时保持可点,否则用户无法取消一个已经不会生效的勾选
        skipEnabled = phase != .resting && (!skipsExhausted || skipNextArmed)
        pauseOptions = (allowPauseSkip && phase != .paused) ? pauseMinutes : []
        pauseEnabled = phase != .resting && !skipsExhausted
        showResume = phase == .paused
        // 休息中置灰的原因是「休息中」,与计数无关,此时说「请先完成一次休息」会误导
        showExhaustedHint = allowPauseSkip && skipsExhausted && phase != .resting
    }
}
