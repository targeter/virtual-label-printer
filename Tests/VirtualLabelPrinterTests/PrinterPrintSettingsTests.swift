import CoreGraphics
import Foundation
import XCTest
@testable import VirtualLabelPrinter

final class PrinterPrintSettingsTests: XCTestCase {
    func testEachFormatKeepsItsOwnSettingsAndQuantity() throws {
        var settings = PrinterPrintSettings()
        let job = PrintJob.interpret(
            "~SD15^XA^PR2^MD-4^PQ10^FDOne^FS^XZ^XA^PR6^FDTwo^FS^XZ",
            number: 42, settings: &settings
        )

        XCTAssertEqual(job.labels.map(\.quantity), [10, 1])
        XCTAssertEqual(job.labels.map { $0.settings.current(.speed).value }, [2, 6])
        XCTAssertEqual(job.labels.map { $0.settings.effectiveDarkness }, [11, 11])
        XCTAssertEqual(job.labels.map(\.zpl), ["^XA^FDOne^FS^XZ", "^XA^FDTwo^FS^XZ"])
        XCTAssertTrue(job.changes.contains("^PR6 · Print Speed 2 ips → 6 ips"))
        XCTAssertFalse(job.summary.contains { $0.contains("Print Speed") })

        _ = PrintJob.interpret("^XA^MD2^POI^XZ", number: 43, settings: &settings)
        XCTAssertEqual(settings.effectiveDarkness, 17)
        XCTAssertEqual(job.labels[0].settings.effectiveDarkness, 11)
        XCTAssertEqual(job.labels[1].settings.current(.orientation).value, 0)
    }

    func testSaveRecallPowerCycleAndClearUseDifferentValues() throws {
        var settings = PrinterPrintSettings()
        settings.setDefault(3, for: .speed)
        let savedJob = PrintJob.interpret("^XA^PR4^POI^JUS^PR5^XZ", number: 40, settings: &settings)
        XCTAssertTrue(savedJob.labels.isEmpty)
        XCTAssertEqual(settings.stored.saved[.speed]?.value, 4)
        XCTAssertNil(settings.stored.saved[.orientation])
        XCTAssertEqual(settings.current(.speed).value, 5)

        _ = PrintJob.interpret("^XA^JUR^XZ", number: 41, settings: &settings)
        XCTAssertEqual(settings.current(.speed).value, 4)
        XCTAssertEqual(settings.current(.speed).source?.job, 40)
        XCTAssertEqual(settings.current(.orientation).value, 1)

        settings.restore()
        XCTAssertEqual(settings.current(.orientation).value, 0)
        XCTAssertEqual(settings.current(.speed).value, 4)

        settings.clearSaved()
        XCTAssertEqual(settings.current(.speed).value, 3)
        XCTAssertTrue(settings.stored.saved.isEmpty)
    }

    func testInvalidRateAndLimitedWidthAreReported() {
        var settings = PrinterPrintSettings()
        let job = PrintJob.interpret("^XA^PR8^PW1000^FDLabel^FS^XZ", number: 1, settings: &settings)

        XCTAssertEqual(settings.current(.speed).value, 6)
        XCTAssertEqual(settings.current(.width).value, 832)
        XCTAssertTrue(job.changes[0].contains("ignored"))
        XCTAssertTrue(job.changes[1].contains("Limited"))
    }

    func testClippingPreviewOnlyAppearsWhenInkFallsOutsideThePrintArea() throws {
        let pdfData = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: pdfData as CFMutableData))
        var bounds = CGRect(x: 0, y: 0, width: 144, height: 72)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 60, y: 8, width: 20, height: 12))
        context.endPDFPage()
        context.closePDF()
        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        let page = try XCTUnwrap(document.page(at: 1))

        var settings = PrinterPrintSettings()
        settings.setDefault(300, for: .width)
        let fitting = try XCTUnwrap(LabelArtwork(page: page, settings: settings, passthrough: false))
        XCTAssertNil(fitting.image(showClipping: true))

        settings.setDefault(180, for: .width)
        let clipped = try XCTUnwrap(LabelArtwork(page: page, settings: settings, passthrough: false))
        XCTAssertNotNil(clipped.image(showClipping: true))

        settings.setDefault(400, for: .width)
        settings.setDefault(10, for: .top)
        let fittingVertically = try XCTUnwrap(LabelArtwork(page: page, settings: settings, passthrough: false))
        XCTAssertNil(fittingVertically.image(showClipping: true))

        settings.setDefault(40, for: .top)
        let clippedVertically = try XCTUnwrap(LabelArtwork(page: page, settings: settings, passthrough: false))
        XCTAssertNotNil(clippedVertically.image(showClipping: true))
    }

    func testSavedSettingsAndProvenanceSurviveSpoolRecreationPerPrinter() throws {
        let suite = "PrinterPrintSettingsTests-\(UUID())"
        let storage = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let first = ServerPrinter(id: UUID(), name: "One", labelDimensions: "3.94x1.97")
        let second = ServerPrinter(id: UUID(), name: "Two", labelDimensions: "3.94x1.97")
        let spool = PrinterSpool(storage: storage) { _, _ in }
        spool.configure(printers: [first, second])
        spool.setPrintDefault(4, for: .speed, printer: first.id)
        XCTAssertTrue(spool.write("~SD15^XA^PR2^JUS^PR3^XZ", to: first))
        XCTAssertEqual(spool.printSettings(for: first.id).current(.speed).value, 3)
        XCTAssertEqual(spool.printSettings(for: second.id).current(.speed).value, 6)

        let restarted = PrinterSpool(storage: storage) { _, _ in }
        restarted.configure(printers: [first, second])
        let firstSettings = restarted.printSettings(for: first.id)
        XCTAssertEqual(firstSettings.defaultValue(.speed), 4)
        XCTAssertEqual(firstSettings.current(.speed).value, 2)
        XCTAssertEqual(firstSettings.current(.darkness).value, 15)
        XCTAssertEqual(firstSettings.stored.saved[.speed]?.source?.command, "^JUS")
        XCTAssertEqual(firstSettings.stored.saved[.speed]?.source?.job, 1)
        XCTAssertTrue(restarted.printSettings(for: second.id).stored.saved.isEmpty)
    }
}
