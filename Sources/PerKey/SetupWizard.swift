import AppKit
import SwiftUI
import PerKeyCore

enum SetupStep {
    case permission
    case internalKeyboard
    case externalKeyboard
    case test
}

final class SetupModel: ObservableObject {
    weak var app: AppController?

    @Published var step: SetupStep = .permission
    @Published var permissionGranted = false
    @Published var sources: [InputSourceInfo] = []
    @Published var internalDevice: DeviceInfo?
    @Published var internalLayout = ""
    @Published var externalDevice: DeviceInfo?
    @Published var externalLayout = ""
    @Published var pressedDevice: DeviceInfo?
    @Published var note: String?
    @Published var errorText: String?
    @Published var lastSwitchText = ""
    @Published var externalOnly = false
    @Published var listeningForKeyboard = false
    @Published var launchAtLogin = false
    @Published var probeNote: String?
    @Published var probing = false

    private var pollTimer: Timer?
    private var listeningFallbackTimer: Timer?
    private var keyMonitor: Any?
    private var probeKeyCode: UInt16?
    private var probeCandidates: [String] = []
    private var probeStage = 0

    init(app: AppController) {
        self.app = app
        refresh()
    }

    deinit {
        pollTimer?.invalidate()
        listeningFallbackTimer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    func refresh() {
        guard let app else { return }
        sources = app.availableSources
        permissionGranted = app.permissionGranted
        internalDevice = app.internalKeyboard
        if internalLayout.isEmpty, let device = internalDevice {
            internalLayout = savedLayout(for: device)
                ?? LayoutDetect.guess(
                    for: device,
                    available: sources,
                    current: app.currentLayoutID,
                    language: L10n.systemLanguage
                )
                ?? app.currentLayoutID
        }
        launchAtLogin = app.launchAtLogin || !app.store.config.onboardingCompleted
    }

    /// A layout already stored for this keyboard is a better proposal than the
    /// currently active input source, which may belong to another keyboard.
    private func savedLayout(for device: DeviceInfo) -> String? {
        guard let rule = app?.store.config.rule(for: device),
              !rule.isIgnored, !rule.inputSource.isEmpty else { return nil }
        return rule.inputSource
    }

    func begin() {
        refresh()
        if permissionGranted {
            startAfterPermission()
        } else {
            step = .permission
            startPolling()
        }
        if step == .externalKeyboard, externalDevice != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.startProbe()
            }
        }
    }

    func presetExternal(_ device: DeviceInfo) {
        externalDevice = device
        pressedDevice = device
        if externalLayout.isEmpty {
            externalLayout = savedLayout(for: device)
                ?? LayoutDetect.guess(
                    for: device,
                    available: sources,
                    current: app?.currentLayoutID
                )
                ?? ""
        }
        if let evidence = LayoutDetect.evidence(for: device) {
            note = L10n.t(
                "Rilevato da \(evidence). Controlla che sia giusto.",
                "Detected from \(evidence). Please check it is correct."
            )
        } else if !externalLayout.isEmpty {
            note = L10n.t(
                "Ho proposto il layout attivo. Controlla e conferma.",
                "I proposed the active layout. Check and confirm."
            )
        } else {
            note = nil
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self else { return }
            // macOS caches the Input Monitoring decision for the life of the
            // process, so this may only change after a restart. It is kept as
            // a lightweight state refresh; the permission step explains that
            // the app must be reopened.
            self.permissionGranted = self.app?.permissionGranted ?? false
        }
    }

    private func startAfterPermission() {
        guard let app else { return }
        app.startEngineIfNeeded()
        if externalOnly {
            step = .externalKeyboard
            if externalDevice == nil {
                beginListening()
            }
        } else {
            step = .internalKeyboard
        }
    }

    func requestPermission() {
        app?.openPrivacySettings()
    }

    func revealApp() {
        app?.revealAppInFinder()
    }

    func relaunch() {
        app?.relaunch()
    }

    func beginListening() {
        stopProbe()
        stopFallbackTimer()
        probeKeyCode = nil
        listeningForKeyboard = true
        note = nil
        errorText = nil
        // The app must be frontmost to also capture which key was pressed, so
        // one press can recognise both the device and the layout.
        app?.activateSetup()
        app?.setSetupKeyHandler { [weak self] device in
            self?.received(device)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleListeningKey(event)
        }
    }

    func stopListening() {
        stopFallbackTimer()
        probeKeyCode = nil
        listeningForKeyboard = false
        app?.setSetupKeyHandler(nil)
        stopProbe()
    }

    private func handleListeningKey(_ event: NSEvent) -> NSEvent? {
        guard listeningForKeyboard else { return event }
        if event.modifierFlags.contains(.command)
            || [36, 48, 53, 76].contains(Int(event.keyCode)) {
            return event
        }
        if isModifierKey(event.keyCode) {
            return event
        }
        probeKeyCode = event.keyCode
        if externalDevice != nil {
            finishListeningWithProbe()
        }
        return nil
    }

    private func received(_ device: DeviceInfo) {
        guard step == .externalKeyboard, listeningForKeyboard else { return }
        if device.builtIn, !externalOnly {
            // Discard a key pressed on the Mac keyboard: it must not be used
            // to recognise the external one.
            probeKeyCode = nil
            note = L10n.t(
                "Questa è la tastiera del Mac. Premi il tasto ? sulla tastiera esterna.",
                "This is the Mac keyboard. Press the ? key on the external keyboard."
            )
            return
        }
        guard externalDevice == nil else { return }

        externalDevice = device
        pressedDevice = device
        if externalLayout.isEmpty {
            externalLayout = savedLayout(for: device)
                ?? LayoutDetect.guess(
                    for: device,
                    available: sources,
                    current: app?.currentLayoutID
                )
                ?? ""
        }
        updateDetectionNote(for: device)

        if probeKeyCode != nil {
            finishListeningWithProbe()
        } else {
            scheduleFallbackProbe()
        }
    }

    private func updateDetectionNote(for device: DeviceInfo) {
        if let evidence = LayoutDetect.evidence(for: device) {
            note = L10n.t(
                "Rilevato da \(evidence). Controlla che sia giusto.",
                "Detected from \(evidence). Please check it is correct."
            )
        } else if !externalLayout.isEmpty {
            note = L10n.t(
                "La tastiera non dichiara la sua lingua: ho proposto il layout attivo. Controlla e conferma.",
                "The keyboard does not report its language: I proposed the active layout. Check and confirm."
            )
        } else {
            note = L10n.t(
                "La tastiera non dichiara la sua lingua: scegli il layout qui sotto.",
                "The keyboard does not report its language: choose the layout below."
            )
        }
    }

    private func scheduleFallbackProbe() {
        stopFallbackTimer()
        // If the app was not frontmost, the key code was not captured: ask for
        // the ? key once more, explicitly.
        listeningFallbackTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            guard let self, self.listeningForKeyboard else { return }
            self.stopListening()
            self.startProbe()
        }
    }

    private func stopFallbackTimer() {
        listeningFallbackTimer?.invalidate()
        listeningFallbackTimer = nil
    }

    private func finishListeningWithProbe() {
        guard let keyCode = probeKeyCode else { return }
        stopFallbackTimer()
        listeningForKeyboard = false
        app?.setSetupKeyHandler(nil)
        stopProbe()
        identify(with: keyCode)
    }

    /// One key is enough in the common case; if several enabled layouts share
    /// that position, prefer the active one and let the preview confirm it.
    private func identify(with keyCode: UInt16) {
        let enabled = Set(InputSources.enabled().map(\.id))
        let matches = LayoutProbe.layouts(
            for: keyCode,
            character: LayoutProbe.firstCharacter,
            among: enabled
        )
        if matches.count == 1 {
            applyProbeLayout(matches[0])
            return
        }
        if matches.count > 1,
           let preferred = matches.first(where: { $0 == app?.currentLayoutID })
                            ?? matches.first {
            applyProbeLayout(preferred, ambiguous: true)
            return
        }
        verifyProposal(with: keyCode)
    }

    // MARK: Layout probe

    /// Asks for one key (the one that types "?") and uses it to recognise the
    /// layout among the enabled input sources.
    func startProbe() {
        stopProbe()
        guard externalDevice != nil else { return }
        app?.activateSetup()
        probeCandidates = []
        probeStage = 0
        probing = true
        probeNote = L10n.t(
            "Premi il tasto che scrive ? su questa tastiera…",
            "Press the key that types ? on this keyboard…"
        )
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleProbe(event)
        }
    }

    func stopProbe() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        probing = false
    }

    private func handleProbe(_ event: NSEvent) -> NSEvent? {
        guard probing else { return event }
        // Leave normal app shortcuts and navigation keys alone.
        if event.modifierFlags.contains(.command)
            || [36, 48, 53, 76].contains(Int(event.keyCode)) {
            stopProbe()
            return event
        }
        if isModifierKey(event.keyCode) {
            return event
        }

        switch probeStage {
        case 0:
            let enabled = Set(InputSources.enabled().map(\.id))
            let matches = LayoutProbe.layouts(
                for: event.keyCode,
                character: LayoutProbe.firstCharacter,
                among: enabled
            )

            if matches.isEmpty {
                verifyProposal(with: event.keyCode)
                return nil
            }
            if matches.count == 1 {
                applyProbeLayout(matches[0])
                return nil
            }
            probeCandidates = matches
            probeStage = 1
            probeNote = L10n.t(
                "Ancora un tasto per distinguerle: premi quello che scrive @.",
                "One more key to tell them apart: press the one that types @."
            )
            return nil

        default:
            let matches = LayoutProbe.layouts(
                for: event.keyCode,
                character: LayoutProbe.secondCharacter,
                among: Set(probeCandidates)
            )
            if matches.count == 1 {
                applyProbeLayout(matches[0])
            } else if let preferred = matches.first(where: { $0 == app?.currentLayoutID })
                        ?? matches.first {
                applyProbeLayout(preferred)
            } else {
                probeNote = L10n.t(
                    "Tasti non conclusivi: scegli il layout qui sotto.",
                    "Not conclusive: choose the layout below."
                )
                stopProbe()
            }
            return nil
        }
    }

    private func verifyProposal(with keyCode: UInt16) {
        let all = LayoutProbe.layouts(
            for: keyCode,
            character: LayoutProbe.firstCharacter
        )
        if !externalLayout.isEmpty, all.contains(externalLayout) {
            probeNote = L10n.t(
                "Il tasto corrisponde al layout proposto.",
                "The key matches the proposed layout."
            )
        } else {
            probeNote = L10n.t(
                "Non sono riuscito a riconoscerla dal tasto ?. Scegli il layout qui sotto.",
                "Could not recognise it from the ? key. Choose the layout below."
            )
        }
        stopProbe()
    }

    private func applyProbeLayout(_ id: String, ambiguous: Bool = false) {
        externalLayout = id
        let name = InputSources.name(of: id)
        if ambiguous {
            probeNote = L10n.t(
                "Più layout corrispondono al tasto ?: ho scelto \(name). Controlla l’anteprima.",
                "Several layouts match the ? key: I chose \(name). Check the preview."
            )
        } else {
            probeNote = L10n.t(
                "Riconosciuta dal tasto: \(name). Controlla l’anteprima e conferma.",
                "Recognised from the key: \(name). Check the preview and confirm."
            )
        }
        stopProbe()
    }

    private func isModifierKey(_ code: UInt16) -> Bool {
        (54...58).contains(Int(code)) || (60...63).contains(Int(code))
    }

    func setExternalLayout(_ id: String) {
        stopProbe()
        externalLayout = id
        probeNote = nil
    }

    func confirmInternal() {
        guard !internalLayout.isEmpty else {
            errorText = L10n.t("Scegli un layout.", "Choose a layout.")
            return
        }
        app?.saveInternalRule(source: internalLayout)
        errorText = nil
        if externalOnly {
            step = .externalKeyboard
        } else {
            step = .externalKeyboard
            beginListening()
        }
    }

    func confirmExternal() {
        guard let device = externalDevice else {
            errorText = L10n.t("Prima premi un tasto sulla tastiera.", "First press a key on the keyboard.")
            return
        }
        guard !externalLayout.isEmpty else {
            errorText = L10n.t("Scegli un layout.", "Choose a layout.")
            return
        }
        app?.saveExternalRule(device: device, source: externalLayout)
        stopListening()
        errorText = nil
        lastSwitchText = ""
        step = .test
    }

    func back() {
        errorText = nil
        switch step {
        case .internalKeyboard:
            step = .permission
            startPolling()
        case .externalKeyboard:
            stopListening()
            step = .internalKeyboard
        case .test:
            step = .externalKeyboard
            beginListening()
        case .permission:
            break
        }
    }

    func configureAnother() {
        externalDevice = nil
        externalLayout = ""
        pressedDevice = nil
        lastSwitchText = ""
        errorText = nil
        step = .externalKeyboard
        beginListening()
    }

    func skipExternal() {
        stopListening()
        app?.completeOnboarding()
        app?.closeSetup()
    }

    func finish() {
        stopListening()
        if let app, launchAtLogin != app.launchAtLogin {
            _ = app.setLaunchAtLogin(launchAtLogin)
        }
        app?.completeOnboarding()
        app?.closeSetup()
    }

    func cancel() {
        stopListening()
        app?.closeSetup()
    }

    func dismiss() {
        stopListening()
        if let device = pressedDevice {
            app?.dismissUnknown(device)
        }
        app?.closeSetup()
    }

    func switchDetected(device: DeviceInfo, source: String) {
        guard step == .test else { return }
        lastSwitchText = "\(device.displayName) → \(InputSources.name(of: source))"
    }

    func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        stopFallbackTimer()
        stopListening()
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 30)
                .padding(.top, 28)
                .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
                .padding(.horizontal, 30)
                .padding(.top, 10)
                .padding(.bottom, 18)
        }
        .frame(minWidth: 620, minHeight: 480)
        .tint(.perkeyBlue)
        .background(WizardBackground())
        .onDisappear { model.stopTimers() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            IconTile()
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 23, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            StepIndicator(current: stepIndex, total: 4)
        }
    }

    private var stepIndex: Int {
        switch model.step {
        case .permission: return 0
        case .internalKeyboard: return 1
        case .externalKeyboard: return 2
        case .test: return 3
        }
    }

    private var title: String {
        switch model.step {
        case .permission:
            return L10n.t("Benvenuto in PerKey", "Welcome to PerKey")
        case .internalKeyboard:
            return L10n.t("La tastiera del Mac", "The Mac keyboard")
        case .externalKeyboard:
            return L10n.t("La tastiera esterna", "The external keyboard")
        case .test:
            return L10n.t("Prova", "Try it")
        }
    }

    private var subtitle: String {
        switch model.step {
        case .permission:
            return L10n.t(
                "Un layout per ogni tastiera fisica, automaticamente.",
                "One layout per physical keyboard, automatically."
            )
        case .internalKeyboard:
            return L10n.t("Passo 1 di 2", "Step 1 of 2")
        case .externalKeyboard:
            return L10n.t("Passo 2 di 2", "Step 2 of 2")
        case .test:
            return L10n.t("Scrivi su entrambe le tastiere", "Type on both keyboards")
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .permission:
            permissionContent
        case .internalKeyboard:
            internalContent
        case .externalKeyboard:
            externalContent
        case .test:
            testContent
        }
    }

    private var statusColor: Color {
        model.permissionGranted ? .green : .orange
    }

    private var permissionContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t(
                "PerKey ha bisogno del permesso “Monitoraggio input” per sapere quale tastiera hai premuto. Serve solo a questo: i tasti non vengono mai salvati né inviati altrove.",
                "PerKey needs the “Input Monitoring” permission to know which keyboard you pressed. That is all it is used for: keystrokes are never stored or sent anywhere."
            ))
            .font(.system(size: 14))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(statusColor.opacity(0.15))
                    Image(systemName: model.permissionGranted
                          ? "checkmark.shield.fill"
                          : "lock.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(statusColor)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.permissionGranted
                         ? L10n.t("Permesso concesso", "Permission granted")
                         : L10n.t("Permesso non ancora concesso", "Permission not granted yet"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(L10n.t("Monitoraggio input", "Input Monitoring"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if model.permissionGranted {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.green)
                } else {
                    Button(L10n.t("Riapri PerKey", "Reopen PerKey")) {
                        model.relaunch()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .perkeyCard()

            if model.permissionGranted {
                Label {
                    Text(L10n.t(
                        "Permesso attivo. Puoi continuare.",
                        "Permission active. You can continue."
                    ))
                    .font(.system(size: 13, weight: .medium))
                } icon: {
                    Image(systemName: "checkmark.seal.fill")
                }
                .foregroundStyle(.green)
            } else {
                Text(L10n.t(
                    "Attiva l’interruttore accanto a PerKey. macOS chiederà di chiudere e riaprire l’app: conferma «Esci e riapri». Se non si riapre, premi «Riapri PerKey».",
                    "Turn on the switch next to PerKey. macOS will ask to quit and reopen the app: confirm “Quit & Reopen”. If it does not reopen, press “Reopen PerKey”."
                ))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                Button(L10n.t("Apri Impostazioni di Sistema", "Open System Settings")) {
                    model.requestPermission()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }
        }
    }

    private var internalContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let device = model.internalDevice {
                deviceCard(name: device.displayName, detail: device.detail)
            } else {
                notice(
                    L10n.t(
                        "Nessuna tastiera interna rilevata. Puoi comunque configurare quella esterna.",
                        "No built-in keyboard detected. You can still configure the external one."
                    ),
                    symbol: "exclamationmark.triangle"
                )
            }

            layoutPicker(
                title: L10n.t("Che layout scrive questa tastiera?", "Which layout does this keyboard type?"),
                selection: $model.internalLayout,
                detail: L10n.t(
                    "Di solito è il layout che usi con questa tastiera: \(InputSources.name(of: model.internalLayout)).",
                    "It is usually the layout you use with this keyboard: \(InputSources.name(of: model.internalLayout))."
                )
            )
        }
    }

    private var externalContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let device = model.externalDevice {
                deviceCard(
                    name: device.displayName,
                    detail: device.detail,
                    actionTitle: L10n.t("Non è questa", "Not this one"),
                    action: {
                        model.externalDevice = nil
                        model.externalLayout = ""
                        model.pressedDevice = nil
                        model.beginListening()
                    }
                )
            } else if model.listeningForKeyboard {
                ProbeCard(
                    title: L10n.t("Premi il tasto ?", "Press the ? key"),
                    subtitle: L10n.t(
                        "sulla tastiera esterna che vuoi configurare",
                        "on the external keyboard you want to set up"
                    ),
                    listening: true
                )
            } else {
                Button(L10n.t("Rileva la tastiera", "Detect the keyboard")) {
                    model.beginListening()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            if model.externalDevice != nil {
                if model.probing {
                    ProbeCard(
                        title: L10n.t("Premi il tasto ?", "Press the ? key"),
                        subtitle: L10n.t(
                            "sulla tastiera «\(model.externalDevice?.displayName ?? "")»",
                            "on the “\(model.externalDevice?.displayName ?? "")” keyboard"
                        ),
                        listening: true
                    )
                } else if let note = model.probeNote {
                    Label {
                        Text(note)
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "checkmark.circle")
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
                }

                layoutPicker(
                    title: L10n.t("Che layout scrive questa tastiera?", "Which layout does this keyboard type?"),
                    selection: Binding(
                        get: { model.externalLayout },
                        set: { model.setExternalLayout($0) }
                    ),
                    detail: L10n.t(
                        "Puoi cambiarlo in qualsiasi momento dalle Impostazioni.",
                        "You can change it at any time from Settings."
                    )
                )
            }

            if let note = model.note {
                Label {
                    Text(note).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var testContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t(
                "Scrivi qualche lettera sulla tastiera del Mac, poi su quella esterna. Il layout deve cambiare da solo e sentirai un “Pop”.",
                "Type a few letters on the Mac keyboard, then on the external one. The layout should change by itself and you should hear a “Pop”."
            ))
            .font(.system(size: 14))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill((model.lastSwitchText.isEmpty ? Color.secondary : Color.green).opacity(0.15))
                    Image(systemName: model.lastSwitchText.isEmpty ? "waveform" : "checkmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(model.lastSwitchText.isEmpty ? Color.secondary : Color.green)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.lastSwitchText.isEmpty
                         ? L10n.t("In attesa del primo cambio…", "Waiting for the first switch…")
                         : model.lastSwitchText)
                        .font(.system(size: 14, weight: .semibold))
                    Text(L10n.t("Ultimo cambio rilevato", "Last switch detected"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .perkeyCard()

            Label {
                Text(L10n.t(
                    "Il primo carattere dopo il cambio può usare il layout precedente: premi Shift prima di scrivere.",
                    "The first character after a switch may use the previous layout: press Shift before typing."
                ))
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lightbulb")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .perkeyCard()

            Toggle(L10n.t("Avvia PerKey al login", "Launch PerKey at login"), isOn: $model.launchAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 13))

            Button(L10n.t("Configura un’altra tastiera", "Set up another keyboard")) {
                model.configureAnother()
            }
            .buttonStyle(.link)
            .font(.system(size: 12))
        }
    }

    // MARK: Components

    private func layoutPicker(
        title: String,
        selection: Binding<String>,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Picker("", selection: selection) {
                ForEach(model.sources) { source in
                    Text(source.name).tag(source.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 280, alignment: .leading)

            KeyboardSketch(
                layoutID: selection.wrappedValue,
                layoutName: layoutName(for: selection.wrappedValue)
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 4)

            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .perkeyCard()
    }

    private func layoutName(for id: String) -> String {
        model.sources.first { $0.id == id }?.name ?? ""
    }

    private func deviceCard(
        name: String,
        detail: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                Image(systemName: "keyboard")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
            }
        }
        .perkeyCard()
    }

    private func notice(_ text: String, symbol: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.orange)
        }
        .font(.system(size: 12))
        .perkeyCard()
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if model.step == .externalKeyboard, model.externalOnly {
                Button(L10n.t("Annulla", "Cancel")) { model.dismiss() }
                    .buttonStyle(.borderless)
            } else if model.step != .permission {
                Button {
                    model.back()
                } label: {
                    Label(L10n.t("Indietro", "Back"), systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
            }

            Spacer()

            switch model.step {
            case .permission:
                Button(L10n.t("Continua", "Continue")) { model.begin() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.permissionGranted)
            case .internalKeyboard:
                Button(L10n.t("Continua", "Continue")) { model.confirmInternal() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            case .externalKeyboard:
                if !model.externalOnly {
                    Button(L10n.t("Salta", "Skip")) { model.skipExternal() }
                        .buttonStyle(.borderless)
                }
                Button(L10n.t("Salva", "Save")) { model.confirmExternal() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.externalDevice == nil)
            case .test:
                Button(L10n.t("Fine", "Finish")) { model.finish() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: - Visual components

extension Color {
    static let perkeyBlue = Color(red: 0.16, green: 0.43, blue: 0.98)
    static let perkeyIndigo = Color(red: 0.38, green: 0.25, blue: 0.92)
}

private struct WizardBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            LinearGradient(
                colors: [
                    Color.perkeyBlue.opacity(0.22),
                    Color.clear,
                    Color.perkeyIndigo.opacity(0.12),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.perkeyBlue.opacity(0.22))
                .frame(width: 520, height: 520)
                .blur(radius: 150)
                .offset(x: -250, y: -300)

            Circle()
                .fill(Color.perkeyIndigo.opacity(0.16))
                .frame(width: 440, height: 440)
                .blur(radius: 140)
                .offset(x: 330, y: 340)
        }
        .ignoresSafeArea()
    }
}

private struct IconTile: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.perkeyBlue, .perkeyIndigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "keyboard")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 56, height: 56)
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: Color.perkeyBlue.opacity(0.45), radius: 12, x: 0, y: 6)
    }
}

private struct StepIndicator: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(index <= current
                          ? Color.perkeyBlue
                          : Color.primary.opacity(0.13))
                    .frame(width: index == current ? 20 : 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: current)
    }
}

private struct ProbeCard: View {
    let title: String
    let subtitle: String
    let listening: Bool

    var body: some View {
        HStack(spacing: 14) {
            ProbeKeycap()

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if listening {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.perkeyBlue.opacity(0.14),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.perkeyBlue.opacity(0.40), lineWidth: 1)
        )
    }
}

private struct ProbeKeycap: View {
    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let pulse = (sin(time * 2 * .pi / 1.6) + 1) / 2

            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.perkeyBlue, .perkeyIndigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    Text("?")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                )
                .frame(width: 42, height: 40)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                )
                .shadow(
                    color: Color.perkeyBlue.opacity(0.30 + 0.40 * pulse),
                    radius: 5 + 8 * pulse,
                    y: 2
                )
                .scaleEffect(1.0 + 0.04 * pulse)
        }
    }
}

private struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

private extension View {
    func perkeyCard() -> some View {
        modifier(CardStyle())
    }
}
