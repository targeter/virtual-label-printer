import SwiftUI
import AppKit
import Sparkle

@main
struct VirtualLabelPrinterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    init() {
        AppState.shared.startIfNeeded()
    }

    var body: some Scene {
        MenuBarExtra {
            Text("Server: \(appState.serverStatus)")

            Section("Printers") {
                ForEach(appState.printers) { printer in
                    printerMenu(for: printer)
                }
            }

            Divider()

            Button {
                appState.showLabelWindow()
            } label: {
                Label("Show Labels", systemImage: "doc.text.magnifyingglass")
            }

            Button {
                SettingsWindowController.show()
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            if let updaterController = appDelegate.updaterController {
                CheckForUpdatesButton(controller: updaterController)
            }

            Button("Quit Virtual Label Printer") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(nsImage: Self.menuBarIcon)
                .accessibilityLabel("Virtual Label Printer")
        }
        .menuBarExtraStyle(.menu)
    }

    private func printerMenu(for printer: AppState.PrinterConfig) -> some View {
        let title: String
        let actionTitle: String
        let action: PrinterMediaState.Action
        switch appState.mediaState(for: printer.id) {
        case .ready:
            title = printer.name
            actionTitle = "Simulate Paper Out"
            action = .simulatePaperOut
        case .paperOut:
            title = "\(printer.name) (Paper Out)"
            actionTitle = "Refill Paper"
            action = .refill
        case .waitingForFeed:
            title = "\(printer.name) (Waiting for FEED)"
            actionTitle = "Resume (FEED)"
            action = .feed
        }

        return Menu(title) {
            Button(actionTitle) {
                appState.applyMediaAction(action, to: printer.id)
            }
        }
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

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) lazy var updaterController: SPUStandardUpdaterController? = {
        #if DEBUG
        return nil
        #else
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        #endif
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = updaterController
    }
}

private struct CheckForUpdatesButton: View {
    let controller: SPUStandardUpdaterController
    @State private var canCheckForUpdates = false

    var body: some View {
        Button("Check for Updates…") {
            controller.checkForUpdates(nil)
        }
        .disabled(!canCheckForUpdates)
        .onReceive(controller.updater.publisher(for: \.canCheckForUpdates)) { canCheckForUpdates = $0 }
    }
}
