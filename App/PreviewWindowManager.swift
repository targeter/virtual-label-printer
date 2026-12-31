import AppKit
import SwiftUI

@MainActor
final class PreviewWindowManager: NSObject, NSWindowDelegate, ObservableObject {
    struct Label: Identifiable {
        let id = UUID()
        let number: Int
        let image: NSImage?
        let clippingImage: NSImage?
        let settings: PrinterPrintSettings
        let quantity: Int
        let duration: Double
    }

    struct Job: Identifiable {
        let id: Int
        let printer: ServerPrinter
        let original: String
        let summary: [String]
        let changes: [String]
        let quantity: Int
        let duration: Double
        let labelCount: Int
        var labels: [Label]
    }

    @Published private(set) var jobs: [Job] = []
    var openPrinterSettings: ((UUID) -> Void)?
    private var window: NSWindow?
    private let placementMargin: CGFloat = 16
    private let preferredContentSize = NSSize(width: 520, height: 760)

    func show(job: PrintJob, printer: ServerPrinter, pages: [[RenderedLabelPage]]) {
        var labels: [Label] = []
        for (format, formatPages) in zip(job.labels, pages) {
            let duration = (printer.labelDimensions.split(separator: "x").last.flatMap { Double($0) } ?? 1.97)
                / format.settings.current(.speed).value * Double(format.quantity)
            let pageCount = max(1, formatPages.count)
            for index in 0..<pageCount {
                let page = formatPages.isEmpty ? nil : formatPages[index].page
                let artwork = page.flatMap {
                    LabelArtwork(page: $0, settings: format.settings, passthrough: job.passthrough)
                }
                labels.append(Label(number: labels.count + 1, image: artwork?.image(showClipping: false),
                                    clippingImage: artwork?.image(showClipping: true), settings: format.settings,
                                    quantity: index == 0 ? format.quantity : 0, duration: index == 0 ? duration : 0))
            }
        }
        guard !labels.isEmpty || !job.changes.isEmpty else { return }
        jobs.append(Job(id: job.number, printer: printer, original: job.original,
                        summary: job.summary, changes: job.changes,
                        quantity: labels.reduce(0) { $0 + $1.quantity },
                        duration: labels.reduce(0) { $0 + $1.duration }, labelCount: labels.count, labels: labels))
        ensureWindow()
        if let window {
            if let screen = activeScreen(), !window.isVisible || !screen.visibleFrame.contains(window.frame) {
                position(window: window, on: screen)
            }
            window.orderFrontRegardless()
        }
    }

    func presentWindow() {
        ensureWindow()
        if let window {
            if let screen = activeScreen() { position(window: window, on: screen) }
            window.orderFrontRegardless()
        }
    }

    func remove(label: UUID, from job: Int) {
        guard let index = jobs.firstIndex(where: { $0.id == job }) else { return }
        jobs[index].labels.removeAll { $0.id == label }
        if jobs[index].labels.isEmpty && jobs[index].changes.isEmpty { jobs.remove(at: index) }
        if jobs.isEmpty { window?.orderOut(nil) }
    }

    func clear() {
        jobs.removeAll()
        window?.orderOut(nil)
    }

    private func ensureWindow() {
        guard window == nil else { return }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: preferredContentSize),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "Label Previews"
        window.isReleasedWhenClosed = false
        let hosting = NSHostingController(rootView: PreviewFeed(manager: self))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.delegate = self
        self.window = window
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
    private func position(window: NSWindow, on screen: NSScreen) {
        let visible = screen.visibleFrame
        let preferredFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: preferredContentSize))
        let horizontalMargin = min(placementMargin, visible.width / 4)
        let verticalMargin = min(placementMargin, visible.height / 4)
        let width = min(preferredFrame.width, visible.width - 2 * horizontalMargin)
        let height = min(preferredFrame.height, visible.height - 2 * verticalMargin)
        window.setFrame(NSRect(
            x: visible.maxX - horizontalMargin - width,
            y: visible.maxY - verticalMargin - height,
            width: width,
            height: height
        ), display: true)
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
    }
}

