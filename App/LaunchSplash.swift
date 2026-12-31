import AppKit
import SwiftUI

@MainActor
enum LaunchSplash {
    static let preferenceKey = "launchSplash.enabled"
    static let defaultEnabled = true

    static func show(menuBarIcon: NSImage) {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [preferenceKey: defaultEnabled])
        guard defaults.bool(forKey: preferenceKey) else { return }

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let splash = LaunchSplashView(menuBarIcon: menuBarIcon)
        let naturalSize = LaunchSplashView.size
        let scale = min(1, visibleFrame.width / naturalSize.width, visibleFrame.height / naturalSize.height)
        let size = NSSize(width: naturalSize.width * scale, height: naturalSize.height * scale)
        let content = NSHostingView(
            rootView: splash.scaleEffect(scale).frame(width: size.width, height: size.height)
        )
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Virtual Label Printer"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = content

        panel.setFrameOrigin(NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        ))
        panel.orderFrontRegardless()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            panel.orderOut(nil)
        }
    }
}

private struct LaunchSplashView: View {
    static let size = CGSize(width: 680, height: 276)

    @Environment(\.colorScheme) private var colorScheme
    let menuBarIcon: NSImage

    private var palette: Palette { colorScheme == .dark ? .dark : .light }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 92, height: 92)
                .accessibilityHidden(true)

            VStack(spacing: 3) {
                Text("Virtual Label Printer")
                    .font(.system(size: 33, weight: .semibold))
                    .foregroundStyle(palette.title)
                    .accessibilityAddTraits(.isHeader)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("Version \(version)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
            }
            .padding(.top, 5)

            Rectangle()
                .fill(palette.rule)
                .frame(width: 44, height: 1)
                .padding(.top, 22)
                .accessibilityHidden(true)

            HStack(spacing: 8) {
                Image(nsImage: menuBarIcon)
                    .renderingMode(.template)
                    .accessibilityHidden(true)
                Text("Find the printer icon in the macOS menu bar")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(palette.secondary)
            .padding(.top, 17)
        }
        .padding(.top, 25)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(palette.border)
        }
    }

    private struct Palette {
        static let light = Palette(surface: 0xFBFDFB, title: 0x163735, secondary: 0x3D635F, rule: 0xD2DFDA, border: 0xC3D0CA)
        static let dark = Palette(surface: 0x102F37, title: 0xF1FBF7, secondary: 0xB5D0CA, rule: 0x3A5F62, border: 0x33555A)

        let surface: Color
        let title: Color
        let secondary: Color
        let rule: Color
        let border: Color

        init(surface: UInt32, title: UInt32, secondary: UInt32, rule: UInt32, border: UInt32) {
            self.surface = Self.color(surface)
            self.title = Self.color(title)
            self.secondary = Self.color(secondary)
            self.rule = Self.color(rule)
            self.border = Self.color(border)
        }

        private static func color(_ rgb: UInt32) -> Color {
            Color(
                red: Double((rgb >> 16) & 0xFF) / 255,
                green: Double((rgb >> 8) & 0xFF) / 255,
                blue: Double(rgb & 0xFF) / 255
            )
        }
    }
}
