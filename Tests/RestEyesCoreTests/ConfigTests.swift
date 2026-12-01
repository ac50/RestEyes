import XCTest
@testable import RestEyesCore

final class ConfigTests: XCTestCase {

    // 默认值
    func testDefaults() {
        let c = Config()
        XCTAssertEqual(c.workMinutes, 20)
        XCTAssertEqual(c.restMinutes, 3)
        XCTAssertEqual(c.warnSeconds, 10)
        XCTAssertEqual(c.unlockAfter, .seconds(60))
        XCTAssertEqual(c.message, "休息一下,眺望远方 🌿")
        XCTAssertTrue(c.showCountdown)
        XCTAssertTrue(c.lockAfterRest)
        XCTAssertTrue(c.wakeEndsRest)
        XCTAssertTrue(c.launchAtLogin)
    }

    func testParseEmptyTextGivesDefaults() {
        XCTAssertEqual(Config.parse(""), Config())
    }

    // 完整解析
    func testParseFullConfig() {
        let text = """
        work_minutes = 45
        rest_minutes = 5.5
        warn_seconds = 0
        unlock_after = never
        message = 站起来走走
        show_countdown = off
        """
        let c = Config.parse(text)
        XCTAssertEqual(c.workMinutes, 45)
        XCTAssertEqual(c.restMinutes, 5.5)
        XCTAssertEqual(c.warnSeconds, 0)
        XCTAssertEqual(c.unlockAfter, .never)
        XCTAssertEqual(c.message, "站起来走走")
        XCTAssertFalse(c.showCountdown)
    }

    // 注释、空行、行尾注释
    func testCommentsAndBlankLinesIgnored() {
        let text = """
        # 整行注释

        work_minutes = 30   # 行尾注释
          # 缩进注释
        """
        let c = Config.parse(text)
        XCTAssertEqual(c.workMinutes, 30)
        XCTAssertEqual(c.restMinutes, 3)  // 其余默认
    }

    // 未知键忽略
    func testUnknownKeysIgnored() {
        let c = Config.parse("nonsense_key = 42\nwork_minutes = 15")
        XCTAssertEqual(c.workMinutes, 15)
        XCTAssertEqual(c, {
            var d = Config(); d.workMinutes = 15; return d
        }())
    }

    // 非法值回退默认
    func testInvalidValuesFallBackToDefaults() {
        let text = """
        work_minutes = abc
        rest_minutes = -1
        warn_seconds = 3.5
        unlock_after = maybe
        show_countdown = yes
        """
        XCTAssertEqual(Config.parse(text), Config())
    }

    // 越界回退默认
    func testOutOfRangeValuesFallBackToDefaults() {
        let text = """
        work_minutes = 0
        rest_minutes = 1441
        warn_seconds = 601
        unlock_after = 86401
        """
        XCTAssertEqual(Config.parse(text), Config())
    }

    // 边界值本身合法
    func testBoundaryValuesAccepted() {
        let text = """
        work_minutes = 1440
        rest_minutes = 0.1
        warn_seconds = 600
        unlock_after = 0
        """
        let c = Config.parse(text)
        XCTAssertEqual(c.workMinutes, 1440)
        XCTAssertEqual(c.restMinutes, 0.1)
        XCTAssertEqual(c.warnSeconds, 600)
        XCTAssertEqual(c.unlockAfter, .seconds(0))
    }

    // message 出现即采用,空串 = 纯黑屏
    func testEmptyMessageMeansBlackScreen() {
        let c = Config.parse("message =")
        XCTAssertEqual(c.message, "")
    }

    func testMessageAbsentKeepsDefault() {
        XCTAssertEqual(Config.parse("work_minutes = 10").message, Config().message)
    }

    // value 含 = 号(首个 = 分割)
    func testValueContainingEquals() {
        let c = Config.parse("message = a = b")
        XCTAssertEqual(c.message, "a = b")
    }

    // 默认文件内容与默认值往返一致
    func testDefaultFileContentRoundTrips() {
        XCTAssertEqual(Config.parse(Config.defaultFileContent), Config())
    }

    // load:不存在则创建默认文件
    func testLoadCreatesDefaultFileWhenMissing() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resteyes-test-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("sub/config.txt")
        defer { try? FileManager.default.removeItem(at: dir) }

