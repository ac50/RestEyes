# 自定义多个暂停时长 + 可关闭暂停/跳过 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 菜单暂停时长由 `pause_minutes` 列表决定(多项),并可用 `allow_pause_skip = off` 关掉菜单里的暂停与跳过。

**Architecture:** `Config` 加两键;`BreakScheduler.pause` 改为调用方传时长、并受开关守卫;菜单显隐/置灰规则抽成 `RestEyesCore` 里的纯值类型 `PauseSkipMenu`(可单测),`StatusItem` 只照着它摆 `NSMenuItem`。

**Tech Stack:** Swift 5.10 / SwiftPM / XCTest / AppKit(仅胶水层)。零第三方依赖。

**Spec:** [`docs/superpowers/specs/2026-11-30-pause-durations-design.md`](../specs/2026-11-30-pause-durations-design.md)

## Global Constraints

- **本地无法编译或测试**:开发机是 Linux,无 Swift 工具链。每个「运行测试」步骤 = `git push` 后等 GitHub Actions(`swift test` + release build)出结果:
  ```bash
  export GH_CONFIG_DIR=/mnt/data/Projects/cloneWorkToRevise/RestEyes/.gh-config
  git push -u origin pause-durations
  sleep 15; gh run watch "$(gh run list -b pause-durations -L1 --json databaseId -q '.[0].databaseId')" --exit-status
  ```
  失败时用 `gh run view <id> --log-failed | tail -60` 看原因。网络偶发 TLS handshake timeout,重试即可。
- 分支:`pause-durations`(从 `restore-focus-after-rest` 拉出,已存在)。
- **`RestEyesCore` 不 import AppKit,内部零 `Date()` 调用**,时间一律由 `now` 参数注入。
- **不改** `OverlayController.swift`:ESC×10 紧急后门与「解锁」按钮行为完全不变。
- 配置解析风格:手写 `key = value`,逐键校验,非法值回退默认,绝不抛错。
- 既有单测全部保持绿;唯一允许的改动是把 `s.pause(now: X)` 机械迁移为 `s.pause(now: X, minutes: 60)`。
- 新键、默认值与 `defaultFileContent` 行(逐字):
  ```
  pause_minutes = 60          # 菜单里的暂停时长(分钟,可用小数),逗号分隔多个,如 2, 10, 60
  allow_pause_skip = on       # off = 菜单不提供暂停与跳过(ESC×10 紧急后门不受影响)
  ```
- 菜单文案(逐字):暂停项 `暂停 <Format.pauseLabel>`;`恢复计时`;上限提示行 `已达连续上限,请先完成一次休息`。
- 版本:`0.1.13` → `0.1.14`,build `14` → `15`。

## Review Focus

1. **`pause_minutes` 手写格式不整齐**:`2，10, 60,`(全角逗号、尾随逗号、多余空格)应得 `[2, 10, 60]`,而不是静默回退成只有「1 小时」。→ Task 1 `testPauseMinutesAcceptsFullWidthCommaAndTrailingComma`
2. **乱序/重复**:`60, 2, 10, 2` → `[2, 10, 60]`;7 个值里有重复、去重后 ≤ 6 时不应回退。→ Task 1 `testPauseMinutesSortsAndDedupes`、`testPauseMinutesMaxSixItems`
3. **暂停中把开关改成 off**:暂停照常走完、「恢复计时」仍显示可点,不能把人卡在暂停里或让菜单空掉。→ Task 2 `testReloadDisallowKeepsOngoingPause`、`testResumeStillWorksWhenDisallowed`;Task 3 `testDisallowedWhilePausedStillShowsResume`
4. **勾了跳过 → 关开关 → 到点前又开回来**:不得复活出一个「僵尸跳过」;到点应照常预警。→ Task 2 `testReloadDisallowClearsArmedSkip`
5. **非整时长**:`0.5` 分钟的暂停 30 秒后恢复,菜单写「30 秒」;`90` 写「90 分钟」不写「1.5 小时」。→ Task 2 `testPauseFractionalMinutes`;Task 3 `testPauseLabel`

## File Structure

