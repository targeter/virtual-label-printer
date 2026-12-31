import Foundation
import AppKit

@MainActor
final class PreviewWindowManager: NSObject, NSWindowDelegate {
    private struct LabelItem {
        let id: UUID
        let zpl: String
        let image: NSImage
        let printerName: String
        let labelNumber: Int
        let labelCount: Int
        var payloadExpanded: Bool
    }

    private var items: [LabelItem] = []
    private var window: NSWindow?
    private var listStack: NSStackView?
    private var clearAllButton: NSButton?
    private let placementMargin: CGFloat = 16
    private let preferredContentSize = NSSize(width: 520, height: 760)
    private static let payloadExpandedDefaultsKey = "preview.payload.expanded"
    private var defaultPayloadExpanded = UserDefaults.standard.object(forKey: payloadExpandedDefaultsKey) == nil
        ? true
        : UserDefaults.standard.bool(forKey: payloadExpandedDefaultsKey)

    func show(zpl: String, document: CGPDFDocument, printerName: String) {
        let labelCount = document.numberOfPages
        let labels = (0..<labelCount).compactMap { index -> LabelItem? in
            let labelNumber = index + 1
            guard let image = labelImage(in: document, pageNumber: labelNumber) else { return nil }
            return LabelItem(
                id: UUID(), zpl: zpl, image: image, printerName: printerName,
                labelNumber: labelNumber, labelCount: labelCount, payloadExpanded: defaultPayloadExpanded
            )
        }
        guard !labels.isEmpty else { return }
        ensureWindow()

        items.append(contentsOf: labels)
        for label in labels {
            appendCard(for: label)
        }
        clearAllButton?.isHidden = false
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
            if let screen = activeScreen() {
                position(window: window, on: screen)
            }
            window.orderFrontRegardless()
        }
    }

    @objc
    private func removeLabel(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw) else { return }
        items.removeAll { $0.id == id }
        rebuildList()
        if items.isEmpty {
            window?.orderOut(nil)
        }
    }

    @objc
    private func clearAllLabels(_ sender: NSButton) {
        items.removeAll()
        rebuildList()
        window?.orderOut(nil)
    }

    @objc
    private func togglePayload(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue,
              let id = UUID(uuidString: raw),
              let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].payloadExpanded.toggle()
        defaultPayloadExpanded = items[idx].payloadExpanded
        UserDefaults.standard.set(defaultPayloadExpanded, forKey: Self.payloadExpandedDefaultsKey)
        rebuildList()
    }

    private func ensureWindow() {
        guard window == nil else { return }

        let root = NSVisualEffectView()
        root.blendingMode = .behindWindow
        root.material = .sidebar
        root.state = .active
        root.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "Label Notifications")
        title.font = NSFont.systemFont(ofSize: 15, weight: .semibold)

        let clearAll = NSButton(title: "Clear All", target: self, action: #selector(clearAllLabels(_:)))
        clearAll.bezelStyle = .rounded
        clearAll.isHidden = true
        clearAllButton = clearAll

        let header = NSStackView(views: [title, clearAll])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .equalSpacing
        header.translatesAutoresizingMaskIntoConstraints = false

        let cardsStack = NSStackView()
        cardsStack.orientation = .vertical
        cardsStack.alignment = .leading
        cardsStack.spacing = 10
        cardsStack.translatesAutoresizingMaskIntoConstraints = false
        listStack = cardsStack

        let stackContainer = NSView()
        stackContainer.translatesAutoresizingMaskIntoConstraints = false
        stackContainer.addSubview(cardsStack)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = stackContainer

        root.addSubview(header)
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            cardsStack.topAnchor.constraint(equalTo: stackContainer.topAnchor),
            cardsStack.leadingAnchor.constraint(equalTo: stackContainer.leadingAnchor),
            cardsStack.trailingAnchor.constraint(equalTo: stackContainer.trailingAnchor),
            cardsStack.bottomAnchor.constraint(equalTo: stackContainer.bottomAnchor),
            cardsStack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),

            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: preferredContentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Label Previews"
        window.isReleasedWhenClosed = false
        window.contentView = root
        window.delegate = self
        self.window = window
        rebuildList()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        listStack = nil
        clearAllButton = nil
    }

    private func rebuildList() {
        guard let listStack else { return }

        for view in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for item in items {
            appendCard(for: item)
        }

        clearAllButton?.isHidden = items.isEmpty
    }

    private func appendCard(for item: LabelItem) {
        guard let listStack else { return }
        let card = makeCard(for: item)
        listStack.addArrangedSubview(card)
        card.widthAnchor.constraint(lessThanOrEqualTo: listStack.widthAnchor).isActive = true
    }

    private func makeCard(for item: LabelItem) -> NSView {
        let card = NSVisualEffectView()
        card.material = .menu
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.translatesAutoresizingMaskIntoConstraints = false

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false

        let titleText = item.labelCount > 1
            ? "\(item.printerName) · Label \(item.labelNumber) of \(item.labelCount)"
            : item.printerName
        let title = NSTextField(labelWithString: titleText)
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)

        let closeImage = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Remove label")?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold)) ?? NSImage()
        let close = NSButton(image: closeImage, target: self, action: #selector(removeLabel(_:)))
        close.bezelStyle = .circular
        close.isBordered = true
        close.imagePosition = .imageOnly
        close.contentTintColor = NSColor.secondaryLabelColor
        close.controlSize = .regular
        close.setButtonType(.momentaryPushIn)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
        NSLayoutConstraint.activate([
            close.widthAnchor.constraint(equalToConstant: 20),
            close.heightAnchor.constraint(equalToConstant: 20)
        ])

        let header = NSStackView(views: [title, close])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.distribution = .equalSpacing
        content.addArrangedSubview(header)

        let imageView = NSImageView()
        imageView.image = item.image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.white.cgColor
        imageView.layer?.borderColor = NSColor.separatorColor.cgColor
        imageView.layer?.borderWidth = 1
        imageView.translatesAutoresizingMaskIntoConstraints = false
        let fitted = fittedImageSize(item.image.size)
        let imageWidth = imageView.widthAnchor.constraint(equalToConstant: fitted.width)
        imageWidth.priority = .defaultHigh
        content.addArrangedSubview(imageView)
        NSLayoutConstraint.activate([
            imageWidth,
            imageView.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor),
            imageView.heightAnchor.constraint(equalToConstant: fitted.height)
        ])

        let toggle = NSButton(
            title: item.payloadExpanded ? "Hide ZPL payload" : "Show ZPL payload",
            target: self,
            action: #selector(togglePayload(_:))
        )
        toggle.bezelStyle = .rounded
        toggle.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
        content.addArrangedSubview(toggle)

        if item.payloadExpanded {
            let payloadScroll = NSTextView.scrollableTextView()
            payloadScroll.translatesAutoresizingMaskIntoConstraints = false
            if let payload = payloadScroll.documentView as? NSTextView {
                payload.isEditable = false
                payload.isSelectable = true
                payload.isRichText = false
                payload.textContainerInset = NSSize(width: 4, height: 6)
                payload.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
                payload.textColor = .textColor
                payload.string = item.zpl
            }
            content.addArrangedSubview(payloadScroll)
            NSLayoutConstraint.activate([
                payloadScroll.widthAnchor.constraint(equalTo: content.widthAnchor),
                payloadScroll.heightAnchor.constraint(equalToConstant: 105)
            ])
        }

        card.addSubview(content)
        let cardWidth = card.widthAnchor.constraint(equalToConstant: 458)
        cardWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            cardWidth
        ])
        return card
    }

    private func labelImage(in document: CGPDFDocument, pageNumber: Int) -> NSImage? {
        guard let page = document.page(at: pageNumber) else { return nil }
        let bounds = page.getBoxRect(.mediaBox)
        guard !bounds.isEmpty else { return nil }
        // Keep the preview sizing based on the simulated printer's 8 dots/mm.
        let dotsPerPoint = 8 * 25.4 / 72
        let pageSize = abs(page.rotationAngle) % 180 == 90
            ? NSSize(width: bounds.height * dotsPerPoint, height: bounds.width * dotsPerPoint)
            : NSSize(width: bounds.width * dotsPerPoint, height: bounds.height * dotsPerPoint)

        return NSImage(size: pageSize, flipped: false) { rect in
            guard let page = document.page(at: pageNumber),
                  let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.concatenate(page.getDrawingTransform(.mediaBox, rect: rect, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            context.restoreGState()
            return true
        }
    }

    private func fittedImageSize(_ source: NSSize) -> NSSize {
        let safeWidth = max(1, source.width)
        let safeHeight = max(1, source.height)
        let widthScale = 430 / safeWidth
        let heightScale = 260 / safeHeight
        let scale = min(1, widthScale, heightScale)
        let width = max(180, floor(safeWidth * scale))
        let height = max(120, floor(safeHeight * scale))
        return NSSize(width: width, height: height)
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
