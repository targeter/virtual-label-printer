import AppKit
import ServiceManagement
import SwiftUI
import Sparkle

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    let updater: SPUUpdater?

    private enum Pane: CaseIterable, Hashable {
        case general
        case printers
        case connection

        var title: String {
            switch self {
            case .general: return "General"
            case .printers: return "Printers"
            case .connection: return "Connection"
            }
        }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .printers: return "printer"
            case .connection: return "network"
            }
        }
    }

    @State private var history: [Pane] = [.printers]
    @State private var historyIndex = 0

    private var currentPane: Pane { history[historyIndex] }

    private var selection: Binding<Pane?> {
        Binding {
            currentPane
        } set: { pane in
            guard let pane, pane != currentPane else { return }
            if pane != .printers { appState.printSettingsPrinter = nil }
            history = Array(history.prefix(historyIndex + 1)) + [pane]
            historyIndex = history.count - 1
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(Pane.allCases, id: \.self, selection: selection) { pane in
                Label(pane.title, systemImage: pane.icon)
                    .tag(pane)
            }
            .listStyle(.sidebar)
            .softSettingsScrollEdges()
            .hideSettingsSidebarToggle()
            .navigationTitle("Settings")
            .navigationSplitViewColumnWidth(min: 155, ideal: 175, max: 200)
        } detail: {
            Group {
                switch currentPane {
                case .general:
                    GeneralSettingsPane(updater: updater)
                case .printers:
                    if let id = appState.printSettingsPrinter,
                       let printer = appState.printers.first(where: { $0.id == id }) {
                        PrinterPrintSettingsPane(printer: printer).id(id)
                    } else {
                        PrinterSettingsPane()
                    }
                case .connection:
                    ConnectionSettingsPane()
                }
            }
            .navigationTitle(currentPane.title)
        }
        .onChange(of: appState.printSettingsPrinter) { id in
            if id != nil { selection.wrappedValue = .printers }
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    historyIndex -= 1
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .disabled(historyIndex == 0)

                Button {
                    historyIndex += 1
                } label: {
                    Label("Forward", systemImage: "chevron.right")
                }
                .disabled(historyIndex == history.count - 1)
            }
        }
    }
}

private struct GeneralSettingsPane: View {
    let updater: SPUUpdater?
    @AppStorage(LaunchSplash.preferenceKey) private var showsSplash = LaunchSplash.defaultEnabled