| 文件 | 动作 | 职责 |
|---|---|---|
| `Sources/RestEyesCore/Config.swift` | Modify | 两字段、两 `case`、`defaultFileContent` 两行、列表解析辅助函数 |
| `Sources/RestEyesCore/BreakScheduler.swift` | Modify | 删 `pauseDuration`;`pause(now:minutes:)`;开关守卫 `pause`/`toggleSkipNext`;`reload` 清勾选 |
| `Sources/RestEyesCore/PauseSkipMenu.swift` | Create | 菜单显隐/置灰规则(纯值类型) |
| `Sources/RestEyesCore/Format.swift` | Modify | `pauseLabel(minutes:)` |
| `Sources/RestEyes/StatusItem.swift` | Modify | 动态暂停项、恢复项、提示行;照 `PauseSkipMenu` 摆放 |
| `Sources/RestEyes/main.swift` | Modify | `onTick` 构造 `PauseSkipMenu`;`onPause`/`onResume` 接线 |
| `Tests/RestEyesCoreTests/ConfigTests.swift` | Modify | 新键解析 |
| `Tests/RestEyesCoreTests/BreakSchedulerTests.swift` | Modify | 调用点迁移 + 新行为 |
| `Tests/RestEyesCoreTests/PauseSkipMenuTests.swift` | Create | 菜单规则 |
| `Tests/RestEyesCoreTests/FormatTests.swift` | Modify | `pauseLabel` |
| `README.md`、`Resources/Info.plist` | Modify | 文档与版本 |

---

## Task 1: Config 加 `pause_minutes` 与 `allow_pause_skip`

**Files:**
- Modify: `Sources/RestEyesCore/Config.swift`
- Test: `Tests/RestEyesCoreTests/ConfigTests.swift`

**Interfaces:**
- Consumes: 无
- Produces: `Config.pauseMinutes: [Double]`(默认 `[60]`,保证非空、升序、无重复、≤ 6 项)、`Config.allowPauseSkip: Bool`(默认 `true`)

- [ ] **Step 1: 写失败的测试**(追加到 `ConfigTests` 类末尾)

```swift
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
```

- [ ] **Step 2: 提交并推送,确认 CI 失败**

```bash
git add Tests/RestEyesCoreTests/ConfigTests.swift
git commit -m "test(config): pause_minutes + allow_pause_skip (RED)"
```
推送并 watch(见 Global Constraints)。Expected: FAIL,编译错误 `value of type 'Config' has no member 'pauseMinutes'`。

- [ ] **Step 3: 实现**

在 `Config` 加 `public var pauseMinutes: [Double] = [60]`、`public var allowPauseSkip: Bool = true`;`defaultFileContent` 末尾追加 Global Constraints 里的两行(逐字);`parse` 加两个 `case`(`allow_pause_skip` 同其他 on/off 键)。列表解析放一个 `private static func parsePauseMinutes(_ value: String) -> [Double]?`,返回 `nil` 表示整键非法:按 `,` 与 `，` 切分 → 各段去空白 → 丢弃空段 → 每段 `Double(_)` 且 `v > 0 && v <= 1440`,否则 `nil` → 去重升序 → 结果为空或 `count > 6` 则 `nil`。

- [ ] **Step 4: 提交并推送,确认 CI 绿**

```bash
git add Sources/RestEyesCore/Config.swift
git commit -m "feat(config): add pause_minutes + allow_pause_skip"
```
Expected: `swift test` 全绿、build job 绿。

---

## Task 2: `BreakScheduler` 接受自定义时长 + 开关守卫

**Files:**
- Modify: `Sources/RestEyesCore/BreakScheduler.swift`
- Test: `Tests/RestEyesCoreTests/BreakSchedulerTests.swift`

**Interfaces:**
- Consumes: `Config.pauseMinutes`、`Config.allowPauseSkip`(Task 1)
- Produces: `@discardableResult public func pause(now: Date, minutes: Double) -> Bool`(取代 `pause(now:)`);删除 `BreakScheduler.pauseDuration`。`toggleSkipNext()`、`reload(config:now:)`、`resume(now:)` 签名不变。

