import AppKit
import SwiftUI

@MainActor
final class ChangelogWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: ChangelogWindowController?

    static func show() {
        let controller = shared ?? ChangelogWindowController()
        shared = controller
        controller.showWindow(nil)
    }

    private init() {
        let size = NSSize(width: 560, height: 440)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "Changelog"
        window.contentMinSize = NSSize(width: 360, height: 250)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        let host = NSHostingController(rootView: ChangelogView())
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(size)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ChangelogWindowController must be created programmatically")
    }

    override func showWindow(_ sender: Any?) {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKeyAndOrderFront(sender)
        if !NSApp.isActive {
            window?.orderFrontRegardless()
        }
    }

    func windowWillClose(_ notification: Notification) {
        Self.shared = nil
    }
}

private struct ChangelogView: View {
    private static let releasesURL = URL(string: "https://github.com/targeter/virtual-label-printer/releases")!
    private static let apiURL = URL(string: "https://api.github.com/repos/targeter/virtual-label-printer/releases?per_page=100")!

    private struct Release: Decodable, Identifiable {
        let id: Int
        let tagName: String
        let htmlUrl: URL
        let body: String?
    }

    private enum LoadState {
        case loading
        case loaded([Release])
        case failed
    }

    @State private var state = LoadState.loading

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch state {
                case .loading:
                    ProgressView("Loading release notes…")
                case .loaded(let releases) where releases.isEmpty:
                    Text("No release notes are available.")
                        .foregroundStyle(.secondary)
                case .loaded(let releases):
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(releases) { release in
                                releaseNotes(release)
                                if release.id != releases.last?.id {
                                    Divider()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                case .failed:
                    Text("Couldn’t load the release notes from GitHub.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            Link("Open GitHub Releases", destination: Self.releasesURL)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(14)
        }
        .task { await loadReleases() }
    }

    private func releaseNotes(_ release: Release) -> some View {
        let lines = (release.body ?? "").split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return VStack(alignment: .leading, spacing: 7) {
            Link(release.tagName, destination: release.htmlUrl)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(lines.indices, id: \.self) { index in
                let line = lines[index]
                if line.hasPrefix("#"), let space = line.firstIndex(of: " "),
                   line[..<space].allSatisfy({ $0 == "#" }) {
                    markdown(String(line[line.index(after: space)...]))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        markdown(String(line.dropFirst(2)))
                    }
                } else if !line.isEmpty {
                    markdown(line)
                }
            }
        }
    }

    private func markdown(_ line: String) -> some View {
        let formatted = try? AttributedString(
            markdown: line,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )
        return Text(formatted ?? AttributedString(line))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func loadReleases() async {
        do {
            var request = URLRequest(url: Self.apiURL, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                state = .failed
                return
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            state = .loaded(try decoder.decode([Release].self, from: data))
        } catch {
            if !Task.isCancelled {
                state = .failed
            }
        }
    }
}
