import AppKit
import SwiftUI

@MainActor
final class SetupGuideWindow: NSWindowController, NSWindowDelegate {
    private let onClose: () -> Void

    init(appState: AppState, step: SetupGuideView.Step, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let size = NSSize(width: 760, height: 475)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "Virtual Label Printer Setup"
        window.contentMinSize = NSSize(width: 700, height: 440)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingController(rootView: SetupGuideView(appState: appState, step: step) { [weak self] in
            self?.close()
        })
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(size)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SetupGuideWindow must be created programmatically")
    }

    override func showWindow(_ sender: Any?) {
        guard let window else { return }
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(sender)
        if !NSApp.isActive {
            window.orderFrontRegardless()
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

struct SetupGuideView: View {
    enum Step: CaseIterable {
        case welcome
        case printers
        case certificate
        case finished

        var navigationTitle: String {
            switch self {
            case .welcome: return "Overview"
            case .printers: return "Printers"
            case .certificate: return "Local HTTPS"
            case .finished: return "Finish"
            }
        }

        var title: String {
            switch self {
            case .welcome: return "Welcome to Virtual Label Printer"
            case .printers: return "Configure your printers"
            case .certificate: return "Set up local HTTPS"
            case .finished: return "You’re ready to print"
            }
        }

        var icon: String {
            switch self {
            case .welcome: return "menubar.rectangle"
            case .printers: return "printer"
            case .certificate: return "lock.shield"
            case .finished: return "checkmark.circle"
            }
        }
    }

    @ObservedObject var appState: AppState
    let close: () -> Void
    private let startsAtCertificate: Bool
    @State private var step: Step
    @State private var printers: [AppState.PrinterConfig]
    @State private var authorityTrusted: Bool?
    @State private var trustError: String?
    @State private var connection: ConnectionStatus = .unchecked
    @State private var checkAttempt = 0

    private enum ConnectionStatus {
        case unchecked
        case checking
        case verified
        case failed([String])
    }

    init(appState: AppState, step: Step, close: @escaping () -> Void) {
        self.appState = appState
        self.close = close
        startsAtCertificate = step == .certificate
        _step = State(initialValue: step)
        _printers = State(initialValue: appState.printers)
    }

    var body: some View {
        HStack(spacing: 0) {
            progressSidebar
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text(step.title)
                            .font(.largeTitle.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                            .fixedSize(horizontal: false, vertical: true)

                        switch step {
                        case .welcome: welcome
                        case .printers: printerEditor
                        case .certificate:
                            certificate
                                .task(id: checkAttempt) { await checkConnection() }
                        case .finished: finished
                        }
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(step)

                Divider()
                controls
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
            }
        }
    }

    private var progressSidebar: some View {
        let steps: [Step] = startsAtCertificate ? [.certificate, .finished] : Step.allCases
        let current = steps.firstIndex(of: step) ?? 0

        return VStack(alignment: .leading, spacing: 18) {
            Label("Setup guide", systemImage: "printer.fill")
                .font(.headline)
                .padding(.leading, 9)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(steps.enumerated()), id: \.element) { index, item in
                    let isCurrent = item == step
                    let isDone = index < current
                    HStack(spacing: 9) {
                        Image(systemName: isDone ? "checkmark" : item.icon)
                            .frame(width: 17)
                            .accessibilityHidden(true)
                        Text(item.navigationTitle)
                            .fontWeight(isCurrent ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .background {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.13))
                        }
                    }
                }
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 29)
        .frame(width: 167)
        .background(.regularMaterial)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Setup progress")
        .accessibilityValue("Step \(current + 1) of \(steps.count), \(step.navigationTitle)")
        .accessibilityAddTraits(.isStaticText)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 19) {
            Text("Print from apps that use Zebra Browser Print and see the resulting labels on your Mac.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GroupBox {
                VStack(alignment: .leading, spacing: 14) {
                    detailRow("Create virtual printers", detail: "Choose your label sizes and which printer apps use by default.", icon: "printer")
                    Divider()
                    detailRow("Connect your browser", detail: "Set up local HTTPS and optionally send a sample label from your browser.", icon: "lock.shield")
                    Divider()
                    LaunchAtLoginControl()
                }
                .padding(8)
            }

            Label("Label previews are rendered by Labelary using the ZPL from each print job.", systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var printerEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Give each printer a name and a label size. Apps that don’t choose a printer use the default.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GroupBox {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Text("Printer name")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Label size")
                            .frame(width: 108, alignment: .leading)
                        Text("Default printer")
                            .frame(width: 100, alignment: .leading)
                        Color.clear.frame(width: 26, height: 1)
                            .accessibilityHidden(true)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)

                    ForEach($printers) { $printer in
                        Divider()
                        HStack(spacing: 10) {
                            TextField("Printer Name", text: $printer.name)
                                .textFieldStyle(.roundedBorder)
                            Picker("Label size for \(printer.name)", selection: $printer.labelSizeKey) {
                                ForEach(appState.labelSizeKeys, id: \.self) { key in
                                    Text(appState.labelSizeTitle(for: key)).tag(key)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 108)

                            Group {
                                if printer.id == printers.first?.id {
                                    Label("Default", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    Button("Make Default") { makeDefault(printer.id) }
                                        .accessibilityLabel("Make \(printer.name) the default printer")
                                }
                            }
                            .frame(width: 100, alignment: .leading)

                            Button {
                                let id = printer.id
                                printers.removeAll { $0.id == id }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .frame(width: 26)
                            .help("Remove \(printer.name)")
                            .accessibilityLabel("Remove \(printer.name)")
                            .disabled(printers.count == 1)
                        }
                        .padding(.vertical, 9)
                    }
                }
                .padding(6)
            }

            Button {
                printers.append(appState.newPrinter(after: printers))
            } label: {
                Label("Add Printer", systemImage: "plus")
            }
        }
    }

    private var certificate: some View {
        VStack(alignment: .leading, spacing: 16) {
            if authorityTrusted != true {
                Text("To connect securely, your browser needs to trust this installation’s local certificate authority (CA). macOS may ask you to approve adding it to your user Keychain.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    detailRow(
                        "Certificate trust",
                        detail: certificateStatus,
                        icon: authorityTrusted == true ? "checkmark.circle.fill" : "lock.shield",
                        tint: authorityTrusted == true ? .green : .secondary
                    )
                    if let trustError {
                        detailRow("Certificate needs attention", detail: trustError, icon: "exclamationmark.triangle", tint: .orange)
                    }
                    Divider()
                    connectionDetails
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            if appState.serverStatus == "Failed", let portMessage = appState.portMessage {
                detailRow("Listener could not start", detail: "\(portMessage) Open Settings → Connection to change ports after closing this guide.", icon: "exclamationmark.triangle", tint: .orange)
            }

            browserTest
        }
    }

    private var certificateStatus: String {
        switch authorityTrusted {
        case true?: return "The local CA is trusted in your user Keychain."
        case false?:
            return appState.hasLegacyHTTPSIdentity
                ? "Trust the new local CA once, even if you approved a certificate in an earlier version."
                : "Choose Trust HTTPS Certificate to approve this installation’s CA."
        case nil: return trustError == nil ? "Checking your user Keychain…" : "The guide could not confirm Keychain trust."
        }
    }

    @ViewBuilder
    private var connectionDetails: some View {
        switch connection {
        case .unchecked:
            detailRow("Local connection", detail: "Verification runs after the certificate is trusted.", icon: "network")
        case .checking:
            ProgressView("Checking the local connection…")
                .controlSize(.small)
        case .verified:
            detailRow("HTTPS verified", detail: "The configured printers responded on localhost and 127.0.0.1, port \(appState.httpsPort).", icon: "checkmark.circle.fill", tint: .green)
        case .failed(let issues):
            detailRow("Connection check failed", detail: issues.joined(separator: "\n"), icon: "exclamationmark.triangle", tint: .orange)
        }
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    if let defaultPrinter = appState.printers.first {
                        detailRow("Default printer", detail: "\(defaultPrinter.name) · \(appState.labelSizeTitle(for: defaultPrinter.labelSizeKey))", icon: "printer")
                        Divider()
                    }
                    detailRow("HTTPS verified", detail: "Local Browser Print connections are ready on port \(appState.httpsPort).", icon: "checkmark.circle.fill", tint: .green)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            browserTest
            Label("Use the printer icon in the menu bar to manage printers and view labels.", systemImage: "menubar.rectangle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var browserTest: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button(action: appState.openBrowserTest) {
                Label("Open Browser Test", systemImage: "arrow.up.right.square")
            }
            Text("Optional. Check the connection in your browser and send a sample label.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detailRow(_ title: String, detail: String, icon: String, tint: Color = .secondary) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .frame(width: 19)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(detail)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }

    private var controls: some View {
        HStack {
            Button("Skip Setup", action: finish)
            Spacer()
            switch step {
            case .welcome:
                Button("Set Up Printers") { step = .printers }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .printers:
                Button("Back") { step = .welcome }
                Button("Save and Continue") {
                    appState.saveSetupPrinters(printers)
                    printers = appState.printers
                    step = .certificate
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            case .certificate:
                if !startsAtCertificate {
                    Button("Back") { step = .printers }
                }
                if case .verified = connection {
                    Button("Continue") { step = .finished }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else if authorityTrusted == false {
                    Button("Trust HTTPS Certificate", action: trustCertificate)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else if case .failed = connection {
                    Button("Retry Connection") { checkAttempt += 1 }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else if trustError != nil {
                    Button("Check Certificate Again") { checkAttempt += 1 }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            case .finished:
                Button("Done", action: finish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func makeDefault(_ id: UUID) {
        guard let index = printers.firstIndex(where: { $0.id == id }) else { return }
        let printer = printers.remove(at: index)
        printers.insert(printer, at: 0)
    }

    private func finish() {
        appState.finishSetupGuide()
        close()
    }

    private func trustCertificate() {
        if appState.trustHTTPSCertificate() {
            checkAttempt += 1
        } else {
            trustError = appState.certificateTrustMessage
        }
    }

    private func checkConnection() async {
        authorityTrusted = nil
        trustError = nil
        connection = .unchecked
        do {
            authorityTrusted = try appState.isHTTPSAuthorityTrusted()
        } catch {
            trustError = "Could not check the local CA: \(error.localizedDescription)"
            return
        }
        guard authorityTrusted == true else { return }

        connection = .checking
        let port = appState.httpsPort
        let printers = appState.printers
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 5
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        async let localhost = Self.check(host: "localhost", port: port, printers: printers, session: session)
        async let loopback = Self.check(host: "127.0.0.1", port: port, printers: printers, session: session)
        let issues = await [localhost, loopback].compactMap { $0 }
        guard !Task.isCancelled else { return }
        connection = issues.isEmpty ? .verified : .failed(issues)
    }

    private nonisolated static func check(
        host: String,
        port: UInt16,
        printers: [AppState.PrinterConfig],
        session: URLSession
    ) async -> String? {
        var address = URLComponents()
        address.scheme = "https"
        address.host = host
        address.port = Int(port)
        address.path = "/available"
        guard let url = address.url else { return "Invalid HTTPS address for \(host)." }

        for attempt in 0..<4 {
            do {
                let (data, response) = try await session.data(from: url)
                guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    return "\(host): the HTTPS listener returned an unexpected response."
                }
                guard let available = try? JSONDecoder().decode(BrowserPrintAvailableResponse.self, from: data),
                      available.printer.count == printers.count,
                      zip(available.printer, printers).allSatisfy({ device, printer in
                          device.uid == "\(printer.id.uuidString)@localhost:\(port)" && device.name == printer.name
                      }) else {
                    return "\(host): /available did not return the configured printer list."
                }
                return nil
            } catch let error as URLError {
                switch error.code {
                case .serverCertificateHasBadDate, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                     .serverCertificateNotYetValid:
                    return "\(host): macOS rejected the HTTPS certificate."
                case .secureConnectionFailed:
                    return "\(host): the HTTPS handshake failed. \(error.localizedDescription)"
                case .cannotConnectToHost where attempt < 3, .networkConnectionLost where attempt < 3:
                    do {
                        try await Task.sleep(nanoseconds: 300_000_000)
                    } catch {
                        return nil
                    }
                default:
                    return "\(host): could not reach the HTTPS listener on port \(port). \(error.localizedDescription)"
                }
            } catch {
                return "\(host): \(error.localizedDescription)"
            }
        }
        return "\(host): could not reach the HTTPS listener on port \(port)."
    }
}