- [ ] **Step 1: 机械迁移既有调用点**

```bash
perl -pi -e 's/\.pause\(now: (after\((?:[^()]|\([^()]*\))*\))\)/.pause(now: $1, minutes: 60)/g' Tests/RestEyesCoreTests/BreakSchedulerTests.swift
grep -n 'pause(now:' Tests/RestEyesCoreTests/BreakSchedulerTests.swift | grep -v 'minutes:'   # Expected: 无输出
```
同时给 `makeConfig` 加参数 `allowPauseSkip: Bool = true`(赋给 `c.allowPauseSkip`)。

- [ ] **Step 2: 写失败的测试**(追加到 `BreakSchedulerTests` 类末尾)

```swift
    // 自定义时长:暂停 2 分钟,到点自动恢复
    func testPauseWithCustomMinutesResumesAtDeadline() {
        let (s, phases, _) = makeScheduler(makeConfig())
        XCTAssertTrue(s.pause(now: after(10), minutes: 2))
        s.tick(now: after(129))
        XCTAssertEqual(s.phase, .paused)
        s.tick(now: after(130))                          // 10 + 120
        XCTAssertEqual(s.phase, .working)
        XCTAssertEqual(phases(), [.paused, .working])
    }

    func testPauseFractionalMinutes() {
        let (s, _, _) = makeScheduler(makeConfig())
        XCTAssertTrue(s.pause(now: t0, minutes: 0.5))
        s.tick(now: after(29))
        XCTAssertEqual(s.phase, .paused)
        s.tick(now: after(30))
        XCTAssertEqual(s.phase, .working)
    }

    // 短暂停也算一次连续计数
    func testShortPauseCountsOnce() {
        let (s, _, _) = makeScheduler(makeConfig())
        XCTAssertTrue(s.pause(now: after(10), minutes: 2))
        XCTAssertEqual(s.consecutiveSkips, 1)
    }

    // 开关关:pause 被拒,不计数、相位不变(max = 0 不限也一样拒)
    func testPauseRejectedWhenDisallowed() {
        let (s, phases, _) = makeScheduler(makeConfig(maxSkips: 0, allowPauseSkip: false))
        XCTAssertFalse(s.pause(now: after(10), minutes: 60))
        XCTAssertEqual(s.phase, .working)
        XCTAssertEqual(s.consecutiveSkips, 0)
        XCTAssertTrue(phases().isEmpty)
    }

    // 开关关:跳过勾不上,到点照常预警
    func testToggleSkipRefusedWhenDisallowed() {
        let (s, _, _) = makeScheduler(makeConfig(allowPauseSkip: false))
        s.toggleSkipNext()
        XCTAssertFalse(s.skipNextArmed)
        s.tick(now: after(60))
        XCTAssertEqual(s.phase, .warning)
        XCTAssertEqual(s.consecutiveSkips, 0)
    }

    // 勾选后 reload 关开关 → 勾选作废;到点前再开回来也不复活
    func testReloadDisallowClearsArmedSkip() {
        let (s, _, _) = makeScheduler(makeConfig())
        s.toggleSkipNext()
        s.reload(config: makeConfig(allowPauseSkip: false), now: after(10))
        XCTAssertFalse(s.skipNextArmed)
        s.reload(config: makeConfig(), now: after(20))
        s.tick(now: after(60))
        XCTAssertEqual(s.phase, .warning)
        XCTAssertEqual(s.consecutiveSkips, 0)
    }

    // 暂停中 reload 关开关 → 暂停不打断,按原 deadline 走完
    func testReloadDisallowKeepsOngoingPause() {
        let (s, _, _) = makeScheduler(makeConfig())
        XCTAssertTrue(s.pause(now: after(10), minutes: 60))
        s.reload(config: makeConfig(allowPauseSkip: false), now: after(20))
        s.tick(now: after(3609))
        XCTAssertEqual(s.phase, .paused)
        s.tick(now: after(3610))
        XCTAssertEqual(s.phase, .working)
    }

    // 开关关时「恢复计时」仍有效
    func testResumeStillWorksWhenDisallowed() {
        let (s, _, _) = makeScheduler(makeConfig())
        XCTAssertTrue(s.pause(now: after(10), minutes: 60))
        s.reload(config: makeConfig(allowPauseSkip: false), now: after(20))
        s.resume(now: after(30))
        XCTAssertEqual(s.phase, .working)
    }
```

