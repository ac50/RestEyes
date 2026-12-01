import AppKit
import RestEyesCore

final class StatusItemController: NSObject {

    var onBreakNow: (() -> Void)?
    var onToggleSkipNext: (() -> Void)?
    var onPause: ((Double) -> Void)?       // 参数:暂停分钟数
    var onResume: (() -> Void)?
    var onOpenConfig: (() -> Void)?
    var onReloadConfig: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let countdownItem = NSMenuItem()
    private let hintItem = NSMenuItem()
    private let skipItem = NSMenuItem()
    private let resumeItem = NSMenuItem()
    private var pauseItems: [NSMenuItem] = []
    private var currentPauseOptions: [Double] = []

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "eye", accessibilityDescription: "RestEyes")
            image?.isTemplate = true
            button.image = image
        }

        menu.autoenablesItems = false

        countdownItem.title = "距下次休息 --:--"
        countdownItem.isEnabled = false
        menu.addItem(countdownItem)
        menu.addItem(.separator())

        menu.addItem(makeItem(title: "立即休息", action: #selector(breakNowClicked)))

        hintItem.title = "已达连续上限,请先完成一次休息"
        hintItem.isEnabled = false
        hintItem.isHidden = true
        menu.addItem(hintItem)

        skipItem.title = "跳过下次休息"
        skipItem.target = self
        skipItem.action = #selector(skipClicked)
        menu.addItem(skipItem)

        // 暂停项按 pause_minutes 动态插在 skipItem 与 resumeItem 之间(见 rebuildPauseItems)
        resumeItem.title = "恢复计时"
        resumeItem.target = self
        resumeItem.action = #selector(resumeClicked)
        resumeItem.isHidden = true
        menu.addItem(resumeItem)
        menu.addItem(.separator())

        menu.addItem(makeItem(title: "打开配置文件", action: #selector(openConfigClicked)))
        menu.addItem(makeItem(title: "重新加载配置", action: #selector(reloadClicked)))
        menu.addItem(.separator())

        let quit = makeItem(title: "退出 RestEyes", action: #selector(quitClicked))
        quit.keyEquivalent = "q"
        menu.addItem(quit)

        statusItem.menu = menu
    }

    func update(phase: Phase, remaining: TimeInterval, menu model: PauseSkipMenu) {
        switch phase {
        case .working:
            countdownItem.title = "距下次休息 \(Format.mmss(remaining))"
        case .warning:
            countdownItem.title = "即将休息…"
        case .resting:
            countdownItem.title = "休息中 \(Format.mmss(remaining))"
        case .paused:
            countdownItem.title = "已暂停(\(Format.mmss(remaining)) 后恢复)"
        }

        if model.pauseOptions != currentPauseOptions {
            rebuildPauseItems(model.pauseOptions)
        }

        hintItem.isHidden = !model.showExhaustedHint

        skipItem.isHidden = !model.showSkip
        skipItem.isEnabled = model.skipEnabled
        skipItem.state = model.skipChecked ? .on : .off

        for item in pauseItems { item.isEnabled = model.pauseEnabled }

        resumeItem.isHidden = !model.showResume
        resumeItem.isEnabled = true            // 恢复永不被禁用,否则会被锁死在暂停里
    }

    /// 只在暂停选项变化时调用(配置重载 / 进出暂停),避免每秒重建菜单。
    private func rebuildPauseItems(_ options: [Double]) {
        for item in pauseItems { menu.removeItem(item) }
        pauseItems = options.map { minutes in
            let item = makeItem(title: "暂停 \(Format.pauseLabel(minutes: minutes))",
                                action: #selector(pauseClicked(_:)))
            item.representedObject = minutes
            return item
        }
        let insertAt = menu.index(of: resumeItem)
        for (offset, item) in pauseItems.enumerated() {
            menu.insertItem(item, at: insertAt + offset)
        }
        currentPauseOptions = options
    }

    private func makeItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func breakNowClicked() { onBreakNow?() }
    @objc private func skipClicked() { onToggleSkipNext?() }
    @objc private func pauseClicked(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Double else { return }
        onPause?(minutes)
    }
    @objc private func resumeClicked() { onResume?() }
    @objc private func openConfigClicked() { onOpenConfig?() }
    @objc private func reloadClicked() { onReloadConfig?() }
    @objc private func quitClicked() { onQuit?() }
}
