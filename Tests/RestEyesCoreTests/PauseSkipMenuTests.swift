import XCTest
@testable import RestEyesCore

final class PauseSkipMenuTests: XCTestCase {

    private func menu(_ phase: Phase, armed: Bool = false, exhausted: Bool = false,
                      allowed: Bool = true) -> PauseSkipMenu {
        PauseSkipMenu(phase: phase, skipNextArmed: armed, skipsExhausted: exhausted,
                      allowPauseSkip: allowed, pauseMinutes: [2, 10, 60])
    }

    func testWorkingShowsAllPauseOptions() {
        let m = menu(.working)
        XCTAssertTrue(m.showSkip)
        XCTAssertTrue(m.skipEnabled)
        XCTAssertFalse(m.skipChecked)
        XCTAssertEqual(m.pauseOptions, [2, 10, 60])
        XCTAssertTrue(m.pauseEnabled)
        XCTAssertFalse(m.showResume)
        XCTAssertFalse(m.showExhaustedHint)
    }

    func testWarningKeepsPauseEnabled() {
        XCTAssertTrue(menu(.warning).pauseEnabled)
    }

    // 暂停中:所有暂停项收成一项「恢复计时」
    func testPausedCollapsesToResume() {
        let m = menu(.paused)
        XCTAssertEqual(m.pauseOptions, [])
        XCTAssertTrue(m.showResume)
        XCTAssertTrue(m.showSkip)
    }

    // allow_pause_skip = off:跳过与暂停项隐藏(达上限也不显示提示行)
    func testDisallowedHidesSkipAndPause() {
        let m = menu(.working, exhausted: true, allowed: false)
        XCTAssertFalse(m.showSkip)
        XCTAssertEqual(m.pauseOptions, [])
        XCTAssertFalse(m.showResume)
        XCTAssertFalse(m.showExhaustedHint)
    }

    // 暂停中关掉开关:「恢复计时」仍在,不会被卡在暂停里
    func testDisallowedWhilePausedStillShowsResume() {
        XCTAssertTrue(menu(.paused, allowed: false).showResume)
    }

    func testExhaustedShowsHintAndGreysOut() {
        let m = menu(.working, exhausted: true)
        XCTAssertTrue(m.showExhaustedHint)
        XCTAssertFalse(m.pauseEnabled)
        XCTAssertFalse(m.skipEnabled)
        XCTAssertEqual(m.pauseOptions, [2, 10, 60])        // 置灰而非隐藏
    }

    // 已勾选时保持可点,否则用户无法取消一个已经不会生效的勾选
    func testExhaustedButArmedKeepsSkipClickable() {
        let m = menu(.working, armed: true, exhausted: true)
        XCTAssertTrue(m.skipEnabled)
        XCTAssertTrue(m.skipChecked)
    }

    func testExhaustedWhilePausedShowsHint() {
        let m = menu(.paused, exhausted: true)
        XCTAssertTrue(m.showExhaustedHint)
        XCTAssertTrue(m.showResume)
    }

    // 休息中置灰的原因是「休息中」,与计数无关,不显示提示行
    func testRestingGreysWithoutHint() {
        let m = menu(.resting, exhausted: true)
        XCTAssertFalse(m.showExhaustedHint)
        XCTAssertFalse(m.pauseEnabled)
        XCTAssertFalse(m.skipEnabled)
    }
}
