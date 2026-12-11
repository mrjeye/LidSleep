import AppKit
import IOKit
import IOKit.ps
import Security

private enum LidSleep {
    static var enabled: Bool? { property("SleepDisabled").map { !$0 } }
    static var lidClosed: Bool? { property("AppleClamshellState") }

    private static func property(_ name: String) -> Bool? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("IOPMrootDomain")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        let value = IORegistryEntryCreateCFProperty(service, name as CFString, nil, 0)
        return value?.takeRetainedValue() as? Bool
    }
}

private actor AdministratorAuthorization {
    private var authorization: AuthorizationRef?

    func request() -> OSStatus {
        if authorization == nil {
            let status = AuthorizationCreate(nil, nil, [], &authorization)
            guard status == errAuthorizationSuccess else { return status }
        }
        guard let authorization else { return errAuthorizationInvalidRef }

        return kAuthorizationRightExecute.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { itemPointer in
                var rights = AuthorizationRights(count: 1, items: itemPointer)
                return AuthorizationCopyRights(authorization, &rights, nil,
                                               [.interactionAllowed, .extendRights, .preAuthorize], nil)
            }
        }
    }

    func setLidSleep(_ enabled: Bool) -> OSStatus {
        let status = request()
        guard status == errAuthorizationSuccess, let authorization else { return status }

        return SetLidSleepWithAuthorization(authorization, enabled)
    }

    func release() {
        if let authorization {
            AuthorizationFree(authorization, [.destroyRights])
            self.authorization = nil
        }
    }
}

private enum PowerSource: String, CaseIterable {
    case charger
    case battery

    var title: String {
        switch self {
        case .charger: "接通充电器"
        case .battery: "电池供电"
        }
    }

    var preferenceKey: String { "lidSleep.\(rawValue)" }

    static var current: Self? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return nil }
        switch type as String {
        case kIOPSACPowerValue: return .charger
        case kIOPSBatteryPowerValue: return .battery
        default: return nil
        }
    }
}

private final class StatusSwitch: NSButton {
    override var intrinsicContentSize: NSSize { NSSize(width: 54, height: 24) }

