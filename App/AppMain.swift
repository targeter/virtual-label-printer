import SwiftUI
import AppKit

@main
struct VirtualLabelPrinterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    init() {
        AppState.shared.startIfNeeded()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(appState)
        } label: {
            Image(nsImage: Self.menuBarIcon)
                .accessibilityLabel("Virtual Label Printer")
        }
        .menuBarExtraStyle(.window)
    }

    private static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()

            let printer = NSBezierPath(
                roundedRect: NSRect(x: 1, y: 2, width: 16, height: 9),
                xRadius: 3,
                yRadius: 3
            )
            printer.appendRect(NSRect(x: 4, y: 7.5, width: 10, height: 3.5))
            printer.appendOval(in: NSRect(x: 13, y: 4.5, width: 1.5, height: 1.5))
            printer.windingRule = .evenOdd
            printer.fill()

            let label = NSBezierPath(
                roundedRect: NSRect(x: 5, y: 9, width: 8, height: 7),
                xRadius: 0.8,
                yRadius: 0.8
            )
            label.appendRect(NSRect(x: 7, y: 11, width: 1, height: 3))
            label.appendRect(NSRect(x: 9, y: 11, width: 2, height: 3))
            label.windingRule = .evenOdd
            label.fill()

            return true
        }
        image.isTemplate = true
        return image
    }()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

private struct MenuContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var printerRowsHeight: CGFloat?
    private let maxPrinterRowsHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Virtual Label Printer")
                .font(.headline)
            Text("Status: \(appState.serverStatus)")
                .font(.subheadline)

            Divider()
            Text("Printers")
                .font(.subheadline.weight(.semibold))
            ScrollView {
                printerRows
            }
            .frame(height: min(printerRowsHeight ?? maxPrinterRowsHeight, maxPrinterRowsHeight))
            .onPreferenceChange(PrinterRowsHeightKey.self) { printerRowsHeight = $0 }

            Divider()
            HStack(spacing: 8) {
                Text("HTTP")
                    .font(.caption)
                TextField("9100", text: $appState.httpPortInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Text("HTTPS")
                    .font(.caption)
                TextField("9101", text: $appState.httpsPortInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
            }
            HStack(spacing: 8) {
                Button("Apply Ports") {
                    appState.applyPortChanges()
                }
                Button("Trust HTTPS Cert") {
                    appState.trustHTTPSCertificate()
                }
            }
            if let message = appState.portMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let certificateMessage = appState.certificateTrustMessage {
                Text(certificateMessage)
                    .font(.subheadline)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Divider()
            if let summary = appState.lastRequestSummary {
                Text("Last request")
                    .font(.subheadline.weight(.semibold))
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
            } else {
                Text("No requests yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Add Printer") {
                    appState.addPrinter()
                }
                Button("Show Labels") {
                    appState.showLabelWindow()
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 420)
    }

    private var printerRows: some View {
        VStack(spacing: 10) {
            ForEach(appState.printers) { printer in
                PrinterRowView(printer: printer)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: PrinterRowsHeightKey.self, value: geometry.size.height)
            }
        }
    }
}

private struct PrinterRowsHeightKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

private struct PrinterRowView: View {
    @EnvironmentObject private var appState: AppState
    let printer: AppState.PrinterConfig
    @State private var draftName: String

    init(printer: AppState.PrinterConfig) {
        self.printer = printer
        _draftName = State(initialValue: printer.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Printer name", text: $draftName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        appState.updatePrinterName(id: printer.id, name: draftName)
                    }
                Button("Save") {
                    appState.updatePrinterName(id: printer.id, name: draftName)
                }
                Button("Remove") {
                    appState.removePrinter(id: printer.id)
                }
            }

            HStack(spacing: 8) {
                Text("Paper")
                    .font(.caption)
                Picker("Paper", selection: Binding(
                    get: { printer.labelSizeKey },
                    set: { appState.updatePrinterLabelSize(id: printer.id, key: $0) }
                )) {
                    ForEach(appState.labelSizeKeys, id: \.self) { key in
                        Text(appState.labelSizeTitle(for: key)).tag(key)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
            }
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .onChange(of: printer.name) { newName in
            if newName != draftName {
                draftName = newName
            }
        }
    }
}
