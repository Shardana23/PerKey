import AppKit
import SwiftUI
import PerKeyCore

final class SettingsModel: ObservableObject {
    weak var app: AppController?

    @Published var devices: [DeviceInfo] = []
    @Published var sources: [InputSourceInfo] = []
    @Published var rules: [DeviceRule] = []
    @Published var sound = "Pop"
    @Published var volume = 0.8
    @Published var paused = false
    @Published var launchAtLogin = false
    @Published var permissionGranted = false
    @Published var listening = false
    @Published var statusText = ""
    @Published var lastSwitchText = ""
    @Published var errorText: String?
    @Published var configPath = Paths.config.path

    private var timer: Timer?

    init(app: AppController) {
        self.app = app
        refresh()
    }

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        guard let app else { return }
        devices = Devices.connected()
        sources = app.availableSources
        rules = app.store.config.devices
        sound = app.store.config.soundEnabled ? app.store.config.sound : "none"
        volume = app.store.config.volume
        paused = app.engine.paused
        permissionGranted = app.permissionGranted
        listening = app.engine.monitor.isListening
        launchAtLogin = app.launchAtLogin
        configPath = Paths.config.path

        if !permissionGranted {
            statusText = L10n.t("Permesso mancante", "Permission missing")
        } else if paused {
            statusText = L10n.t("In pausa", "Paused")
        } else if listening {
            statusText = "\(L10n.t("Attivo", "Active")) — \(InputSources.name(of: InputSources.currentID()))"
        } else {
            statusText = L10n.t("Non in ascolto", "Not listening")
        }