- [ ] **Step 3: 提交并推送,确认 CI 失败**

```bash
git add Tests/RestEyesCoreTests/BreakSchedulerTests.swift
git commit -m "test(scheduler): custom pause minutes + allow_pause_skip guard (RED)"
```
Expected: FAIL,编译错误 `extra argument 'minutes' in call`。

- [ ] **Step 4: 实现**

- 删 `public static let pauseDuration`;`pause(now:minutes:)` 的 deadline 为 `now + minutes * 60`。守卫顺序:相位 → `config.allowPauseSkip` → `skipsExhausted`,任一不过返回 `false` 且不改任何状态。
- `toggleSkipNext()`:未勾选且开关关 → 直接返回(已勾选时照常可取消)。
- `reload(config:now:)`:赋值新配置后,若 `!config.allowPauseSkip` 则 `skipNextArmed = false`;其余逻辑不变(暂停不打断)。
- 不改 `advancePastWorkDeadline`(spec:该处「已勾选且开关关」不可达)。

- [ ] **Step 5: 提交并推送,确认 CI 绿**

```bash
git add Sources/RestEyesCore/BreakScheduler.swift Sources/RestEyes/main.swift
git commit -m "feat(scheduler): pause takes minutes; allow_pause_skip guards pause/skip"
```
Expected: 全绿。(`swift test` 会编译全部目标含 `RestEyes` 可执行文件,故本步须同时把 `main.swift` 里的 `scheduler.pause(now: Date())` 临时改为 `scheduler.pause(now: Date(), minutes: scheduler.config.pauseMinutes[0])` 一并提交,保持行为不变;Task 4 会整体替换该处。)

---

## Task 3: 菜单规则 `PauseSkipMenu` + 时长文案

**Files:**
- Create: `Sources/RestEyesCore/PauseSkipMenu.swift`
- Modify: `Sources/RestEyesCore/Format.swift`
- Test: `Tests/RestEyesCoreTests/PauseSkipMenuTests.swift`(新)、`Tests/RestEyesCoreTests/FormatTests.swift`

**Interfaces:**
- Consumes: `Phase`(既有)
- Produces:
  ```swift
  public struct PauseSkipMenu: Equatable {
      public var showSkip: Bool
      public var skipChecked: Bool
      public var skipEnabled: Bool
      public var pauseOptions: [Double]   // 要显示的暂停项(分钟);空 = 不显示任何暂停项
      public var pauseEnabled: Bool
      public var showResume: Bool         // 「恢复计时」;显示时始终可点
      public var showExhaustedHint: Bool
      public init(phase: Phase, skipNextArmed: Bool, skipsExhausted: Bool,
                  allowPauseSkip: Bool, pauseMinutes: [Double])
  }
  public static func Format.pauseLabel(minutes: Double) -> String
  ```

- [ ] **Step 1: 写失败的测试**

`Tests/RestEyesCoreTests/PauseSkipMenuTests.swift`,用一个私有辅助 `menu(_ phase: Phase, armed: Bool = false, exhausted: Bool = false, allowed: Bool = true)`(`pauseMinutes` 固定 `[2, 10, 60]`):

