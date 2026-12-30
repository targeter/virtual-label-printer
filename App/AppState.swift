import Foundation
import AppKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    struct PrinterConfig: Identifiable, Codable, Equatable {
        let id: UUID
        var name: String
        var labelSizeKey: String
    }

    @Published var serverStatus = "Starting"
    @Published var lastRequestSummary: String?
    @Published var httpPortInput: String
    @Published var httpsPortInput: String
    @Published var portMessage: String?
    @Published var certificateTrustMessage: String?
    @Published var printers: [PrinterConfig]
    @Published private var printerMediaStates: [UUID: PrinterMediaState] = [:]

    private(set) var httpPort: UInt16
    private(set) var httpsPort: UInt16
    private(set) var shouldOpenSetupGuide: Bool

    private var controller: ServerController?
    private let tlsIdentityManager = TLSIdentityManager()
    private let windowManager = PreviewWindowManager()
    private lazy var printerSpool = PrinterSpool { [weak self] printer, zpl in
        if let imageData = try? await ZPLRenderer().render(zpl: zpl, labelDimensions: printer.labelDimensions) {
            await self?.handle(event: .labelPreview(zpl: zpl, imageData: imageData, printerName: printer.name))
        }
    }
    private var started = false
    private static let defaultHTTPPort: UInt16 = 9100
    private static let defaultHTTPSPort: UInt16 = 9101
    private static let httpPortDefaultsKey = "emulator.port"
    private static let httpsPortDefaultsKey = "emulator.https-port"
    private static let printersDefaultsKey = "emulator.printers"
    private static let labelSizeDefaultsKey = "emulator.label-size"
    private static let setupGuideDefaultsKey = "setupGuide.status"

    let labelSizeKeys = ["10x5", "10x15", "10x21"]

    private init() {
        let initialHTTPPort = Self.loadPort(forKey: Self.httpPortDefaultsKey, fallback: Self.defaultHTTPPort)
        let initialHTTPSPort = Self.loadPort(forKey: Self.httpsPortDefaultsKey, fallback: Self.defaultHTTPSPort)
        let initialPrinters = Self.loadPrinters()

        httpPort = initialHTTPPort
        httpsPort = initialHTTPSPort
        httpPortInput = String(initialHTTPPort)
        httpsPortInput = String(initialHTTPSPort)
        printers = initialPrinters

        let defaults = UserDefaults.standard
        let existingSettings = [
            Self.printersDefaultsKey, Self.labelSizeDefaultsKey,
            Self.httpPortDefaultsKey, Self.httpsPortDefaultsKey
        ].contains { defaults.object(forKey: $0) != nil }
        let priorIdentity = tlsIdentityManager.hasExistingIdentity()
        let setupStatus = defaults.string(forKey: Self.setupGuideDefaultsKey)
        // Record first launch before the listeners can create their own TLS identity.
        shouldOpenSetupGuide = setupStatus == "started" ||
            (setupStatus == nil && !existingSettings && !priorIdentity)
        if shouldOpenSetupGuide, setupStatus == nil {
            defaults.set("started", forKey: Self.setupGuideDefaultsKey)
        }
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        startServer(httpPort: httpPort, httpsPort: httpsPort)
    }

    func applyPortChanges() {
        let trimmedHTTP = httpPortInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsedHTTP = Int(trimmedHTTP), parsedHTTP >= 1, parsedHTTP <= Int(UInt16.max) else {
            portMessage = "HTTP port must be between 1 and 65535."
            httpPortInput = String(httpPort)
            return
        }

        let trimmedHTTPS = httpsPortInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsedHTTPS = Int(trimmedHTTPS), parsedHTTPS >= 1, parsedHTTPS <= Int(UInt16.max) else {
            portMessage = "HTTPS port must be between 1 and 65535."
            httpsPortInput = String(httpsPort)
            return
        }

        let newHTTPPort = UInt16(parsedHTTP)
        let newHTTPSPort = UInt16(parsedHTTPS)
        guard newHTTPPort != newHTTPSPort else {
            portMessage = "HTTP and HTTPS ports must be different."
            return
        }

        guard newHTTPPort != httpPort || newHTTPSPort != httpsPort else {
            portMessage = "Already using HTTP \(httpPort) and HTTPS \(httpsPort)."
            return
        }

        httpPort = newHTTPPort
        httpsPort = newHTTPSPort
        UserDefaults.standard.set(Int(newHTTPPort), forKey: Self.httpPortDefaultsKey)
        UserDefaults.standard.set(Int(newHTTPSPort), forKey: Self.httpsPortDefaultsKey)
        restartServer(message: "Restarting listeners (HTTP \(newHTTPPort), HTTPS \(newHTTPSPort))...")
    }

    func addPrinter() {
        let printer = newPrinter(after: printers)
        printers.append(printer)
        persistPrinters()
        restartServer(message: "Added printer \(printer.name).")
    }

    func newPrinter(after printers: [PrinterConfig]) -> PrinterConfig {
        let lastIndex = printers.compactMap { Self.trailingNumber(in: $0.name) }.max() ?? 0
        let nextIndex = lastIndex == Int.max ? printers.count + 1 : lastIndex + 1
        return PrinterConfig(id: UUID(), name: "Printer \(nextIndex)", labelSizeKey: "10x5")
    }

    func saveSetupPrinters(_ draft: [PrinterConfig]) {
        guard !draft.isEmpty else { return }
        let saved = draft.map { printer in
            let name = printer.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return PrinterConfig(id: printer.id, name: name.isEmpty ? "Printer" : name, labelSizeKey: printer.labelSizeKey)
        }
        let changed = saved != printers
        printers = saved
        let ids = Set(saved.map(\.id))
        printerMediaStates = printerMediaStates.filter { ids.contains($0.key) }
        persistPrinters()
        if changed {
            restartServer(message: "Updated setup printers.")
        }
    }

    func finishSetupGuide() {
        shouldOpenSetupGuide = false
        UserDefaults.standard.set("finished", forKey: Self.setupGuideDefaultsKey)
    }

    func openBrowserTest() {
        var link = URLComponents()
        link.scheme = "https"
        link.host = "targeter.github.io"
        link.path = "/virtual-label-printer/"
        link.fragment = "port=\(httpsPort)"
        if let url = link.url {
            NSWorkspace.shared.open(url)
        }
    }

    func isHTTPSAuthorityTrusted() throws -> Bool {
        try tlsIdentityManager.isAuthorityTrustedForCurrentUser()
    }

    var hasLegacyHTTPSIdentity: Bool {
        tlsIdentityManager.hasExistingIdentity(legacyOnly: true)
    }

    func removePrinter(id: UUID) {
        guard printers.count > 1 else {
            portMessage = "At least one printer must remain."
            return
        }
        printers.removeAll { $0.id == id }
        printerMediaStates.removeValue(forKey: id)
        persistPrinters()
        restartServer(message: "Removed printer.")
    }

    func updatePrinterName(id: UUID, name: String) {
        guard let index = printers.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        printers[index].name = trimmed.isEmpty ? "Printer" : trimmed
        persistPrinters()
        restartServer(message: "Updated printer names.")
    }

    func updatePrinterLabelSize(id: UUID, key: String) {
        guard Self.labelDimensionsByKey[key] != nil,
              let index = printers.firstIndex(where: { $0.id == id }) else { return }
        printers[index].labelSizeKey = key
        persistPrinters()
        restartServer(message: "Updated printer paper sizes.")
    }

    func mediaState(for id: UUID) -> PrinterMediaState {
        printerMediaStates[id] ?? .ready
    }

    func applyMediaAction(_ action: PrinterMediaState.Action, to id: UUID) {
        if let state = printerSpool.apply(action, to: id) {
            printerMediaStates[id] = state
        }
    }

    func showLabelWindow() {
        windowManager.presentWindow()
    }

    @discardableResult
    func trustHTTPSCertificate() -> Bool {
        do {
            let result = try tlsIdentityManager.trustCertificateForCurrentUser()
            switch result {
            case .installed:
                certificateTrustMessage = "The local HTTPS CA is trusted in your user Keychain."
            case .alreadyTrusted:
                certificateTrustMessage = "The local HTTPS CA is already trusted."
            }
            return true
        } catch {
            certificateTrustMessage = "Failed to trust certificate: \(error.localizedDescription)"
            return false
        }
    }

    private func startServer(httpPort: UInt16, httpsPort: UInt16) {
        serverStatus = "Starting"
        let serverPrinters = printers.map {
            ServerPrinter(id: $0.id, name: $0.name, labelDimensions: Self.labelDimensionsByKey[$0.labelSizeKey] ?? "3.94x1.97")
        }
        printerSpool.configure(printers: serverPrinters)
        let controller = ServerController(
            httpPort: httpPort,
            httpsPort: httpsPort,
            printers: serverPrinters,
            printerSpool: printerSpool
        ) { [weak self] event in
            Task { @MainActor in
                self?.handle(event: event)
            }
        }
        self.controller = controller
        controller.start()
    }

    func labelSizeTitle(for key: String) -> String {
        switch key {
        case "10x5": return "10 x 5 cm"
        case "10x15": return "10 x 15 cm"
        case "10x21": return "10 x 21 cm"
        default: return "10 x 5 cm"
        }
    }

    private static let labelDimensionsByKey: [String: String] = [
        "10x5": "3.94x1.97",
        "10x15": "3.94x5.91",
        "10x21": "3.94x8.27"
    ]

    private func restartServer(message: String) {
        portMessage = message
        guard started else { return }
        controller?.stop()
        startServer(httpPort: httpPort, httpsPort: httpsPort)
    }

    private func persistPrinters() {
        if let data = try? JSONEncoder().encode(printers) {
            UserDefaults.standard.set(data, forKey: Self.printersDefaultsKey)
        }
    }

    private static func loadPrinters() -> [PrinterConfig] {
        if let data = UserDefaults.standard.data(forKey: Self.printersDefaultsKey),
           let decoded = try? JSONDecoder().decode([PrinterConfig].self, from: data) {
            let normalized = decoded.map { printer in
                PrinterConfig(
                    id: printer.id,
                    name: printer.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Printer" : printer.name,
                    labelSizeKey: Self.labelDimensionsByKey[printer.labelSizeKey] == nil ? "10x5" : printer.labelSizeKey
                )
            }
            if !normalized.isEmpty {
                return normalized
            }
        }

        let legacySize = UserDefaults.standard.string(forKey: Self.labelSizeDefaultsKey)
        let initialSize = Self.labelDimensionsByKey.keys.contains(legacySize ?? "") ? (legacySize ?? "10x5") : "10x5"
        return [PrinterConfig(id: UUID(), name: "Printer 1", labelSizeKey: initialSize)]
    }

    private static func trailingNumber(in value: String) -> Int? {
        let digits = value.reversed().prefix { $0.isNumber }.reversed()
        guard !digits.isEmpty else { return nil }
        return Int(String(digits))
    }

    private static func loadPort(forKey key: String, fallback: UInt16) -> UInt16 {
        let stored = UserDefaults.standard.integer(forKey: key)
        if stored >= 1 && stored <= Int(UInt16.max) {
            return UInt16(stored)
        }
        return fallback
    }

    private func handle(event: ServerEvent) {
        switch event {
        case .serverStarted(let httpPort, let httpsPort):
            serverStatus = "Running"
            if certificateTrustMessage == nil, (try? tlsIdentityManager.isAuthorityTrustedForCurrentUser()) == false {
                certificateTrustMessage = "For HTTPS, click Trust HTTPS Cert to trust this installation’s certificate."
            }
            httpPortInput = String(httpPort)
            httpsPortInput = String(httpsPort)
            portMessage = "Listening on HTTP \(httpPort) and HTTPS \(httpsPort)."
            lastRequestSummary = "Server started on HTTP \(httpPort) and HTTPS \(httpsPort)."
        case .serverFailed(let details):
            serverStatus = "Failed"
            portMessage = "Failed to start listeners: \(details)"
            lastRequestSummary = "Server failed: \(details)"
        case .request(let method, let path, let bodyPreview):
            lastRequestSummary = "\(method) \(path)\n\(bodyPreview)"
        case .labelPreview(let zpl, let imageData, let printerName):
            windowManager.show(zpl: zpl, imageData: imageData, printerName: printerName)
        }
    }
}