        let snapshot = app.engine.snapshot
        if let device = snapshot.lastDevice, let source = snapshot.lastSource {
            lastSwitchText = "\(device) → \(InputSources.name(of: source))"
        } else {
            lastSwitchText = L10n.t("Nessun cambio recente", "No recent switch")
        }
    }

    var savedRules: [DeviceRule] {
        rules.filter { rule in !devices.contains { rule.matches($0) } }
    }

    var soundChoices: [String] {
        SoundPlayer.systemSounds + ["none"]
    }

    func source(for device: DeviceInfo) -> String {
        guard let app, let rule = app.store.config.rule(for: device) else { return "" }
        return rule.isIgnored ? AppController.ignoreToken : rule.inputSource
    }

    func rule(for device: DeviceInfo) -> DeviceRule? {
        app?.store.config.rule(for: device)
    }

    func setSource(_ value: String, device: DeviceInfo) {
        guard let app, !value.isEmpty else { return }
        if value == AppController.ignoreToken {
            app.setIgnore(true, for: device)
        } else {
            app.setLayout(value, for: device)
        }
        refresh()
    }

    func ruleSource(_ rule: DeviceRule) -> String {
        rule.isIgnored ? AppController.ignoreToken : rule.inputSource
    }

    func setRuleSource(_ rule: DeviceRule, value: String) {
        guard let app, !value.isEmpty else { return }
        if value == AppController.ignoreToken {
            app.ignoreRule(id: rule.id)
        } else {
            app.updateRule(id: rule.id, source: value)
        }
        refresh()
    }

    func remove(_ rule: DeviceRule) {
        app?.removeRule(id: rule.id)
        refresh()
    }

    func rename(_ rule: DeviceRule) {
        let alert = NSAlert()
        alert.messageText = L10n.t("Rinomina tastiera", "Rename keyboard")
        alert.informativeText = L10n.t(
            "Il nome serve solo a riconoscerla in questo elenco.",
            "The name is only used to recognise it in this list."
        )
        alert.addButton(withTitle: L10n.t("Salva", "Save"))
        alert.addButton(withTitle: L10n.t("Annulla", "Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = rule.label ?? ""
        field.placeholderString = rule.match.suggestedID
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        app?.renameRule(id: rule.id, label: field.stringValue)
        refresh()
    }

    func setSound(_ value: String) {
        app?.setSound(value)
        refresh()
    }

    func setVolume(_ value: Double) {
        volume = value
        app?.setVolume(value)
    }

    func testSound() {
        app?.testSound()
    }

    func setPaused(_ value: Bool) {
        app?.setPaused(value)
        refresh()
    }

    func setLaunchAtLogin(_ value: Bool) {
        if let error = app?.setLaunchAtLogin(value) {
            errorText = error
        } else {
            errorText = nil
        }
        refresh()
    }

    func openSetup() {
        app?.openSetup(startingWith: nil, externalOnly: false)
    }

    func openSupport() {
        app?.openSupportPage()
    }

    func openPrivacy() {
        app?.openPrivacySettings()
    }

    func revealConfig() { app?.revealConfig() }
    func openLog() { app?.openLog() }
    func exportConfig() { app?.exportConfig() }
    func importConfig() {
        app?.importConfig()
        refresh()
    }
    func reset() {
        app?.resetConfiguration()
        refresh()
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView {
            general.tabItem { Label(L10n.t("Generali", "General"), systemImage: "gearshape") }
            keyboards.tabItem { Label(L10n.t("Tastiere", "Keyboards"), systemImage: "keyboard") }
            advanced.tabItem { Label(L10n.t("Avanzate", "Advanced"), systemImage: "wrench.and.screwdriver") }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 540)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private var general: some View {
        Form {
            Section {
                HStack {
                    Circle()
                        .fill(model.permissionGranted && model.listening && !model.paused ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(model.statusText)
                    Spacer()
                    if !model.permissionGranted {
                        Button(L10n.t("Concedi…", "Grant…")) { model.openPrivacy() }
                    }
                }
                HStack {
                    Text(L10n.t("Ultimo cambio", "Last switch"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.lastSwitchText)
                        .foregroundStyle(.secondary)
                }
                Toggle(L10n.t("Pausa", "Pause"), isOn: Binding(
                    get: { model.paused },
                    set: { model.setPaused($0) }
                ))
            }

            Section(L10n.t("Avvio", "Startup")) {
                Toggle(L10n.t("Avvia PerKey al login", "Launch PerKey at login"), isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                if let error = model.errorText {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                Button(L10n.t("Configura una nuova tastiera…", "Set up a new keyboard…")) {
                    model.openSetup()
                }
            }

            Section(L10n.t("Suono", "Sound")) {
                Picker(L10n.t("Suono al cambio", "Sound on switch"), selection: Binding(
                    get: { model.sound },
                    set: { model.setSound($0) }
                )) {
                    ForEach(model.soundChoices, id: \.self) { name in
                        Text(name == "none" ? L10n.t("Nessuno", "None") : name).tag(name)
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: model.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { model.volume },
                        set: { model.setVolume($0) }
                    ), in: 0...1)
                    Text("\(Int(model.volume * 100))%")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
                .disabled(model.sound == "none")

                Button(L10n.t("Prova", "Test")) { model.testSound() }
                    .disabled(model.sound == "none")
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("PerKey è gratis e open source", "PerKey is free and open source"))
                            .font(.system(size: 13, weight: .semibold))
                        Text(L10n.t(
                            "Se ti è utile, puoi offrirmi un caffè.",
                            "If it helps you, you can buy me a coffee."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.t("Offrimi un caffè", "Buy me a coffee")) {
                        model.openSupport()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var keyboards: some View {
        Form {
            Section(L10n.t("Collegate ora", "Connected now")) {
                if model.devices.isEmpty {
                    Text(L10n.t("Nessuna tastiera rilevata.", "No keyboard detected."))
                        .foregroundStyle(.secondary)
                }
                ForEach(model.devices) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.rule(for: device)?.label ?? device.displayName)
                            Text(device.builtIn
                                 ? L10n.t("Tastiera del Mac", "Mac keyboard")
                                 : device.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let rule = model.rule(for: device) {
                            Button {
                                model.rename(rule)
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                            .help(L10n.t("Rinomina", "Rename"))
                        }
                        Picker("", selection: Binding(
                            get: { model.source(for: device) },
                            set: { model.setSource($0, device: device) }
                        )) {
                            Text(L10n.t("Scegli…", "Choose…")).tag("")
                            Text(L10n.t("Ignora", "Ignore")).tag(AppController.ignoreToken)
                            ForEach(model.sources) { source in
                                Text(source.name).tag(source.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                    }
                }
            }

            Section(L10n.t("Salvate", "Saved")) {
                if model.savedRules.isEmpty {
                    Text(L10n.t("Nessuna tastiera salvata oltre a quelle collegate.", "No saved keyboards besides the connected ones."))
                        .foregroundStyle(.secondary)
                }
                ForEach(model.savedRules) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.label ?? rule.match.suggestedID)
                            Text(rule.match.suggestedID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { model.ruleSource(rule) },
                            set: { model.setRuleSource(rule, value: $0) }
                        )) {
                            Text(L10n.t("Ignora", "Ignore")).tag(AppController.ignoreToken)
                            ForEach(model.sources) { source in
                                Text(source.name).tag(source.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                        Button {
                            model.rename(rule)
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.t("Rinomina", "Rename"))
                        Button {
                            model.remove(rule)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help(L10n.t("Rimuovi", "Remove"))
                    }
                }
            }

            Section {
                Text(L10n.t(
                    "Le tastiere vengono riconosciute dal nome e dal numero di serie: ricollegandole, PerKey ricorda il loro layout senza chiedere nulla.",
                    "Keyboards are recognised by name and serial number: when plugged back in, PerKey remembers their layout without asking."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var advanced: some View {
        Form {
            Section(L10n.t("Configurazione", "Configuration")) {
                HStack {
                    Text(model.configPath)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Spacer()
                    Button(L10n.t("Mostra", "Reveal")) { model.revealConfig() }
                }
                HStack {
                    Button(L10n.t("Esporta…", "Export…")) { model.exportConfig() }
                    Button(L10n.t("Importa…", "Import…")) { model.importConfig() }
                    Button(L10n.t("Apri log", "Open log")) { model.openLog() }
                }
            }

            Section(L10n.t("Diagnostica", "Diagnostics")) {
                LabeledContent(L10n.t("Demone", "Daemon"), value: model.statusText)
                LabeledContent(L10n.t("Permesso", "Permission"),
                               value: model.permissionGranted ? L10n.t("concesso", "granted") : L10n.t("mancante", "missing"))
                LabeledContent(L10n.t("In ascolto", "Listening"),
                               value: model.listening ? L10n.t("sì", "yes") : L10n.t("no", "no"))
                LabeledContent(L10n.t("Ultimo cambio", "Last switch"), value: model.lastSwitchText)
                if !model.permissionGranted {
                    Button(L10n.t("Apri Monitoraggio input…", "Open Input Monitoring…")) { model.openPrivacy() }
                }
            }

            Section {
                Button(role: .destructive) {
                    model.reset()
                } label: {
                    Text(L10n.t("Ripristina configurazione…", "Reset configuration…"))
                }
            }

            Section {
                Text(L10n.t(
                    "PerKey non usa la rete e non registra i tasti premuti. L’elenco dei dispositivi resta su questo Mac.",
                    "PerKey does not use the network and does not record keystrokes. The device list stays on this Mac."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
