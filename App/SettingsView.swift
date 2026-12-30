import SwiftUI
import Sparkle

struct SettingsView: View {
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
                    PrinterSettingsPane()
                case .connection:
                    ConnectionSettingsPane()
                }
            }
            .navigationTitle(currentPane.title)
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

    var body: some View {
        Form {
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