    var body: some View {
        Form {
            Section("Startup") {
                LaunchAtLoginControl()
                Toggle(isOn: $showsSplash) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show splash screen on manual launch")
                        Text("Automatic launches at login always skip the splash screen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            Section("Software Updates") {
                if let updater {
                    SoftwareUpdateControls(updater: updater)
                } else {
                    Text("Software updates are unavailable in this build.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .settingsFormStyle()
    }
}

struct LaunchAtLoginControl: View {
    private let service = SMAppService.mainApp
    @State private var status = SMAppService.Status.notRegistered
    @State private var errorMessage: String?

    private var isRegistered: Bool {
        status == .enabled || status == .requiresApproval
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Launch at login", isOn: Binding(get: { isRegistered }, set: setRegistered))
                .toggleStyle(.switch)

            if status == .requiresApproval {
                Text("Allow Virtual Label Printer in System Settings to finish enabling launch at login.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Login Items", action: SMAppService.openSystemSettingsLoginItems)
                    .controlSize(.small)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { status = service.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = service.status
        }
    }

    private func setRegistered(_ registered: Bool) {
        status = service.status
        errorMessage = nil
        guard registered != isRegistered else { return }

        do {
            if registered {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = "Could not change launch at login: \(error.localizedDescription)"
        }
        status = service.status
    }
}

private struct SoftwareUpdateControls: View {
    let updater: SPUUpdater
    @State private var automaticallyChecks: Bool
    @State private var canCheck: Bool

    init(updater: SPUUpdater) {
        self.updater = updater
        _automaticallyChecks = State(initialValue: updater.automaticallyChecksForUpdates)
        _canCheck = State(initialValue: updater.canCheckForUpdates)
    }

    var body: some View {
        Group {
            Toggle("Automatically check for updates", isOn: Binding(
                get: { automaticallyChecks },
                set: { enabled in
                    automaticallyChecks = enabled
                    updater.automaticallyChecksForUpdates = enabled
                }
            ))
            .toggleStyle(.checkbox)

            Button("Check Now", action: updater.checkForUpdates)
                .disabled(!canCheck)
        }
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { automaticallyChecks = $0 }
        .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
    }
}

private struct PrinterSettingsPane: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section {
                ForEach(appState.printers) { printer in
                    PrinterSettingsFields(printer: printer)
                }
            } header: {
                Text("Printers")
            } footer: {
                Button("Add Printer", action: appState.addPrinter)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 8)
            }
        }
        .settingsFormStyle()
    }
}

private struct PrinterSettingsFields: View {
    @EnvironmentObject private var appState: AppState
    let printer: AppState.PrinterConfig
    @State private var draftName: String

    init(printer: AppState.PrinterConfig) {
        self.printer = printer
        _draftName = State(initialValue: printer.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(printer.name, systemImage: "printer")
                .font(.headline)

            LabeledContent("Name") {
                TextField("Printer name", text: $draftName)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveName)

                Button("Save", action: saveName)
                    .disabled(draftName == printer.name)
            }

            Picker("Paper size", selection: Binding(
                get: { printer.labelSizeKey },
                set: { appState.updatePrinterLabelSize(id: printer.id, key: $0) }
            )) {
                ForEach(appState.labelSizeKeys, id: \.self) { key in
                    Text(appState.labelSizeTitle(for: key)).tag(key)
                }
            }
            .pickerStyle(.menu)

            HStack {
                Button("Print Settings…") { appState.printSettingsPrinter = printer.id }
                let printSettings = appState.printSettings(for: printer.id)
                let current = PrintSetting.allCases.filter { printSettings.current($0).source != nil }.count
                let saved = printSettings.stored.saved.count
                if current > 0 || saved > 0 {
                    Text("\(current) current overrides · \(saved) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button("Remove Printer", role: .destructive) {
                appState.removePrinter(id: printer.id)
            }
            .disabled(appState.printers.count == 1)
        }
        .padding(.vertical, 4)
    }

    private func saveName() {
        guard draftName != printer.name else { return }
        appState.updatePrinterName(id: printer.id, name: draftName)
        if let saved = appState.printers.first(where: { $0.id == printer.id }) {
            draftName = saved.name
        }
    }
}

private struct PrinterPrintSettingsPane: View {
    @EnvironmentObject private var appState: AppState
    let printer: AppState.PrinterConfig
    @State private var confirmClear = false
    @State private var onlyDifferences = false

    var body: some View {
        let settings = appState.printSettings(for: printer.id)
        let rows = PrintSetting.allCases.filter { setting in
            // Decimal defaults can differ from parsed ZPL values by floating-point rounding alone.
            !onlyDifferences || abs(settings.current(setting).value - settings.defaultValue(setting)) > 1e-9
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    appState.printSettingsPrinter = nil
                } label: {
                    Label("All Printers", systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                Text(printer.name).font(.title2.weight(.semibold))
                Text("ZD420 · 203 dpi").foregroundStyle(.secondary)
                Toggle("Show only current values that differ from defaults", isOn: $onlyDifferences)

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text("Setting")
                        PrintSettingsColumnHeader(
                            title: "Default",
                            explanation: "The value you configure for this printer. A power cycle uses this value when there is no saved value."
                        )
                        PrintSettingsColumnHeader(
                            title: "Saved",
                            explanation: "The value the printer stored with a command such as ^JUS. It survives a power cycle. A dash means no value has been saved."
                        )
                        PrintSettingsColumnHeader(
                            title: "Current",
                            explanation: "The value the printer is using now. ZPL can change it. A power cycle restores the saved value, or the default if none was saved."
                        )
                    }
                    .font(.subheadline.weight(.semibold))

                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(rows) { setting in
                        GridRow(alignment: .top) {
                            Text(settingLabel(setting))
                            defaultEditor(setting)
                            settingValue(settings.stored.saved[setting], for: setting)
                            settingValue(settings.current(setting), for: setting)
                        }
                    }
                }
                if rows.isEmpty {
                    Text("All current values match their defaults.").foregroundStyle(.secondary)
                }

                Divider()
                HStack {
                    Button("Power Cycle") { appState.powerCyclePrinter(printer.id) }
                    Button("Clear Saved Settings…", role: .destructive) { confirmClear = true }
                        .disabled(settings.stored.saved.isEmpty)
                }
            }
            .padding(18)
        }
        .confirmationDialog("Clear saved settings for \(printer.name)?", isPresented: $confirmClear) {
            Button("Clear Saved Settings", role: .destructive) {
                appState.powerCyclePrinter(printer.id, clearSaved: true)
            }
        } message: {
            Text("Current settings will return to the printer’s defaults.")
        }
    }

    @ViewBuilder
    private func defaultEditor(_ setting: PrintSetting) -> some View {
        let value = Binding(
            get: { appState.printSettings(for: printer.id).defaultValue(setting) },
            set: { appState.setPrintDefault($0, for: setting, printer: printer.id) }
        )
        if setting == .orientation {
            Picker(setting.title, selection: value) {
                Text("Normal").tag(0.0)
                Text("180°").tag(1.0)
            }
            .labelsHidden()
        } else {
            TextField(settingLabel(setting), value: value, format: .number.precision(.fractionLength(0...1)))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .monospacedDigit()
                .frame(minWidth: 50, idealWidth: 58, maxWidth: 72)
                .accessibilityLabel("Default \(settingLabel(setting))")
                .help("Allowed range: \(setting.display(setting.range.lowerBound)) to \(setting.display(setting.range.upperBound))")
        }
    }

    @ViewBuilder
    private func settingValue(_ value: PrintSettingValue?, for setting: PrintSetting) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.map { setting.display($0.value, includingUnit: false) } ?? "—")
                .monospacedDigit()
            if let source = value?.source {
                Text(source.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(source.date.formatted())
            }
        }
    }