```swift
    func testWorkingShowsAllPauseOptions() {
        let m = menu(.working)
        XCTAssertTrue(m.showSkip); XCTAssertTrue(m.skipEnabled); XCTAssertFalse(m.skipChecked)
        XCTAssertEqual(m.pauseOptions, [2, 10, 60]); XCTAssertTrue(m.pauseEnabled)
        XCTAssertFalse(m.showResume); XCTAssertFalse(m.showExhaustedHint)
    }
    func testWarningKeepsPauseEnabled() {
        XCTAssertTrue(menu(.warning).pauseEnabled)
    }
    func testPausedCollapsesToResume() {
        let m = menu(.paused)
        XCTAssertEqual(m.pauseOptions, []); XCTAssertTrue(m.showResume); XCTAssertTrue(m.showSkip)
    }
    func testDisallowedHidesSkipAndPause() {
        let m = menu(.working, exhausted: true, allowed: false)
        XCTAssertFalse(m.showSkip); XCTAssertEqual(m.pauseOptions, [])
        XCTAssertFalse(m.showResume); XCTAssertFalse(m.showExhaustedHint)
    }
    func testDisallowedWhilePausedStillShowsResume() {
        XCTAssertTrue(menu(.paused, allowed: false).showResume)
    }
    func testExhaustedShowsHintAndGreysOut() {
        let m = menu(.working, exhausted: true)
        XCTAssertTrue(m.showExhaustedHint); XCTAssertFalse(m.pauseEnabled); XCTAssertFalse(m.skipEnabled)
        XCTAssertEqual(m.pauseOptions, [2, 10, 60])        // 置灰而非隐藏
    }
    func testExhaustedButArmedKeepsSkipClickable() {
        let m = menu(.working, armed: true, exhausted: true)
        XCTAssertTrue(m.skipEnabled); XCTAssertTrue(m.skipChecked)
    }
    func testExhaustedWhilePausedShowsHint() {
        let m = menu(.paused, exhausted: true)
        XCTAssertTrue(m.showExhaustedHint); XCTAssertTrue(m.showResume)
    }
    func testRestingGreysWithoutHint() {
        let m = menu(.resting, exhausted: true)
        XCTAssertFalse(m.showExhaustedHint); XCTAssertFalse(m.pauseEnabled); XCTAssertFalse(m.skipEnabled)
    }
```

`FormatTests` 追加:

```swift
    func testPauseLabel() {
        XCTAssertEqual(Format.pauseLabel(minutes: 2), "2 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 10), "10 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 60), "1 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 120), "2 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 1440), "24 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 90), "90 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 1.5), "1.5 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 0.5), "30 秒")
    }
```

- [ ] **Step 2: 提交并推送,确认 CI 失败**

```bash
git add Tests/RestEyesCoreTests/PauseSkipMenuTests.swift Tests/RestEyesCoreTests/FormatTests.swift
git commit -m "test(menu): PauseSkipMenu rules + pause label (RED)"
```
Expected: FAIL,`cannot find 'PauseSkipMenu' in scope`。

- [ ] **Step 3: 实现**

`PauseSkipMenu.init` 的规则(即 spec「菜单」一节,沿用现 `StatusItem.update` 的置灰逻辑):

```
showSkip          = allowPauseSkip
skipChecked       = skipNextArmed
skipEnabled       = phase != .resting && (!skipsExhausted || skipNextArmed)
pauseOptions      = (allowPauseSkip && phase != .paused) ? pauseMinutes : []
pauseEnabled      = phase != .resting && !skipsExhausted
showResume        = phase == .paused
showExhaustedHint = allowPauseSkip && skipsExhausted && phase != .resting
```

`Format.pauseLabel`:`< 1` 分钟 → `"\(Int((minutes * 60).rounded())) 秒"`;整数且被 60 整除 → `"N 小时"`;整数 → `"N 分钟"`;其余 → `String(format: "%g", minutes) + " 分钟"`。

- [ ] **Step 4: 提交并推送,确认 CI 绿**

```bash
git add Sources/RestEyesCore/PauseSkipMenu.swift Sources/RestEyesCore/Format.swift
git commit -m "feat(menu): PauseSkipMenu visibility rules + Format.pauseLabel"
```

---

## Task 4: 菜单胶水层 + 文档与版本

**Files:**
- Modify: `Sources/RestEyes/StatusItem.swift`、`Sources/RestEyes/main.swift`、`README.md`、`Resources/Info.plist`

**Interfaces:**
- Consumes: `PauseSkipMenu`、`Format.pauseLabel`(Task 3);`BreakScheduler.pause(now:minutes:)`(Task 2)
- Produces: `StatusItemController` 新接口 —— `var onPause: ((Double) -> Void)?`、`var onResume: (() -> Void)?`(取代 `onPauseToggle`);`func update(phase: Phase, remaining: TimeInterval, menu: PauseSkipMenu)`

