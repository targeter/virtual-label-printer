import AppKit
import Carbon
import Sparkle

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        application.mainMenu = delegate.makeMainMenu()
        withExtendedLifetime(delegate) {
            application.run()
        }
    }

    private let appState = AppState.shared
    private let statusMenu = NSMenu()
    private var statusItem: NSStatusItem?
    private var setupWindow: SetupGuideWindow?

    private(set) lazy var updaterController: SPUStandardUpdaterController? = {
        #if DEBUG
        return nil
        #else
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        #endif
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // AppKit is still handling the launch Apple event at this point.
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let isLoginLaunch = launchEvent?.eventID == kAEOpenApplication
            && launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem

        NSApp.setActivationPolicy(.accessory)
        appState.startIfNeeded()
        _ = updaterController
        appState.openPrintSettings = { [weak self] printer in
            self?.openPrintSettings(for: printer)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon
        item.button?.setAccessibilityLabel("Virtual Label Printer")
        statusMenu.delegate = self
        item.menu = statusMenu
        statusItem = item

        if appState.shouldOpenSetupGuide {
            showSetup(at: .welcome)
        }

        if !isLoginLaunch {
            LaunchSplash.show(menuBarIcon: Self.menuBarIcon)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: "Server: \(appState.serverStatus)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        if #available(macOS 14.0, *) {
            menu.addItem(.sectionHeader(title: "Printers"))
        } else {
            menu.addItem(NSMenuItem(title: "Printers", action: nil, keyEquivalent: ""))
        }
        for printer in appState.printers {
            menu.addItem(printerMenu(for: printer))
        }

        menu.addItem(.separator())
        if (try? appState.isHTTPSAuthorityTrusted()) == false {
            addAction("Set Up HTTPS Certificate…", #selector(openCertificateSetup), to: menu)
        }
        addAction("Show Labels", #selector(showLabels), to: menu)
        addAction("Setup Guide…", #selector(openSetup), to: menu)
        addAction("Open Browser Test", #selector(openBrowserTest), to: menu)
        addAction("Settings…", #selector(openSettings), key: ",", to: menu)

        menu.addItem(.separator())
        addAction("About Virtual Label Printer", #selector(showAbout), to: menu)
        addAction("Changelog…", #selector(showChangelog), to: menu)
        if updaterController != nil {
            addAction("Check for Updates…", #selector(checkForUpdates), to: menu)
        }
        addAction("Quit Virtual Label Printer", #selector(quit), key: "q", to: menu)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(checkForUpdates) {
            return updaterController?.updater.canCheckForUpdates == true
        }
        return true
    }

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let app = NSMenuItem()
        let appMenu = NSMenu()
        addAction("About Virtual Label Printer", #selector(showAbout), to: appMenu)
        appMenu.addItem(.separator())
        addAction("Quit Virtual Label Printer", #selector(quit), key: "q", to: appMenu)
        app.submenu = appMenu
        mainMenu.addItem(app)

        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu
        mainMenu.addItem(edit)

        let window = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.submenu = windowMenu
        mainMenu.addItem(window)
        return mainMenu
    }

    private func printerMenu(for printer: AppState.PrinterConfig) -> NSMenuItem {
        let status = appState.printerStatus(for: printer.id)
        var activeStates: [String] = []
        if status.isUnreachable { activeStates.append("Unreachable") }
        if status.isCoverOpen { activeStates.append("Cover Open") }
        if status.isManuallyPaused { activeStates.append("Paused") }

        let mediaAction: (String, PrinterStatus.Action)
        switch status.media {
        case .ready:
            mediaAction = ("Simulate Paper Out", .simulatePaperOut)
        case .paperOut:
            activeStates.append("Paper Out")
            mediaAction = ("Refill Paper", .refill)
        case .waitingForFeed:
            activeStates.append("Waiting for FEED")
            mediaAction = ("Resume (FEED)", .feed)
        }

        let title = activeStates.isEmpty ? printer.name : "\(printer.name) (\(activeStates.joined(separator: ", ")))"
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        addPrinterAction("Paused", .setPaused(!status.isManuallyPaused), to: submenu, printer: printer.id, checked: status.isManuallyPaused)
        addPrinterAction("Cover Open", .setCoverOpen(!status.isCoverOpen), to: submenu, printer: printer.id, checked: status.isCoverOpen)
        addPrinterAction("Unreachable", .setUnreachable(!status.isUnreachable), to: submenu, printer: printer.id, checked: status.isUnreachable)
        submenu.addItem(.separator())
        addPrinterAction(mediaAction.0, mediaAction.1, to: submenu, printer: printer.id)
        submenu.addItem(.separator())
        addAction("Print Settings…", #selector(openPrinterSettings(_:)), to: submenu).representedObject = printer.id
        addAction("Power Cycle", #selector(powerCycle(_:)), to: submenu).representedObject = printer.id
        item.submenu = submenu
        return item
    }

    private struct PrinterMenuSelection {
        let printer: UUID
        let action: PrinterStatus.Action
    }

    private func addPrinterAction(
        _ title: String,
        _ action: PrinterStatus.Action,
        to menu: NSMenu,
        printer: UUID,
        checked: Bool = false
    ) {
        let item = addAction(title, #selector(changePrinterStatus(_:)), to: menu)
        item.representedObject = PrinterMenuSelection(printer: printer, action: action)
        item.state = checked ? .on : .off
    }

    @discardableResult
    private func addAction(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func changePrinterStatus(_ sender: NSMenuItem) {
        guard let selection = sender.representedObject as? PrinterMenuSelection else { return }
        appState.applyPrinterAction(selection.action, to: selection.printer)
    }

    @objc private func openPrinterSettings(_ sender: NSMenuItem) {
        guard let printer = sender.representedObject as? UUID else { return }
        openPrintSettings(for: printer)
    }

    private func openPrintSettings(for printer: UUID) {
        guard appState.printers.contains(where: { $0.id == printer }) else { return }
        appState.printSettingsPrinter = printer
        openSettings()
    }

    @objc private func powerCycle(_ sender: NSMenuItem) {
        guard let printer = sender.representedObject as? UUID else { return }
        appState.powerCyclePrinter(printer)
    }

    @objc private func showAbout() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: "GitHub",
            attributes: [
                .link: "https://github.com/targeter/virtual-label-printer",
                .paragraphStyle: paragraph
            ]
        )

        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // AppKit reads the marketing version and build from the running bundle.
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Virtual Label Printer",
            .credits: credits
        ])
    }

    @objc private func showChangelog() { ChangelogWindowController.show() }
    @objc private func showLabels() { appState.showLabelWindow() }
    @objc private func openSettings() { SettingsWindowController.show(updater: updaterController?.updater) }
    @objc private func openBrowserTest() { appState.openBrowserTest() }
    @objc private func checkForUpdates() { updaterController?.checkForUpdates(nil) }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSetup() { showSetup(at: .welcome) }
    @objc private func openCertificateSetup() { showSetup(at: .certificate) }
    @objc private func bringSetupForward() { setupWindow?.showWindow(nil) }

    private func showSetup(at step: SetupGuideView.Step) {
        if let setupWindow {
            setupWindow.showWindow(nil)
            return
        }

        SettingsWindowController.closeIfVisible()
        let guide = SetupGuideWindow(appState: appState, step: step) { [weak self] in
            guard let self else { return }
            self.statusItem?.menu = self.statusMenu
            self.setupWindow = nil
        }
        setupWindow = guide
        statusItem?.menu = nil
        statusItem?.button?.target = self
        statusItem?.button?.action = #selector(bringSetupForward)
        guide.showWindow(nil)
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