        let c = Config.load(from: url)
        XCTAssertEqual(c, Config())
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8),
                       Config.defaultFileContent)
    }

    // load:存在则解析
    func testLoadParsesExistingFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("resteyes-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("config.txt")
        defer { try? FileManager.default.removeItem(at: dir) }

        try "work_minutes = 50".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(Config.load(from: url).workMinutes, 50)
    }

    // defaultURL 指向 ~/.config/resteyes/config.txt
    func testDefaultURL() {
        XCTAssertTrue(Config.defaultURL.path.hasSuffix("/.config/resteyes/config.txt"))
    }

    // CRLF 行尾也能解析
    func testCRLFLineEndingsParsed() {
        let c = Config.parse("work_minutes = 30\r\nrest_minutes = 5\r\n")
        XCTAssertEqual(c.workMinutes, 30)
        XCTAssertEqual(c.restMinutes, 5)
    }

    // 孤立 \r(旧 Mac 行尾)也能解析
    func testLoneCRLineEndingsParsed() {
        let c = Config.parse("work_minutes = 30\rrest_minutes = 5\r")
        XCTAssertEqual(c.workMinutes, 30)
        XCTAssertEqual(c.restMinutes, 5)
    }

    // lock_after_rest 解析:on/off/非法值回退
    func testLockAfterRestParsing() {
        XCTAssertFalse(Config.parse("lock_after_rest = off").lockAfterRest)
        XCTAssertTrue(Config.parse("lock_after_rest = on").lockAfterRest)
        XCTAssertTrue(Config.parse("lock_after_rest = yes").lockAfterRest)
        XCTAssertTrue(Config.parse("").lockAfterRest)
    }

    // wake_ends_rest 解析:on/off/非法值回退
    func testWakeEndsRestParsing() {
        XCTAssertFalse(Config.parse("wake_ends_rest = off").wakeEndsRest)
        XCTAssertTrue(Config.parse("wake_ends_rest = on").wakeEndsRest)
        XCTAssertTrue(Config.parse("wake_ends_rest = 1").wakeEndsRest)
        XCTAssertTrue(Config.parse("").wakeEndsRest)
    }

    // launch_at_login 解析:on/off/非法值回退
    func testLaunchAtLoginParsing() {
        XCTAssertFalse(Config.parse("launch_at_login = off").launchAtLogin)
        XCTAssertTrue(Config.parse("launch_at_login = on").launchAtLogin)
        XCTAssertTrue(Config.parse("launch_at_login = maybe").launchAtLogin)
        XCTAssertTrue(Config.parse("").launchAtLogin)
    }

    func testLockOnUnlockDefaultsOn() {
        XCTAssertTrue(Config().lockOnUnlock)
    }

    func testLockOnUnlockParsesOff() {
        XCTAssertFalse(Config.parse("lock_on_unlock = off").lockOnUnlock)
    }

    func testLockOnUnlockParsesOn() {
        XCTAssertTrue(Config.parse("lock_on_unlock = on").lockOnUnlock)
    }

    func testLockOnUnlockInvalidFallsBackToDefault() {
        XCTAssertTrue(Config.parse("lock_on_unlock = maybe").lockOnUnlock)
    }

    // 连续限制:默认值
    func testConsecutiveSkipDefaults() {
        XCTAssertEqual(Config().maxConsecutiveSkips, 2)
        XCTAssertTrue(Config().requireFullRest)
    }

    // max_consecutive_skips 解析
    func testMaxConsecutiveSkipsParsing() {
        XCTAssertEqual(Config.parse("max_consecutive_skips = 5").maxConsecutiveSkips, 5)
        XCTAssertEqual(Config.parse("max_consecutive_skips = 1").maxConsecutiveSkips, 1)
    }

    // 0 = 不限。必须经 parse 验证:README 把 `= 0` 作为老用户恢复旧行为的唯一出口,
    // 若校验范围误写成 (1...100),0 会被当非法值回退成 2,出口失效而无人发现。
    func testMaxConsecutiveSkipsZeroParses() {
        XCTAssertEqual(Config.parse("max_consecutive_skips = 0").maxConsecutiveSkips, 0)
    }

    // 非法/越界回退默认
    func testMaxConsecutiveSkipsInvalidFallsBackToDefault() {
        XCTAssertEqual(Config.parse("max_consecutive_skips = abc").maxConsecutiveSkips, 2)
        XCTAssertEqual(Config.parse("max_consecutive_skips = -1").maxConsecutiveSkips, 2)
        XCTAssertEqual(Config.parse("max_consecutive_skips = 101").maxConsecutiveSkips, 2)
    }

    // 边界值本身合法
    func testMaxConsecutiveSkipsBoundaryAccepted() {
        XCTAssertEqual(Config.parse("max_consecutive_skips = 100").maxConsecutiveSkips, 100)
    }

    // require_full_rest 解析:on/off/非法值回退
    func testRequireFullRestParsing() {
        XCTAssertFalse(Config.parse("require_full_rest = off").requireFullRest)
        XCTAssertTrue(Config.parse("require_full_rest = on").requireFullRest)
        XCTAssertTrue(Config.parse("require_full_rest = maybe").requireFullRest)
        XCTAssertTrue(Config.parse("").requireFullRest)
    }

    // defaultFileContent 里两个新键的键名真的能被 parse 认出。
    // 不能依赖 testDefaultFileContentRoundTrips:新键的文件值(2 / on)恰好等于 Swift 侧默认值,
    // 故漏加行、文件里键名拼错、或 parse 的 case 标签拼错(命中 default: continue),它统统照样绿。
    // 也不能用 defaultFileContent.contains("max_consecutive_skips"):那根本不调 parser。
    // 把文件里的值换成非默认值再 parse,两侧键名任一拼错都会让断言失败。
    func testDefaultFileContentDeclaresNewKeys() {
        let text = Config.defaultFileContent
            .replacingOccurrences(of: "max_consecutive_skips = 2", with: "max_consecutive_skips = 7")
            .replacingOccurrences(of: "require_full_rest = on", with: "require_full_rest = off")
        let c = Config.parse(text)
        XCTAssertEqual(c.maxConsecutiveSkips, 7)   // 文件里键名拼错 → 替换不命中 → 仍为 2 → 失败
        XCTAssertFalse(c.requireFullRest)          // parse 的 case 拼错 → 取不到 off → 仍为 true → 失败
    }

    // 暂停时长与开关:默认值
    func testPauseSkipDefaults() {
        XCTAssertEqual(Config().pauseMinutes, [60])
        XCTAssertTrue(Config().allowPauseSkip)
    }

    func testPauseMinutesParsesList() {
        XCTAssertEqual(Config.parse("pause_minutes = 2, 10, 60").pauseMinutes, [2, 10, 60])
        XCTAssertEqual(Config.parse("pause_minutes = 0.5").pauseMinutes, [0.5])
        XCTAssertEqual(Config.parse("pause_minutes = 1440").pauseMinutes, [1440])
    }

    func testPauseMinutesSortsAndDedupes() {
        XCTAssertEqual(Config.parse("pause_minutes = 60, 2, 10, 2").pauseMinutes, [2, 10, 60])
    }

    // 手写配置常见的不整齐:全角逗号、尾随逗号、多余空格,都不应让整键回退
    func testPauseMinutesAcceptsFullWidthCommaAndTrailingComma() {
        XCTAssertEqual(Config.parse("pause_minutes = 2，10,  60,").pauseMinutes, [2, 10, 60])
    }

    // 任一项非法 / 整体为空 → 整键回退 [60],不做部分接受
    func testPauseMinutesInvalidFallsBackToDefault() {
        for bad in ["", ",", "abc", "2, abc", "0", "-5", "1441", "2, 0", "nan", "inf"] {
            XCTAssertEqual(Config.parse("pause_minutes = \(bad)").pauseMinutes, [60], "value: \(bad)")
        }
    }

    // 上限 6 项,按去重后计
    func testPauseMinutesMaxSixItems() {
        XCTAssertEqual(Config.parse("pause_minutes = 1,2,3,4,5,6").pauseMinutes, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(Config.parse("pause_minutes = 1,2,3,4,5,6,6").pauseMinutes, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(Config.parse("pause_minutes = 1,2,3,4,5,6,7").pauseMinutes, [60])
    }

    func testAllowPauseSkipParsing() {
        XCTAssertFalse(Config.parse("allow_pause_skip = off").allowPauseSkip)
        XCTAssertTrue(Config.parse("allow_pause_skip = on").allowPauseSkip)
        XCTAssertTrue(Config.parse("allow_pause_skip = maybe").allowPauseSkip)
    }

    // 同 testDefaultFileContentDeclaresNewKeys 的思路:换成非默认值再 parse,两侧键名任一拼错都失败
    func testDefaultFileContentDeclaresPauseKeys() {
        let text = Config.defaultFileContent
            .replacingOccurrences(of: "pause_minutes = 60", with: "pause_minutes = 2, 10")
            .replacingOccurrences(of: "allow_pause_skip = on", with: "allow_pause_skip = off")
        let c = Config.parse(text)
        XCTAssertEqual(c.pauseMinutes, [2, 10])
        XCTAssertFalse(c.allowPauseSkip)
    }

    // 时长按整秒取整后去重:否则 0.5 与 0.501 会生成两个都叫「暂停 30 秒」的菜单项
    func testPauseMinutesRoundToWholeSecondsBeforeDedupe() {
        XCTAssertEqual(Config.parse("pause_minutes = 0.5, 0.501").pauseMinutes, [0.5])
        XCTAssertEqual(Config.parse("pause_minutes = 1, 1.0000001").pauseMinutes, [1])
        XCTAssertEqual(Config.parse("pause_minutes = 0.01").pauseMinutes, [1.0 / 60])   // 0.6 秒 → 1 秒
    }

    // 不足 1 秒(取整后为 0)视为非法 → 整键回退,不生成「暂停 0 秒」
    func testPauseMinutesBelowOneSecondFallsBack() {
        XCTAssertEqual(Config.parse("pause_minutes = 0.001").pauseMinutes, [60])
        XCTAssertEqual(Config.parse("pause_minutes = 2, 0.005").pauseMinutes, [60])
    }
}