- [ ] **Step 1: `StatusItem.swift`**

- 「立即休息」之后依次为:提示行(置灰,文案逐字 `已达连续上限,请先完成一次休息`)、跳过项、动态暂停项、`恢复计时` 项,再接原分隔线。删除旧 `suffix` 逻辑与固定 `pauseItem`。
- 暂停项仅在 `menu.pauseOptions` 与上次不同时重建:移除旧项,在恢复项之前按序插入 `暂停 \(Format.pauseLabel(minutes: m))`,`representedObject = m`,action 读取 `sender.representedObject as? Double` 调 `onPause`。
- 每次 `update`:`hintItem.isHidden = !menu.showExhaustedHint`;`skipItem.isHidden = !menu.showSkip`、`.isEnabled = menu.skipEnabled`、`.state = menu.skipChecked ? .on : .off`;各暂停项 `.isEnabled = menu.pauseEnabled`;`resumeItem.isHidden = !menu.showResume`(恒 `isEnabled = true`)。倒计时行逻辑不变。

- [ ] **Step 2: `main.swift`**

- `onTick` 改为 `statusItem.update(phase:remaining:menu:)`,`menu` 用 `PauseSkipMenu(phase: info.phase, skipNextArmed: scheduler.skipNextArmed, skipsExhausted: info.skipsExhausted, allowPauseSkip: scheduler.config.allowPauseSkip, pauseMinutes: scheduler.config.pauseMinutes)`。
- `onPauseToggle` 换成 `onPause = { minutes in scheduler.pause(now: Date(), minutes: minutes) }` 与 `onResume = { scheduler.resume(now: Date()) }`(均 `[weak self]`)。

- [ ] **Step 3: 文档与版本**

- `Resources/Info.plist`:`CFBundleShortVersionString` `0.1.14`,`CFBundleVersion` `15`。
- `README.md`:
  - 配置表在 `require_full_rest` 后加两行:`pause_minutes` | `60` | 菜单里的暂停时长(分钟,可用小数),逗号分隔多个,如 `2, 10, 60`;最多 6 个,任一非法则回退 `60`;`allow_pause_skip` | `on` | `off` = 菜单不提供暂停与跳过(「解锁」按钮与 ESC×10 后门不受影响)。
  - 「状态栏菜单」一行改为:`距下次休息倒计时 / 立即休息 / 跳过下次休息 / 暂停 N 分钟…(按 pause_minutes)⇄ 恢复计时 / 打开配置文件 / 重新加载配置 / 退出`。
  - 验收清单:「菜单七项」改为「菜单各项」;把「第三次点『暂停 1 小时』→ … 标题显示『(已达连续上限…)』」改为「→ 暂停项与跳过项置灰,上方出现一行『已达连续上限,请先完成一次休息』」;「休息中观察:两项虽置灰,标题**不带**…后缀」改为「…置灰,但**不显示**上限提示行」。
  - 验收清单追加:
    - `pause_minutes = 2, 10, 60` 重载后菜单出现三项暂停;点「暂停 2 分钟」→ 2 分钟后自动恢复。
    - 暂停中菜单只剩「恢复计时」一项暂停相关项。
    - `allow_pause_skip = off` 重载后跳过与暂停项消失;到点照常预警、休息;「解锁」按钮与 ESC×10 照旧可用。
    - 暂停中改为 `allow_pause_skip = off` 并重载 → 「恢复计时」仍在且可点,暂停到点自动恢复。
    - `pause_minutes = abc` → 菜单只有「暂停 1 小时」。

- [ ] **Step 4: 提交并推送,确认 CI 全绿(含 release build 与 app 打包)**

```bash
git add Sources/RestEyes/StatusItem.swift Sources/RestEyes/main.swift README.md Resources/Info.plist
git commit -m "feat(ui): multiple pause durations + allow_pause_skip in menu; README + bump 0.1.14"
```
Expected: `swift test` 绿、`Build release (arm64)` 绿、`Assemble app bundle` 绿。AppKit 层的行为由用户在 Mac 上按 README 新增的验收项手动确认。
