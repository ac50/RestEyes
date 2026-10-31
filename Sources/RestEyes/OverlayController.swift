import AppKit
import RestEyesCore

final class OverlayController: NSObject {

    var onUnlockRequested: (() -> Void)?

    override init() {
        super.init()
        trackUserApp()
        // 解锁后系统把前台还给锁屏前的 RestEyes(无窗口)时立即补还,不靠猜等待时长
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: NSApp, queue: .main) { [weak self] _ in
            self?.returnFocusIfPending()
        }
    }

    // MARK: - 焦点归还
    //
    // 休息期间 assertFrontmost 每秒把 RestEyes 抢到前台;撤遮罩后 RestEyes 无窗口,
    // 焦点悬空,须点一下才能回去。故记下休息前的用户 app,遮罩全撤后把前台还给它
    // (激活一个 app 会恢复其自身的 key window,即休息前聚焦的那个窗口)。
    // 锁屏路不在黑窗下提前归还(那时用户看不见,按键如 ESC×10 多按的、抢先输的密码
    // 会落进被遮住的 app),待锁屏界面盖上、黑窗撤除时才归还;请求被丢弃则 didBecomeActive /
    // 解锁后补查时重试。

    /// 休息前最近一次被激活的用户 app;遮罩在场期间冻结,不被休息中自行弹出的 app 顶替。
    private var lastUserApp: NSRunningApplication?

    /// 休息已结束、焦点尚未确认还回去。有用户 app 到前台即清除(焦点已不悬空)。
    private var focusReturnPending = false

    private func trackUserApp() {
        lastUserApp = Self.asUserApp(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = Self.asUserApp(note.userInfo?[NSWorkspace.applicationUserInfoKey]
                                           as? NSRunningApplication) else { return }
            focusReturnPending = false
            if !isShieldActive { lastUserApp = app }
        }
    }

    /// 用户 app:.regular,或第三方的 .accessory(如隐藏 Dock 图标的 iTerm2);
    /// 排除 RestEyes 自身与苹果系统 UI(loginwindow、SecurityAgent 等锁屏/解锁时会抢前台)。
    private static func asUserApp(_ app: NSRunningApplication?) -> NSRunningApplication? {
        guard let app, app != NSRunningApplication.current else { return nil }
        switch app.activationPolicy {
        case .regular:
            return app
        case .accessory where !(app.bundleIdentifier ?? "").hasPrefix("com.apple."):
            return app
        default:
            return nil
        }
    }

    /// 有待还焦点、遮罩已全撤、RestEyes 仍是前台(焦点悬空)时,把前台还给休息前的 app;否则 no-op,
    /// 不抢用户已在用的 app。激活请求可能被系统静默丢弃(如解锁过渡中),故不在此清 pending,
    /// 等 didActivate 确认;之后 didBecomeActive / 解锁补查会再试。目标已退出则放弃。
    func returnFocusIfPending() {
        guard focusReturnPending, !isShieldActive, NSApp.isActive else { return }
        guard let app = lastUserApp, !app.isTerminated else {
            focusReturnPending = false
            return
        }
        NSApp.yieldActivation(to: app)   // macOS 14+ 协作式激活:前台 app 主动让出
        app.activate(options: [])
    }

    // MARK: - 预警浮窗

    private var warningWindow: NSPanel?
    private var warningLabel: NSTextField?

    func showWarning(secondsRemaining: Int) {
        if warningWindow == nil {
            buildWarningWindow()
        }
        warningLabel?.stringValue = "\(secondsRemaining) 秒后休息"
        if let screen = NSScreen.main, let panel = warningWindow {
            let f = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: f.maxX - size.width - 20, y: f.minY + 20))
        }
        warningWindow?.orderFrontRegardless()
    }

    func hideWarning() {
        warningWindow?.orderOut(nil)
    }

    private func buildWarningWindow() {
        let size = NSSize(width: 200, height: 56)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        content.layer?.cornerRadius = 12

        let label = NSTextField(labelWithString: "")
        label.textColor = .white
        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        panel.contentView = content
        warningWindow = panel
        warningLabel = label
    }

    // MARK: - 休息遮罩

    private var restWindows: [NSWindow] = []
    private var countdownLabels: [NSTextField] = []
    private var unlockButtons: [NSButton] = []
    private var keyMonitor: Any?
    private var activationTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var savedPresentationOptions: NSApplication.PresentationOptions = []

    private var config = Config()
    private var lastRemaining: TimeInterval = 0
    private var lastUnlockVisible = false
    private var escPressCount = 0
    private var lastEscPressAt = Date.distantPast
    private var isShieldActive = false

    func showRest(config: Config) {
        guard !isShieldActive else { return }
        isShieldActive = true
        self.config = config
        lastRemaining = config.restMinutes * 60
        lastUnlockVisible = (config.unlockAfter == .seconds(0))
        escPressCount = 0

        savedPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [
            .hideDock, .hideMenuBar,
            .disableProcessSwitching, .disableForceQuit,
            .disableSessionTermination, .disableHideApplication,
        ]

        buildRestWindows()
        updateRest(remaining: lastRemaining, unlockVisible: lastUnlockVisible)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
            return nil   // 吞掉所有按键
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.rebuildRestWindows()
        }

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.assertFrontmost()
        }
        RunLoop.main.add(timer, forMode: .common)
        activationTimer = timer

        assertFrontmost()
    }

    func updateRest(remaining: TimeInterval, unlockVisible: Bool) {
        guard isShieldActive else { return }
        lastRemaining = remaining
        lastUnlockVisible = unlockVisible
        let text = Format.mmss(remaining)
        for label in countdownLabels { label.stringValue = text }
        for button in unlockButtons { button.isHidden = !unlockVisible }
    }

    func hideRest() {
        guard isShieldActive else { return }
        detachRestInteraction()
        removeRestWindows()
    }

    /// 停掉遮罩交互(每秒抢焦点定时器、吞键监听、屏幕参数监听)并恢复 presentationOptions,
    /// 但保留黑窗在屏、isShieldActive 仍为 true。用于「休息结束→锁屏」:先停交互(让用户能
    /// 在锁屏界面输入密码),黑窗留到锁屏界面盖上后再由 removeRestWindows() 撤除。幂等。
    func detachRestInteraction() {
        if activationTimer != nil { focusReturnPending = true }   // 本次休息首次 detach = 休息结束
        activationTimer?.invalidate()
        activationTimer = nil
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let observer = screenObserver {
            NotificationCenter.default.removeObserver(observer)
            screenObserver = nil
        }
        NSApp.presentationOptions = savedPresentationOptions
    }

    /// 撤掉全部黑窗并复位遮罩状态,随后尝试归还待还的焦点;重复调用只会重试归还(仍待还且焦点悬空时)。
    /// 锁屏路通常在锁屏界面盖上后才走到这里,归还的焦点接不到用户看不见的按键;
    /// 5s 兜底(没锁上)时黑窗当面撤除,焦点随之归还。
    func removeRestWindows() {
        for window in restWindows { window.orderOut(nil) }
        restWindows = []
        countdownLabels = []
        unlockButtons = []
        isShieldActive = false
        returnFocusIfPending()
    }

    // MARK: - 私有

    private func handleKeyDown(_ event: NSEvent) {
        guard event.keyCode == 53 else { return }   // ESC
        let now = Date()
        if now.timeIntervalSince(lastEscPressAt) <= 1.5 {
            escPressCount += 1
        } else {
            escPressCount = 1
        }
        lastEscPressAt = now
        if escPressCount >= 10 {   // ESC×10 紧急后门,任何配置下有效
            escPressCount = 0
            onUnlockRequested?()
        }
    }

    private func assertFrontmost() {
        NSApp.activate(ignoringOtherApps: true)
        for window in restWindows { window.orderFrontRegardless() }
        restWindows.first?.makeKey()
    }

    private func rebuildRestWindows() {
        guard isShieldActive else { return }
        for window in restWindows { window.orderOut(nil) }
        restWindows = []
        countdownLabels = []
        unlockButtons = []
        buildRestWindows()
        updateRest(remaining: lastRemaining, unlockVisible: lastUnlockVisible)
        assertFrontmost()
    }

    private func buildRestWindows() {
        for screen in NSScreen.screens {
            let window = makeRestWindow(for: screen)
            restWindows.append(window)
            window.orderFrontRegardless()
        }
    }

    private func makeRestWindow(for screen: NSScreen) -> NSWindow {
        let window = KeyableWindow(contentRect: screen.frame,
                                   styleMask: .borderless,
                                   backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.backgroundColor = .black
        window.isOpaque = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false

        let content = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))

        let messageLabel = NSTextField(wrappingLabelWithString: config.message)
        messageLabel.textColor = .white
        messageLabel.font = .systemFont(ofSize: 40, weight: .medium)
        messageLabel.alignment = .center
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(messageLabel)

        let countdownLabel = NSTextField(labelWithString: "")
        countdownLabel.textColor = NSColor.white.withAlphaComponent(0.6)
        countdownLabel.font = .monospacedDigitSystemFont(ofSize: 28, weight: .regular)
        countdownLabel.alignment = .center
        countdownLabel.isHidden = !config.showCountdown
        countdownLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(countdownLabel)
        countdownLabels.append(countdownLabel)

        let unlockButton = NSButton(title: "解锁", target: self, action: #selector(unlockClicked))
        unlockButton.isBordered = false
        unlockButton.wantsLayer = true
        unlockButton.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        unlockButton.layer?.cornerRadius = 8
        unlockButton.contentTintColor = .white
        unlockButton.font = .systemFont(ofSize: 15, weight: .medium)
        unlockButton.isHidden = true
        unlockButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(unlockButton)
        unlockButtons.append(unlockButton)

        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: -20),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 40),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -40),
            countdownLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            countdownLabel.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: 24),
            unlockButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -30),
            unlockButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -30),
            unlockButton.widthAnchor.constraint(equalToConstant: 96),
            unlockButton.heightAnchor.constraint(equalToConstant: 40),
        ])

        window.contentView = content
        return window
    }

    @objc private func unlockClicked() {
        onUnlockRequested?()
    }
}

/// borderless 窗口默认拿不到键盘焦点,覆写以便吞键盘事件
private final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