private struct PreviewFeed: View {
    @ObservedObject var manager: PreviewWindowManager

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Label Notifications").font(.headline)
                Spacer()
                if !manager.jobs.isEmpty { Button("Clear All", action: manager.clear) }
            }
            .padding(12)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(manager.jobs) { job in
                            PreviewJobCard(job: job, manager: manager) { source in
                                withAnimation { reader.scrollTo(source, anchor: .top) }
                            }
                            .id(job.id)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: manager.jobs.last?.id) { id in
                    if let id { reader.scrollTo(id, anchor: .top) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PreviewJobCard: View {
    let job: PreviewWindowManager.Job
    @ObservedObject var manager: PreviewWindowManager
    let showSource: (Int) -> Void
    @AppStorage("preview.payload.expanded") private var preferredPayloadExpanded = true
    @State private var payloadExpanded: Bool?
    @State private var changesExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Job #\(job.id)").font(.headline)
                    Text(job.printer.name + quantityText).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Printer Settings") { manager.openPrinterSettings?(job.printer.id) }
                    .buttonStyle(.borderless)
            }
            if !job.changes.isEmpty {
                DisclosureGroup(isExpanded: $changesExpanded) {
                    ForEach(Array(job.changes.enumerated()), id: \.offset) { _, change in
                        Text(change).font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 4)
                } label: {
                    Text(job.summary.isEmpty ? "ZPL settings commands" : job.summary.joined(separator: " · "))
                        .font(.subheadline.weight(.medium))
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            }
            ForEach(job.labels) { label in
                Divider()
                PreviewLabelCard(label: label, count: job.labelCount, job: job.id,
                                 sourceAvailable: { source in manager.jobs.contains { $0.id == source } },
                                 showSource: showSource) {
                    manager.remove(label: label.id, from: job.id)
                }
            }
            DisclosureGroup("ZPL Payload", isExpanded: Binding(
                get: { payloadExpanded ?? preferredPayloadExpanded },
                set: { payloadExpanded = $0; preferredPayloadExpanded = $0 }
            )) {
                ScrollView([.vertical, .horizontal]) {
                    Text(job.original)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 105)
                .padding(.top, 6)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private var quantityText: String {
        guard job.quantity > 0 else { return "" }
        let seconds = job.duration.formatted(.number.precision(.fractionLength(1)))
        return " · \(job.quantity) labels requested · ≈\(seconds) s"
    }
}

private struct PreviewLabelCard: View {
    let label: PreviewWindowManager.Label
    let count: Int
    let job: Int
    let sourceAvailable: (Int) -> Bool
    let showSource: (Int) -> Void
    let remove: () -> Void
    @State private var showClipping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Label \(label.number) of \(count)").fontWeight(.semibold)
                Text("\(PrintSetting.speed.display(label.settings.current(.speed).value)) · Darkness \(PrintSetting.darkness.display(label.settings.effectiveDarkness))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: remove) {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove label")
            }
            if let image = (showClipping ? label.clippingImage : label.image) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 430, maxHeight: 260)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Printed label")
            } else {
                Label("Label preview could not be rendered", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            if label.clippingImage != nil {
                Button(showClipping ? "Hide Clipping" : "Show Clipping") { showClipping.toggle() }
                    .buttonStyle(.link)
            }
            DisclosureGroup("Effective Settings") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                    ForEach(PrintSetting.allCases) { setting in
                        let value = label.settings.current(setting)
                        GridRow {
                            Text(setting.title)
                            Text(setting.display(value.value)).monospacedDigit()
                            if let source = value.source {
                                if source.job != job && sourceAvailable(source.job) {
                                    Button(source.summary) { showSource(source.job) }.buttonStyle(.link)
                                } else {
                                    Text(source.summary).foregroundStyle(.secondary)
                                }
                            } else {
                                Text("Default").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .font(.caption)
                .padding(.vertical, 6)
            }
        }
    }
}

struct LabelArtwork {
    let raw: CGImage
    let paper: CGRect
    let printable: CGRect
    let transform: CGAffineTransform
    let clippedBounds: CGRect
    let opacity: CGFloat

    init?(page: CGPDFPage, settings: PrinterPrintSettings, passthrough: Bool) {
        let bounds = page.getBoxRect(.mediaBox)
        let rotated = abs(page.rotationAngle) % 180 == 90
        let dotsPerPoint = 8 * 25.4 / 72
        let width = Int(((rotated ? bounds.height : bounds.width) * dotsPerPoint).rounded())
        let height = Int(((rotated ? bounds.width : bounds.height) * dotsPerPoint).rounded())
        guard width > 0, height > 0, width <= 5_000, height <= 5_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }

        let paper = CGRect(x: 0, y: 0, width: width, height: height)
        let printWidth = passthrough ? paper.width : min(paper.width, settings.current(.width).value)
        let printable = CGRect(x: 0, y: 0, width: printWidth, height: paper.height)
        let left = passthrough ? 0 : -settings.current(.left).value
        let top = passthrough ? 0 : -settings.current(.top).value
        let inverted = !passthrough && settings.current(.orientation).value == 1
        let transform = inverted
            ? CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: printWidth - left, ty: paper.height - top)
            : CGAffineTransform(translationX: left, y: top)

        context.setFillColor(gray: 1, alpha: 1)
        context.fill(paper)
        let pageRect = CGRect(x: 0, y: 0, width: rotated ? bounds.height : bounds.width,
                              height: rotated ? bounds.width : bounds.height)
        context.scaleBy(x: paper.width / pageRect.width, y: paper.height / pageRect.height)
        context.concatenate(page.getDrawingTransform(.mediaBox, rect: pageRect, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)

        guard let raw = context.makeImage(), let data = context.data else { return nil }
        self.raw = raw
        self.paper = paper
        self.printable = printable
        self.transform = transform
        opacity = passthrough ? 1 : min(1, 0.18 + settings.effectiveDarkness / 12)

        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var clippedBounds = CGRect.null
        if !printable.contains(paper.applying(transform)) {
            for row in 0..<height {
                for column in 0..<width where pixels[row * context.bytesPerRow + column] < 235 {
                    let point = CGPoint(x: Double(column) + 0.5, y: Double(height - row) - 0.5)
                        .applying(transform)
                    if !printable.contains(point) {
                        clippedBounds = clippedBounds.union(CGRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1))
                    }
                }
            }
        }
        self.clippedBounds = clippedBounds
    }

    func image(showClipping: Bool) -> NSImage? {
        if showClipping && clippedBounds.isNull { return nil }
        let viewport = showClipping ? paper.union(clippedBounds).insetBy(dx: -4, dy: -4) : paper
        return NSImage(size: viewport.size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / viewport.width, y: rect.height / viewport.height)
            context.translateBy(x: -viewport.minX, y: -viewport.minY)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(viewport)

            if showClipping {
                context.saveGState()
                context.setAlpha(0.28)
                context.concatenate(transform)
                context.draw(raw, in: paper)
                context.restoreGState()
            }
            context.saveGState()
            context.clip(to: printable)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(printable)
            context.setAlpha(opacity)
            context.concatenate(transform)
            context.draw(raw, in: paper)
            context.restoreGState()

            context.setLineWidth(2)
            context.setStrokeColor(gray: 0.55, alpha: 1)
            context.stroke(paper.insetBy(dx: 1, dy: 1))
            if showClipping {
                context.setStrokeColor(NSColor.systemOrange.cgColor)
                context.setLineDash(phase: 0, lengths: [6, 4])
                context.stroke(printable.insetBy(dx: 1, dy: 1))
            }
            return true
        }
    }
}
