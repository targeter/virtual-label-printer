import AppKit
import SwiftUI
import Sparkle

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?

    static func show(updater: SPUUpdater?) {
        let controller = shared ?? SettingsWindowController(updater: updater)
        shared = controller
        controller.showWindow(nil)
    }

    static func closeIfVisible() {
        if shared?.window?.isVisible == true {
            shared?.close()
        }
    }

    private init(updater: SPUUpdater?) {
        let contentSize = NSSize(width: 680, height: 500)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "Virtual Label Printer Settings"
        window.contentMinSize = NSSize(width: 600, height: 420)
        window.toolbarStyle = .automatic
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hostingController = NSHostingController(
            rootView: SettingsView(updater: updater).environmentObject(AppState.shared)
        )
        hostingController.sizingOptions = []
        window.contentViewController = hostingController
        window.setContentSize(contentSize)
        window.center()
        window.setFrameAutosaveName("SettingsWindow")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController must be created programmatically")
    }

    override func showWindow(_ sender: Any?) {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(sender)
        }
        // Only the explicitly opened Settings window temporarily uses the Dock and app switcher.
        NSApp.setActivationPolicy(.regular)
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
        DispatchQueue.main.async { [weak self] in
            guard self?.window?.isVisible != true else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