    private func settingLabel(_ setting: PrintSetting) -> String {
        guard let unit = setting.unit else { return setting.title }
        return "\(setting.title) (\(unit))"
    }
}

private struct PrintSettingsColumnHeader: View {
    let title: String
    let explanation: String
    @State private var showsHelp = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Button {
                showsHelp.toggle()
            } label: {
                Image(systemName: "questionmark.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("About \(title)")
            .help("About \(title)")
            .popover(isPresented: $showsHelp, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(explanation).font(.body)
                }
                .frame(width: 230, alignment: .leading)
                .padding(12)
            }
        }
    }
}

private struct ConnectionSettingsPane: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section("Listeners") {
                TextField("HTTP port", text: $appState.httpPortInput)
                TextField("HTTPS port", text: $appState.httpsPortInput)
                Button("Apply Ports", action: appState.applyPortChanges)

                if let message = appState.portMessage {
                    Text(message)
                        .foregroundStyle(.secondary)
                }
            }

            Section("HTTPS Certificate") {
                Button("Trust HTTPS Certificate") {
                    appState.trustHTTPSCertificate()
                }

                if let message = appState.certificateTrustMessage {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Section("Last Request") {
                Text(appState.lastRequestSummary ?? "No requests yet")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .settingsFormStyle()
    }
}

private extension View {
    @ViewBuilder
    func hideSettingsSidebarToggle() -> some View {
        if #available(macOS 14.0, *) {
            toolbar(removing: .sidebarToggle)
        } else {
            self
        }
    }

    @ViewBuilder
    func settingsFormStyle() -> some View {
        let form = self.formStyle(.grouped).scrollContentBackground(.hidden)
        if #available(macOS 14.0, *) {
            form.contentMargins(.top, 8, for: .scrollContent)
        } else {
            form
        }
    }

    @ViewBuilder
    func softSettingsScrollEdges() -> some View {
        if #available(macOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
    }
}
