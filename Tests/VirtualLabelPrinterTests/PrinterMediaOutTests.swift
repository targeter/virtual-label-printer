import Foundation
import XCTest
@testable import VirtualLabelPrinter

final class PrinterMediaOutTests: XCTestCase {
    private let httpPort: UInt16 = 9100
    private let httpsPort: UInt16 = 9101

    func testPaperOutTimesOutAndStillAppearsInDiscovery() throws {
        let first = printer("Printer 1", dimensions: "3.94x1.97")
        let second = printer("Printer 2", dimensions: "3.94x5.91")
        let spool = PrinterSpool { _, _ in }
        let controller = controller(printers: [first, second], spool: spool)

        XCTAssertEqual(spool.apply(.simulatePaperOut, to: second.id), .paperOut)
        for port in [httpPort, httpsPort] {
            let discovery = try request("GET", "/available", port: port, controller: controller)
            XCTAssertTrue(discovery.body.contains(uid(for: second, port: port)))
            XCTAssertEqual(try hostStatus(first, port: port, controller: controller), ["0", "0", "0400", "000"])
            let acknowledgment = try write("~HS\r\n", to: second, port: port, controller: controller)
            XCTAssertEqual(acknowledgment.statusCode, 200)
            XCTAssertEqual(acknowledgment.body, "{}")
            XCTAssertEqual(acknowledgment.additionalHeaders["Content-Type"], "text/html")

            let started = ProcessInfo.processInfo.systemUptime
            let response = try read(from: second, port: port, controller: controller)
            XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - started, 0.45)
            XCTAssertEqual(response.statusCode, 200)
            XCTAssertEqual(response.body, "")
            XCTAssertEqual(response.additionalHeaders["Content-Type"], "text/html")
        }

        // Buffered status stays with the addressed device and is consumed once.
        XCTAssertEqual(spool.apply(.refill, to: second.id), .waitingForFeed)
        _ = try write("~HS\r\n", to: second, port: httpsPort, controller: controller)
        XCTAssertEqual(try read(from: first, port: httpsPort, controller: controller).body, "")
        XCTAssertFalse(try read(from: second, port: httpsPort, controller: controller).body.isEmpty)
        XCTAssertEqual(try read(from: second, port: httpsPort, controller: controller).body, "")
    }

    func testRefillAndFeedPrintEachAcceptedJobOnceInOrder() async throws {
        let ready = printer("Printer 1", dimensions: "3.94x1.97")
        let stalled = printer("Printer 2", dimensions: "3.94x8.27")
        let output = Output()
        let otherPrinterPrinted = expectation(description: "The ready printer prints during the fault")
        let waitingJobsPrinted = expectation(description: "The retained jobs and the next job print in order")
        waitingJobsPrinted.expectedFulfillmentCount = 4
        waitingJobsPrinted.assertForOverFulfill = true

        let spool = PrinterSpool { printer, zpl in
            await output.append("\(printer.name): \(zpl)")
            if printer.id == ready.id {
                otherPrinterPrinted.fulfill()
            } else {
                waitingJobsPrinted.fulfill()
            }
        }
        let controller = controller(printers: [ready, stalled], spool: spool)
        let one = "^XA^FDOne^FS^XZ"
        let two = "^XA^FDTwo^FS^XZ"
        let three = "^XA^FDThree^FS^XZ"

        XCTAssertEqual(spool.apply(.simulatePaperOut, to: stalled.id), .paperOut)
        let acknowledgment = try write(one, to: stalled, port: httpsPort, controller: controller)
        XCTAssertEqual(acknowledgment.statusCode, 200)
        XCTAssertEqual(acknowledgment.body, "{}")
        _ = try write(one, to: stalled, port: httpsPort, controller: controller)
        _ = try write(two, to: stalled, port: httpsPort, controller: controller)
        _ = try write(one, to: ready, port: httpsPort, controller: controller)
        await fulfillment(of: [otherPrinterPrinted], timeout: 2)
        let duringFault = await output.entries
        XCTAssertEqual(duringFault, ["Printer 1: \(one)"])
        XCTAssertEqual(spool.apply(.feed, to: stalled.id), .paperOut)
        XCTAssertEqual(spool.apply(.refill, to: stalled.id), .waitingForFeed)

        // Reconfiguring the listeners must not reset media or discard accepted jobs.
        spool.configure(printers: [ready, stalled])
        XCTAssertEqual(try hostStatus(stalled, port: httpsPort, controller: controller), ["0", "1", "1680", "003"])
        let afterRefill = await output.entries
        XCTAssertEqual(afterRefill, duringFault)

        XCTAssertEqual(spool.apply(.feed, to: stalled.id), .ready)
        XCTAssertEqual(spool.apply(.feed, to: stalled.id), .ready)
        _ = try write(three, to: stalled, port: httpsPort, controller: controller)
        await fulfillment(of: [waitingJobsPrinted], timeout: 2)
        let afterFeed = await output.entries
        XCTAssertEqual(afterFeed, [
            "Printer 1: \(one)", "Printer 2: \(one)", "Printer 2: \(one)",
            "Printer 2: \(two)", "Printer 2: \(three)"
        ])
        XCTAssertEqual(try hostStatus(stalled, port: httpsPort, controller: controller), ["0", "0", "1680", "000"])
    }

    private actor Output {
        private(set) var entries: [String] = []

        func append(_ value: String) {
            entries.append(value)
        }
    }

    private func printer(_ name: String, dimensions: String) -> ServerPrinter {
        ServerPrinter(id: UUID(), name: name, labelDimensions: dimensions)
    }

    private func controller(printers: [ServerPrinter], spool: PrinterSpool) -> ServerController {
        spool.configure(printers: printers)
        return ServerController(httpPort: httpPort, httpsPort: httpsPort, printers: printers, printerSpool: spool) { _ in }
    }

    private func uid(for printer: ServerPrinter, port: UInt16) -> String {
        BrowserPrintDevice.zebra(port: port, printer: printer).uid
    }

    private func hostStatus(_ printer: ServerPrinter, port: UInt16, controller: ServerController) throws -> [String] {
        XCTAssertEqual(try write("~HS\r\n", to: printer, port: port, controller: controller).statusCode, 200)
        let response = try read(from: printer, port: port, controller: controller)
        let lines = response.body.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines.prefix(3).allSatisfy { $0.hasPrefix("\u{02}") && $0.hasSuffix("\u{03}") })
        return Array(try XCTUnwrap(lines.first).components(separatedBy: ",").dropFirst().prefix(4))
    }

    private func write(_ data: String, to printer: ServerPrinter, port: UInt16, controller: ServerController) throws -> HTTPResponse {
        let body: [String: Any] = ["device": ["uid": uid(for: printer, port: port)], "data": data]
        return try request("POST", "/write", body: body, port: port, controller: controller)
    }

    private func read(from printer: ServerPrinter, port: UInt16, controller: ServerController) throws -> HTTPResponse {
        let body = ["device": ["uid": uid(for: printer, port: port)]]
        return try request("POST", "/read", body: body, port: port, controller: controller)
    }

    private func request(
        _ method: String, _ path: String, body: [String: Any]? = nil,
        port: UInt16, controller: ServerController
    ) throws -> HTTPResponse {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        let headers = "\(method) \(path) HTTP/1.1\r\nContent-Type: text/plain;charset=UTF-8\r\nContent-Length: \(payload.count)\r\n\r\n"
        return controller.route(request: HTTPRequest.parse(data: Data(headers.utf8) + payload), localPort: port)
    }
}
