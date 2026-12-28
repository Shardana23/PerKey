import AppKit
import CoreGraphics
import SwiftUI
import ServiceManagement
import UserNotifications
import PerKeyCore

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    static let ignoreToken = "__ignore__"

    static var shared: AppController?

    let store = ConfigStore()
    lazy var engine = Engine(store: store)

    var agentMode = false
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var settingsModel: SettingsModel?
    private var setupModel: SetupModel?
    private var setupKeyHandler: ((DeviceInfo) -> Void)?
    private var alertWatchTimer: Timer?
    private var alertWatchDeadline: Date?
    private var pendingUnknown: [DeviceInfo] = []
    private var dismissedUnknown = Set<String>()
    private var openedByUser = false

    // MARK: Launch

    static func launch(args: [String]) {
        let controller = AppController()
        controller.agentMode = args.contains("--agent")
        // Finder and Launchpad pass a -psn_... argument when the user opens
        // the app; a login-item launch does not.
        controller.openedByUser = args.dropFirst().contains { $0.hasPrefix("-psn_") }
        shared = controller
        let app = NSApplication.shared
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        let hidden = store.config.menuBarHidden
        let launchedByUser = openedByUser || !launchAtLogin
        if hidden && !launchedByUser {
            // Started by the login item with the icon hidden: stay hidden.
            Log.write("menu bar icon hidden at launch")
        } else {
            if hidden {
                store.update { $0.menuBarHidden = false }
            }
            createStatusItem()
        }
        wireEngine()
        startPermissionFlow()
        engine.writeStatus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
        engine.writeStatus()
    }

    private func createStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = menuBarIcon("keyboard")
            button.imagePosition = .imageLeading
            button.toolTip = "PerKey"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        refreshStatusIcon()
    }

    /// Crisp monochrome version of the keyboard glyph used by the app icon.
    /// Template images let macOS tint it correctly in light and dark menus.
    private func menuBarIcon(_ symbol: String) -> NSImage {
        let side: CGFloat = 18
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let symbolImage = NSImage(
                systemSymbolName: symbol,
                accessibilityDescription: "PerKey"
            ), let configured = symbolImage.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 14.5, weight: .medium)
            ) else { return false }

            let size = configured.size
            guard size.width > 0, size.height > 0 else { return false }
            let scale = min(rect.width / size.width, rect.height / size.height)
            let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
            let origin = NSPoint(
                x: rect.midX - drawSize.width / 2,
                y: rect.midY - drawSize.height / 2
            )
            configured.draw(in: NSRect(origin: origin, size: drawSize))
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Hides the menu-bar icon. The engine keeps running; opening PerKey from
    /// Applications brings the icon back.
    func hideStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        store.update { $0.menuBarHidden = true }
    }

    /// Shows the icon again and remembers the choice.
    func restoreStatusItem() {
        if store.config.menuBarHidden {
            store.update { $0.menuBarHidden = false }
        }
        createStatusItem()
    }

    private func wireEngine() {
        engine.onSwitch = { [weak self] device, source in
            guard let self else { return }
            self.setupModel?.switchDetected(device: device, source: source)
            self.refreshStatusIcon()
        }
        engine.onUnknownDevice = { [weak self] device in
            self?.handleUnknown(device)
        }
        engine.onKeyEvent = { [weak self] device in
            self?.setupKeyHandler?(device)
        }
        engine.onStateChange = { [weak self] in
            self?.refreshStatusIcon()
        }
    }

    // MARK: Permission and engine

    private func startPermissionFlow() {
        // Two windows are shown together: the macOS permission alert and the
        // wizard, which explains how to use the alert's own button. The wizard
        // only verifies the result; it never opens the pane by itself.
        let status = KeyboardMonitor.permission()
        if status == .granted {
            startEngine()
        } else if status == .unknown {
            KeyboardMonitor.requestPermission()
        }
        presentOnboardingIfNeeded()
    }

    private func presentOnboardingIfNeeded() {
        guard !store.config.onboardingCompleted, setupWindow == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.setupWindow == nil else { return }
            self.openSetup(startingWith: nil, externalOnly: false)
            self.watchSystemAlertAndReposition()
        }
    }

    /// The permission alert is centred on screen, and so is the wizard, so one
    /// would cover the other. As soon as the alert appears, move the wizard to
    /// its side.
    private func watchSystemAlertAndReposition() {
        alertWatchDeadline = Date().addingTimeInterval(12)
        alertWatchTimer?.invalidate()
        alertWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let cgRect = SystemAlert.frame() {
                self.moveSetupWindow(avoiding: cgRect)
                self.alertWatchTimer?.invalidate()
                self.alertWatchTimer = nil
                return
            }
            if Date() > (self.alertWatchDeadline ?? Date()) {
                self.alertWatchTimer?.invalidate()
                self.alertWatchTimer = nil
            }
        }
    }

    private enum SystemAlert {
        static func frame() -> CGRect? {
            let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                    as? [[String: Any]] else { return nil }
            for info in list {
                guard (info[kCGWindowOwnerName as String] as? String) == "universalAccessAuthWarn",
                      let bounds = info[kCGWindowBounds as String] as? [String: Any],
                      let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else {
                    continue
                }
                return rect
            }
            return nil
        }
    }

    private func moveSetupWindow(avoiding cgRect: CGRect) {
        guard let window = setupWindow,
              let screen = window.screen ?? NSScreen.main else { return }

        // CGWindow bounds use a top-left origin; AppKit uses bottom-left.
        let mainHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let alert = CGRect(
            x: cgRect.minX,
            y: mainHeight - cgRect.maxY,
            width: cgRect.width,
            height: cgRect.height
        )

        let visible = screen.visibleFrame
        let size = window.frame.size
        let margin: CGFloat = 12
        let centeredY = visible.midY - size.height / 2
        let centeredX = visible.midX - size.width / 2

        // If the alert is on another display there is nothing to avoid.
        let alertCenter = CGPoint(x: alert.midX, y: alert.midY)
        guard let alertScreen = NSScreen.screens.first(where: {
            $0.frame.contains(alertCenter)
        }), alertScreen == screen else { return }

        let candidates = [
            CGPoint(x: alert.maxX + margin, y: centeredY),
            CGPoint(x: alert.minX - margin - size.width, y: centeredY),
            CGPoint(x: centeredX, y: alert.maxY + margin),
            CGPoint(x: centeredX, y: alert.minY - margin - size.height),
        ]

        for origin in candidates {
            let rect = CGRect(origin: origin, size: size)
            if visible.contains(rect) {
                window.setFrameOrigin(origin)
                return
            }
        }

        // No room beside the alert: fall back to the right edge of the screen.
        window.setFrameOrigin(
            CGPoint(x: visible.maxX - size.width - margin, y: centeredY)
        )
    }

    func startEngineIfNeeded() {
        guard KeyboardMonitor.permission() == .granted else { return }
        if !engine.monitor.isListening {
            _ = engine.start()
        }
        refreshStatusIcon()
    }

    /// Brings the setup window to the front, needed before capturing a key for
    /// the layout probe.
    func activateSetup() {
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    private func startEngine() {
        if let error = engine.start() {
            Log.write("engine could not start: \(error)")
        }
        refreshStatusIcon()
    }

    func openPrivacySettings() {
        // Registration happens at launch, so this only opens the pane: the row
        // for PerKey is already there and no dialog appears.
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        if let url { NSWorkspace.shared.open(url) }
    }

    /// Shows the app in Finder so it can be picked with the "+" button of the
    /// Input Monitoring pane.
    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    /// Restarts the app, which is sometimes needed before macOS applies a
    /// newly granted Input Monitoring permission to a running process.
    func relaunch() {
        // A relaunch comes from an explicit user action: bring the icon back.
        if store.config.menuBarHidden {
            store.update { $0.menuBarHidden = false }
        }
        let path = Bundle.main.bundlePath.replacingOccurrences(of: "'", with: "'\\''")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open -n '\(path)'"]
        do {
            try task.run()
        } catch {
            Log.write("relaunch failed: \(error)")
            return
        }
        NSApp.terminate(nil)
    }

    // MARK: Status icon and menu

    private func refreshStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbol = pendingUnknown.isEmpty ? "keyboard" : "keyboard.badge.ellipsis"
        button.image = menuBarIcon(symbol)
        button.title = engine.snapshot.permission != .granted ? " !" : ""
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let snapshot = engine.snapshot
        let current = InputSources.currentID()

        let status: String
        if snapshot.permission != .granted {
            status = L10n.t("Permesso “Monitoraggio input” mancante", "“Input Monitoring” permission missing")
        } else if snapshot.paused {
            status = L10n.t("PerKey è in pausa", "PerKey is paused")
        } else if snapshot.listening {
            status = "\(L10n.t("Attivo", "Active")) — \(InputSources.name(of: current))"
        } else {
            status = L10n.t("Non in ascolto", "Not listening")
        }
        let header = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if snapshot.permission != .granted {
            menu.addItem(NSMenuItem(
                title: L10n.t("Apri Monitoraggio input…", "Open Input Monitoring…"),
                action: #selector(openPrivacySettingsAction),
                keyEquivalent: ""
            ))
        }

        for device in pendingUnknown {
            let item = NSMenuItem(
                title: L10n.t(
                    "Nuova tastiera: \(device.displayName) — Configura…",
                    "New keyboard: \(device.displayName) — Configure…"
                ),
                action: #selector(configurePendingAction(_:)),
                keyEquivalent: ""
            )
            item.representedObject = device.stableID
            item.target = self
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let setup = NSMenuItem(
            title: L10n.t("Configura nuova tastiera…", "Set up a new keyboard…"),
            action: #selector(setupAction),
            keyEquivalent: ""
        )
        setup.target = self
        menu.addItem(setup)

        let settings = NSMenuItem(
            title: L10n.t("Impostazioni…", "Settings…"),
            action: #selector(settingsAction),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        let keyboards = NSMenuItem(
            title: L10n.t("Tastiere", "Keyboards"),
            action: nil,
            keyEquivalent: ""
        )
        keyboards.submenu = keyboardsMenu()
        menu.addItem(keyboards)

        menu.addItem(.separator())

        let pause = NSMenuItem(
            title: L10n.t("Pausa", "Pause"),
            action: #selector(togglePauseAction),
            keyEquivalent: ""
        )
        pause.state = snapshot.paused ? .on : .off
        pause.target = self
        menu.addItem(pause)

        let soundToggle = NSMenuItem(
            title: L10n.t("Suono al cambio", "Sound on switch"),
            action: #selector(toggleSoundAction),
            keyEquivalent: ""
        )
        soundToggle.state = store.config.soundEnabled ? .on : .off
        soundToggle.target = self
        menu.addItem(soundToggle)

        menu.addItem(volumeMenuItem())

        let sound = NSMenuItem(
            title: L10n.t("Prova suono", "Test sound"),
            action: #selector(testSoundAction),
            keyEquivalent: ""
        )
        sound.target = self
        sound.isEnabled = store.config.soundEnabled
        menu.addItem(sound)

        menu.addItem(.separator())

        let hide = NSMenuItem(
            title: L10n.t("Nascondi icona dalla barra dei menu", "Hide menu bar icon"),
            action: #selector(hideIconAction),
            keyEquivalent: ""
        )
        hide.target = self
        menu.addItem(hide)

        menu.addItem(.separator())

        let support = NSMenuItem(
            title: L10n.t("Offrimi un caffè…", "Buy me a coffee…"),
            action: #selector(supportAction),
            keyEquivalent: ""
        )
        support.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)
        support.target = self
        menu.addItem(support)

        let about = NSMenuItem(
            title: L10n.t("Informazioni su PerKey", "About PerKey"),
            action: #selector(aboutAction),
            keyEquivalent: ""
        )
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(
            title: L10n.t("Esci da PerKey", "Quit PerKey"),
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    private func keyboardsMenu() -> NSMenu {
        let submenu = NSMenu()
        let devices = Devices.connected()
        if devices.isEmpty {
            let empty = NSMenuItem(title: L10n.t("Nessuna tastiera", "No keyboards"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
            return submenu
        }
        for device in devices {
            let source: String
            switch store.config.resolve(device) {
            case .switchTo(let id): source = InputSources.name(of: id)
            case .ignore: source = L10n.t("ignorata", "ignored")
            case .unknown: source = L10n.t("non configurata", "not configured")
            }
            let item = NSMenuItem(
                title: "\(device.displayName) — \(source)",
                action: #selector(settingsAction),
                keyEquivalent: ""
            )
            item.target = self
            submenu.addItem(item)
        }
        return submenu
    }

    /// A compact volume slider drawn inside the menu.
    private func volumeMenuItem() -> NSMenuItem {
        let item = NSMenuItem()
        let width: CGFloat = 220
        let height: CGFloat = 28
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        let icon = NSImageView(frame: NSRect(x: 14, y: 7, width: 16, height: 16))
        icon.image = NSImage(
            systemSymbolName: "speaker.wave.2.fill",
            accessibilityDescription: L10n.t("Volume", "Volume")
        )
        icon.contentTintColor = .secondaryLabelColor
        container.addSubview(icon)

        let slider = NSSlider(
            value: store.config.volume,
            minValue: 0,
            maxValue: 1,
            target: self,
            action: #selector(volumeChanged(_:))
        )
        slider.frame = NSRect(x: 38, y: 3, width: width - 56, height: 22)
        slider.isContinuous = true
        slider.controlSize = .small
        slider.toolTip = L10n.t("Volume del suono", "Sound volume")
        slider.isEnabled = store.config.soundEnabled
        container.addSubview(slider)

        item.view = container
        item.isEnabled = store.config.soundEnabled
        return item
    }

    // MARK: Unknown keyboards

    private func handleUnknown(_ device: DeviceInfo) {
        guard !dismissedUnknown.contains(device.stableID) else { return }
        if !pendingUnknown.contains(where: { $0.stableID == device.stableID }) {
            pendingUnknown.append(device)
        }
        refreshStatusIcon()
        notifyUnknown(device)
    }

    private func notifyUnknown(_ device: DeviceInfo) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = L10n.t("Nuova tastiera rilevata", "New keyboard detected")
            content.body = L10n.t(
                "\(device.displayName): scegli il suo layout.",
                "\(device.displayName): choose its layout."
            )
            content.userInfo = ["deviceID": device.stableID]
            let request = UNNotificationRequest(
                identifier: "unknown-\(device.stableID)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
        Log.write("notified unknown keyboard \(device.displayName)")
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.content.userInfo["deviceID"] as? String
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let device = self.pendingUnknown.first(where: {
                      id == nil || $0.stableID == id
                  }) else { return }
            self.openSetup(startingWith: device, externalOnly: true)
        }
        completionHandler()
    }

    // MARK: Windows

    func openSetup(startingWith device: DeviceInfo?, externalOnly: Bool) {
        if let setupWindow {
            setupWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let model = SetupModel(app: self)
        model.externalOnly = externalOnly
        if let device { model.presetExternal(device) }
        setupModel = model

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 900, height: 700)
        let width = min(700, visible.width - 24)
        let height = min(620, visible.height - 24)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "PerKey"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: SetupView(model: model))
        window.center()
        keepWindowOnScreen(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        setupWindow = window
        model.begin()
    }

    /// Keeps a window inside the visible area, even on small screens.
    private func keepWindowOnScreen(_ window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        var frame = window.frame
        let margin: CGFloat = 8
        frame.origin.x = min(max(frame.origin.x, visible.minX + margin),
                             visible.maxX - frame.width - margin)
        frame.origin.y = min(max(frame.origin.y, visible.minY + margin),
                             visible.maxY - frame.height - margin)
        window.setFrame(frame, display: false)
    }

    func closeSetup() {
        setupWindow?.close()
        setupWindow = nil
        setupModel = nil
        setupKeyHandler = nil
    }

    func openSettings() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let model = SettingsModel(app: self)
        settingsModel = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 540),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "PerKey"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === setupWindow {
            alertWatchTimer?.invalidate()
            alertWatchTimer = nil
            stateBeforeClosingSetup()
            setupWindow = nil
            setupModel = nil
            setupKeyHandler = nil
        } else if window === settingsWindow {
            settingsModel?.stop()
            settingsModel = nil
            settingsWindow = nil
        }
    }

    private func stateBeforeClosingSetup() {
        setupModel?.stopTimers()
        if let model = setupModel, model.externalOnly,
           model.step == .externalKeyboard, let device = model.pressedDevice {
            dismissUnknown(device)
        }
    }

    // MARK: Setup support

    var internalKeyboard: DeviceInfo? {
        Devices.internalKeyboard()
    }

    var currentLayoutID: String {
        InputSources.currentID()
    }

    var availableSources: [InputSourceInfo] {
        InputSources.all()
    }

    var permissionGranted: Bool {
        KeyboardMonitor.permission() == .granted
    }

    func setSetupKeyHandler(_ handler: ((DeviceInfo) -> Void)?) {
        setupKeyHandler = handler
    }

    func saveInternalRule(source: String) {
        let device = internalKeyboard ?? DeviceInfo(
            name: "Internal Keyboard",
            vendorID: 0,
            productID: 0,
            locationID: 0,
            builtIn: true
        )
        store.update { config in
            let existing = config.rule(for: device)
            let rule = DeviceRule(
                id: existing?.id,
                label: existing?.label ?? L10n.t("Tastiera del Mac", "Mac keyboard"),
                inputSource: source,
                ignore: false,
                match: DeviceMatch.forDevice(device)
            )
            config.setRule(rule, for: device)
        }
        engine.reloadConfig()
    }

    func saveExternalRule(device: DeviceInfo, source: String) {
        store.update { config in
            let existing = config.rule(for: device)
            let rule = DeviceRule(
                id: existing?.id,
                label: existing?.label ?? device.displayName,
                inputSource: source,
                ignore: false,
                match: DeviceMatch.forDevice(device)
            )
            config.setRule(rule, for: device)
        }
        pendingUnknown.removeAll { $0.stableID == device.stableID }
        engine.reloadConfig()
    }

    func completeOnboarding() {
        store.update { $0.onboardingCompleted = true }
        engine.reloadConfig()
    }

    func dismissUnknown(_ device: DeviceInfo) {
        dismissedUnknown.insert(device.stableID)
        pendingUnknown.removeAll { $0.stableID == device.stableID }
        engine.forgetUnknown(device.stableID)
        refreshStatusIcon()
    }

    // MARK: Settings support

    func setLayout(_ source: String, for device: DeviceInfo) {
        if source == AppController.ignoreToken {
            setIgnore(true, for: device)
            return
        }
        saveExternalRule(device: device, source: source)
        engine.writeStatus()
    }

    func setIgnore(_ ignore: Bool, for device: DeviceInfo) {
        store.update { config in
            let existing = config.rule(for: device)
            let rule = DeviceRule(
                id: existing?.id,
                label: existing?.label ?? device.displayName,
                inputSource: ignore ? "" : (existing?.inputSource ?? ""),
                ignore: ignore,
                match: DeviceMatch.forDevice(device)
            )
            config.setRule(rule, for: device)
        }
        engine.reloadConfig()
    }

    func updateRule(id: String, source: String) {
        store.update { config in
            guard let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].inputSource = source
            config.devices[index].ignore = false
        }
        engine.reloadConfig()
    }

    func ignoreRule(id: String) {
        store.update { config in
            guard let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].ignore = true
            config.devices[index].inputSource = ""
        }
        engine.reloadConfig()
    }

    func removeRule(id: String) {
        store.update { $0.removeRule(id: id) }
        engine.reloadConfig()
    }

    func renameRule(id: String, label: String) {
        store.update { config in
            guard let index = config.devices.firstIndex(where: { $0.id == id }) else { return }
            config.devices[index].label = label.isEmpty ? nil : label
        }
        engine.reloadConfig()
    }

    func setSound(_ name: String) {
        store.update { config in
            if name == "none" {
                config.soundEnabled = false
            } else {
                config.sound = name
                config.soundEnabled = true
            }
        }
        engine.reloadConfig()
    }

    func setVolume(_ value: Double) {
        engine.setVolume(value)
    }

    func setSoundEnabled(_ enabled: Bool) {
        engine.setSoundEnabled(enabled)
    }

    func testSound() {
        SoundPlayer(
            spec: store.config.sound,
            volume: store.config.volume,
            muted: !store.config.soundEnabled
        ).play(force: true)
    }

    func setPaused(_ paused: Bool) {
        engine.setPaused(paused)
        refreshStatusIcon()
    }

    var launchAtLogin: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        guard #available(macOS 13.0, *) else {
            return L10n.t("Richiede macOS 13", "Requires macOS 13")
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func revealConfig() {
        NSWorkspace.shared.activateFileViewerSelecting([Paths.config])
    }

    func openLog() {
        if FileManager.default.fileExists(atPath: Paths.log.path) {
            NSWorkspace.shared.open(Paths.log)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([Paths.supportDirectory])
        }
    }

    func exportConfig() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "perkey-config.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? encoder.encode(store.config) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = FileManager.default.contents(atPath: url.path),
              (try? JSONDecoder().decode(Config.self, from: data)) != nil else {
            NSSound.beep()
            return
        }
        try? data.write(to: Paths.config, options: .atomic)
        engine.reloadConfig()
    }

    func resetConfiguration() {
        let alert = NSAlert()
        alert.messageText = L10n.t("Ripristinare la configurazione?", "Reset the configuration?")
        alert.informativeText = L10n.t(
            "Le tastiere configurate e le preferenze verranno rimosse. Il permesso di sistema resta.",
            "Configured keyboards and preferences will be removed. The system permission is kept."
        )
        alert.addButton(withTitle: L10n.t("Ripristina", "Reset"))
        alert.addButton(withTitle: L10n.t("Annulla", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.update { $0 = Config() }
        engine.reloadConfig()
        openSetup(startingWith: nil, externalOnly: false)
    }

    // MARK: Actions

    @objc private func openPrivacySettingsAction() { openPrivacySettings() }

    @objc private func setupAction() { openSetup(startingWith: nil, externalOnly: false) }

    @objc private func settingsAction() { openSettings() }

    @objc private func togglePauseAction() {
        engine.setPaused(!engine.paused)
        refreshStatusIcon()
    }

    @objc private func testSoundAction() { testSound() }

    @objc private func toggleSoundAction() {
        let enabled = !store.config.soundEnabled
        engine.setSoundEnabled(enabled)
        if enabled { testSound() }
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        engine.setVolume(sender.doubleValue)
    }

    @objc private func hideIconAction() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("Nascondere l’icona?", "Hide the icon?")
        alert.informativeText = L10n.t(
            "PerKey continua a funzionare. Per riavere l’icona, apri PerKey da Applicazioni.",
            "PerKey keeps working. To bring the icon back, open PerKey from Applications."
        )
        alert.addButton(withTitle: L10n.t("Nascondi", "Hide"))
        alert.addButton(withTitle: L10n.t("Annulla", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        hideStatusItem()
    }

    /// Opening the app from Applications while it is already running brings the
    /// menu-bar icon back and shows the settings.
    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        restoreStatusItem()
        NSApp.activate(ignoringOtherApps: true)
        if store.config.onboardingCompleted {
            openSettings()
        } else {
            openSetup(startingWith: nil, externalOnly: false)
        }
        return true
    }

    @objc private func supportAction() { openSupportPage() }

    /// Opens the optional support page in the default browser. The app itself
    /// never connects to the network.
    func openSupportPage() {
        if let url = URL(string: "https://buymeacoffee.com/shardana23") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func aboutAction() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "PerKey",
            .applicationVersion: PerKeyVersion.short,
            .version: PerKeyVersion.build,
            .credits: NSAttributedString(
                string: L10n.t(
                    "Un layout di tastiera per ogni tastiera fisica.\nNessun tasto viene registrato o inviato altrove.",
                    "One keyboard layout per physical keyboard.\nNo keystrokes are stored or sent anywhere."
                )
            ),
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitAction() { NSApp.terminate(nil) }

    @objc private func configurePendingAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let device = pendingUnknown.first(where: { $0.stableID == id }) else { return }
        openSetup(startingWith: device, externalOnly: true)
    }
}