    init() {
        super.init(frame: .zero)
        setButtonType(.pushOnPushOff)
        isBordered = false
        allowsMixedState = true
        setAccessibilityRole(.checkBox)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override var state: NSControl.StateValue {
        didSet {
            guard state != oldValue else { return }
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    override func accessibilityValue() -> Any? { NSNumber(value: state.rawValue) }

    override func draw(_ dirtyRect: NSRect) {
        // The track represents the setting even when the menu popover is not key.
        let track = bounds.insetBy(dx: 1, dy: 1)
        let radius = track.height / 2
        let isOn = state == .on
        let fill = isOn ? NSColor.systemBlue : NSColor.quaternaryLabelColor
        if isOn && !isEnabled {
            fill.withAlphaComponent(0.55).setFill()
        } else {
            fill.setFill()
        }
        NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).fill()

        let inset: CGFloat = 2
        let knobWidth = track.width * 0.59
        let knobX: CGFloat = switch state {
        case .on: track.maxX - knobWidth - inset
        case .mixed: track.midX - knobWidth / 2
        default: track.minX + inset
        }
        let knob = NSRect(x: knobX, y: track.minY + inset, width: knobWidth, height: track.height - 2 * inset)
        NSColor.white.withAlphaComponent(isEnabled ? 0.9 : 0.65).setFill()
        NSBezierPath(roundedRect: knob, xRadius: knob.height / 2, yRadius: knob.height / 2).fill()
    }
}

@MainActor
private final class PowerRow {
    let title = NSTextField(labelWithString: "")
    let outcome = NSTextField(labelWithString: "")
    let spinner = NSProgressIndicator()
    let toggle = StatusSwitch()
    let view = NSStackView()

    init(source: PowerSource) {
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        outcome.font = .systemFont(ofSize: 12)
        outcome.textColor = .secondaryLabelColor
        let labels = NSStackView(views: [title, outcome])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityLabel("正在应用")
        spinner.widthAnchor.constraint(equalToConstant: 16).isActive = true
        spinner.heightAnchor.constraint(equalToConstant: 16).isActive = true
        toggle.setAccessibilityLabel("\(source.title)时阻止合盖休眠")
        view.alignment = .centerY
        for element in [labels, spacer, spinner, toggle] { view.addArrangedSubview(element) }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let administrator = AdministratorAuthorization()
    private let defaults = UserDefaults.standard
    private var hasAuthorization = false
    private var isAuthorizing = false
    private var isTerminating = false
    private var isRestarting = false
    private var applyingSource: PowerSource?
    private var powerSource: PowerSource?
    private var preferences: [PowerSource: Bool] = [:]
    private var powerNotifications: CFRunLoopSource?
    private var refreshTimer: Timer?
    private let panel = NSPopover()
    private let rows = Dictionary(uniqueKeysWithValues: PowerSource.allCases.map { ($0, PowerRow(source: $0)) })
    private let statusLabel = NSTextField(labelWithString: "")
    private let lockSwitch = StatusSwitch()
    private let lockStatus = NSTextField(labelWithString: "")
    private let lockPreferenceKey = "lockOnLidClose"
    private var lidClosed: Bool?
    private var lidNotificationPort: IONotificationPortRef?
    private var lidNotifier: io_object_t = 0
    private let authorizeButton = NSButton(title: "授权", target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        startLidMonitoring()
        configurePanel()
        observePower()
        requestAuthorization()
        refreshTimer = Timer.scheduledTimer(timeInterval: 2, target: self,
                                            selector: #selector(observePower), userInfo: nil, repeats: true)

        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().observePower()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            powerNotifications = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !isRestarting, !isTerminating, let executable = Bundle.main.executableURL else { return false }
        isRestarting = true
        let replacement = Process()
        replacement.executableURL = executable
        replacement.arguments = ["--replace-existing"]
        do {
            try replacement.run()
            sender.terminate(nil)
        } catch {
            isRestarting = false
            showError("无法重启 LidSleep：\(error.localizedDescription)")
        }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isTerminating = true
        refreshTimer?.invalidate()
        if lidNotifier != 0 { IOObjectRelease(lidNotifier) }
        if let lidNotificationPort { IONotificationPortDestroy(lidNotificationPort) }
        if let powerNotifications { CFRunLoopSourceInvalidate(powerNotifications) }
        Task {
            await administrator.release()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func startLidMonitoring() {
        lidClosed = LidSleep.lidClosed
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let result = IOServiceAddInterestNotification(port, service, kIOGeneralInterest, { context, _, message, argument in
            guard let context, IsClamshellChangeMessage(message) else { return }
            let closed = UInt(bitPattern: argument) & 1 != 0
            MainActor.assumeIsolated {
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().updateLid(closed)
            }
        }, Unmanaged.passUnretained(self).toOpaque(), &lidNotifier)
        guard result == KERN_SUCCESS, let source = IONotificationPortGetRunLoopSource(port) else {
            if lidNotifier != 0 { IOObjectRelease(lidNotifier); lidNotifier = 0 }
            IONotificationPortDestroy(port)
            return
        }
        lidNotificationPort = port
        CFRunLoopAddSource(CFRunLoopGetMain(), source.takeUnretainedValue(), .commonModes)
    }

    private func updateLid(_ closed: Bool) {
        let justClosed = closed && lidClosed == false
        lidClosed = closed
        if justClosed && !isTerminating && defaults.bool(forKey: lockPreferenceKey) {
            LockScreen()
        }
    }

    @objc private func setLidLock(_ sender: StatusSwitch) {
        defaults.set(sender.state == .on, forKey: lockPreferenceKey)
        refreshLockStatus()
    }

    private func refreshLockStatus() {
        let enabled = defaults.bool(forKey: lockPreferenceKey)
        lockSwitch.state = enabled && lockSwitch.isEnabled ? .on : .off
        if lockSwitch.isEnabled {
            lockStatus.stringValue = enabled ? "合盖后需要解锁" : "合盖锁屏已关闭"
        } else {
            lockStatus.stringValue = "此 Mac 暂不支持合盖锁屏"
        }
    }

    @objc private func observePower() {
        if let closed = LidSleep.lidClosed { updateLid(closed) }
        // Seed both modes from the existing system setting on first launch.
        if let enabled = LidSleep.enabled {
            for source in PowerSource.allCases where preferences[source] == nil {
                let value = defaults.object(forKey: source.preferenceKey) as? Bool ?? enabled
                save(value, for: source)
            }
        }
        let source = PowerSource.current
        let changed = source != powerSource
        powerSource = source
        refresh()
        if changed { applyCurrentPreference() }
    }

    private func save(_ enabled: Bool, for source: PowerSource) {
        preferences[source] = enabled
        defaults.set(enabled, forKey: source.preferenceKey)
    }

    private func refresh() {
        guard let button = item.button else { return }
        let enabled = LidSleep.enabled
        let outcome = enabled.map { $0 ? "现在合盖会睡眠" : "现在合盖不会睡眠" } ?? "无法读取当前睡眠状态"
        let symbol: String = switch enabled {
        case true?: "moon.zzz.fill"
        case false?: "moon.zzz"
        case nil: "questionmark.circle"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: outcome)
        image?.isTemplate = true
        button.image = image
        button.toolTip = outcome + " · 单击打开控制面板"
        button.setAccessibilityLabel(outcome)
        statusLabel.stringValue = outcome
        authorizeButton.isHidden = hasAuthorization || isAuthorizing

        for (source, row) in rows {
            let isCurrent = powerSource == source
            let displayed = isCurrent ? enabled : preferences[source]
            row.title.stringValue = source.title + (isCurrent ? "（当前）" : "")
            row.outcome.stringValue = displayed.map { $0 ? "合盖会睡眠" : "合盖不会睡眠" } ?? "暂时无法读取状态"
            row.toggle.state = displayed.map { $0 ? .off : .on } ?? .mixed
            row.toggle.isEnabled = !isTerminating && powerSource != nil && displayed != nil
                && (!isCurrent || (hasAuthorization && applyingSource == nil))
            row.toggle.toolTip = isCurrent && !hasAuthorization ? "请先点击下方的授权" : "打开时阻止合盖休眠"
            if applyingSource == source || (isCurrent && isAuthorizing) {
                row.spinner.startAnimation(nil)
            } else {
                row.spinner.stopAnimation(nil)
            }
        }
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            let quit = NSMenuItem(title: "退出 LidSleep", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            quit.target = NSApp
            menu.addItem(quit)
            let edge = sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.minX, y: edge), in: sender)
            return
        }
        if panel.isShown {
            panel.close()
        } else {
            observePower()
            if #available(macOS 14, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
            panel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    func popoverDidShow(_ notification: Notification) {
        panel.contentViewController?.view.window?.makeKey()
    }

    @objc private func toggleLidSleep(_ sender: StatusSwitch) {
        guard let source = rows.first(where: { $0.value.toggle === sender })?.key else { return }
        let desired = sender.state == .off
        guard !isTerminating, let currentSource = PowerSource.current else {
            refresh()
            return
        }
        powerSource = currentSource
        if source == currentSource {
            applyCurrentPreference(requested: desired)
        } else {
            save(desired, for: source)
            refresh()
            applyCurrentPreference()
        }
    }

    private func applyCurrentPreference(requested: Bool? = nil) {
        guard !isTerminating, hasAuthorization, applyingSource == nil,
              let source = powerSource, let desired = requested ?? preferences[source],
              let current = LidSleep.enabled else {
            refresh()
            return
        }
        guard current != desired else {
            if requested != nil { save(current, for: source) }
            refresh()
            return
        }
        applyingSource = source
        refresh()
        Task {
            let status = await administrator.setLidSleep(desired)
            if status == errAuthorizationSuccess {
                for _ in 0..<20 {
                    if LidSleep.enabled == desired { break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            let actual = LidSleep.enabled
            let latestSource = PowerSource.current
            if requested != nil, let actual {
                // The live value belongs to this mode only while it is still supplying power.
                if status == errAuthorizationSuccess && actual == desired {
                    save(desired, for: source)
                } else if latestSource == source {
                    save(actual, for: source)
                }
            }
            applyingSource = nil
            if status != errAuthorizationSuccess { hasAuthorization = false }
            powerSource = latestSource
            refresh()
            guard !isTerminating else { return }
            if status == errAuthorizationCanceled { return }
            if status != errAuthorizationSuccess {
                showError("管理员授权或系统命令执行失败（\(status)）。")
            } else if latestSource != source || (requested == nil && preferences[source] != desired) {
                applyCurrentPreference()
            } else if actual != desired {
                showError("系统尚未确认新的睡眠状态。")
            }
        }
    }

    private func configurePanel() {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let title = NSTextField(labelWithString: "阻止合盖休眠")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let header = NSStackView(views: [icon, title])
        header.alignment = .centerY
        header.spacing = 8

        authorizeButton.target = self
        authorizeButton.action = #selector(requestAuthorization)
        authorizeButton.toolTip = "应用合盖睡眠设置需要管理员授权"
        authorizeButton.controlSize = .small
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 12)
        let footer = NSStackView(views: [statusLabel, authorizeButton])
        footer.alignment = .centerY
        footer.spacing = 8

        let powerRows = PowerSource.allCases.compactMap { rows[$0] }
        for row in powerRows {
            row.toggle.target = self
            row.toggle.action = #selector(toggleLidSleep(_:))
        }
        let lockTitle = NSTextField(labelWithString: "合盖锁屏")
        lockTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        let lockSpacer = NSView()
        lockSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        lockSwitch.target = self
        lockSwitch.action = #selector(setLidLock(_:))
        lockSwitch.setAccessibilityLabel("合盖锁屏")
        lockSwitch.isEnabled = lidClosed != nil && CanLockScreen()
        lockStatus.font = .systemFont(ofSize: 12)
        lockStatus.textColor = .secondaryLabelColor
        refreshLockStatus()
        let lockLabels = NSStackView(views: [lockTitle, lockStatus])
        lockLabels.orientation = .vertical
        lockLabels.alignment = .leading
        lockLabels.spacing = 3
        let lockHeader = NSStackView(views: [lockLabels, lockSpacer, lockSwitch])
        lockHeader.alignment = .centerY
        let lockHelp = NSTextField(wrappingLabelWithString: "阻止休眠时，锁屏后任务继续运行。关闭此开关后，是否需要解锁由 macOS 决定。")
        lockHelp.isHidden = !lockSwitch.isEnabled
        lockHelp.font = .systemFont(ofSize: 12)
        lockHelp.textColor = .secondaryLabelColor
        let separator = NSBox()
        separator.boxType = .separator
        let content = NSStackView(views: [header] + powerRows.map(\.view) + [footer, separator, lockHeader, lockHelp])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        let panelSize = NSSize(width: 308, height: 247)
        let controller = NSViewController()
        controller.view = NSView(frame: NSRect(origin: .zero, size: panelSize))
        controller.view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: controller.view.topAnchor, constant: 12),
            content.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor, constant: -16),
        ] + (powerRows.map(\.view) + [separator, lockHeader, lockHelp]).map {
            $0.widthAnchor.constraint(equalTo: content.widthAnchor)
        })
        panel.delegate = self
        panel.behavior = .transient
        panel.contentViewController = controller
        panel.contentSize = panelSize
    }

    @objc private func requestAuthorization() {
        guard !isAuthorizing, !isTerminating else { return }
        isAuthorizing = true
        refresh()
        Task {
            let status = await administrator.request()
            hasAuthorization = status == errAuthorizationSuccess
            isAuthorizing = false
            observePower()
            applyCurrentPreference()
            if !isTerminating && status != errAuthorizationSuccess && status != errAuthorizationCanceled {
                showError("无法获取管理员权限（\(status)）。请在控制面板中重试。")
            }
        }
    }

    private func showError(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "无法应用合盖睡眠设置"
        alert.informativeText = message
        alert.runModal()
    }
}

// Keep the lock open for the life of the process, including across copies of the app.
let lockPath = FileManager.default.temporaryDirectory.appendingPathComponent("local.LidSleep.lock").path
let instanceLock = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
guard instanceLock >= 0 else { exit(EXIT_FAILURE) }
if flock(instanceLock, LOCK_EX | LOCK_NB) != 0 {
    guard errno == EWOULDBLOCK else { exit(EXIT_FAILURE) }
    if !CommandLine.arguments.contains("--replace-existing") {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for existing in NSRunningApplication.runningApplications(withBundleIdentifier: "local.LidSleep")
            where existing.processIdentifier != ownPID {
            existing.terminate()
        }
    }

    let deadline = ProcessInfo.processInfo.systemUptime + 15
    while flock(instanceLock, LOCK_EX | LOCK_NB) != 0 {
        guard errno == EWOULDBLOCK, ProcessInfo.processInfo.systemUptime < deadline else {
            exit(EXIT_FAILURE)
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
}

let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
