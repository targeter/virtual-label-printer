import XCTest
@testable import VirtualLabelPrinter

final class HTTPTypesTests: XCTestCase {
    func testParseExtractsHeadersAndBody() throws {
        let raw = "POST /write?printer=one HTTP/1.1\r\n" +
            "Host: 127.0.0.1\r\n" +
            "Content-Type: text/plain\r\n" +
            "Content-Length: 6\r\n" +
            "\r\n" +
            "^XA^XZ"

        let request = try XCTUnwrap(HTTPRequest.parse(data: Data(raw.utf8)))
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/write?printer=one")
        XCTAssertEqual(request.pathWithoutQuery, "/write")
        XCTAssertEqual(request.headers["Host"], "127.0.0.1")
        XCTAssertEqual(String(data: request.body, encoding: .utf8), "^XA^XZ")
    }

    func testCompletePayloadChecksContentLength() {
        let partial = Data("POST /write HTTP/1.1\r\nContent-Length: 8\r\n\r\n^XA".utf8)
        let complete = Data("POST /write HTTP/1.1\r\nContent-Length: 8\r\n\r\n^XA^XZ\r\n".utf8)

        XCTAssertFalse(HTTPRequest.isCompletePayload(partial))
        XCTAssertTrue(HTTPRequest.isCompletePayload(complete))
    }

    func testResponseSerializationIncludesStatusAndLength() {
        let response = HTTPResponse(
            statusCode: 200,
            body: "ok",
            additionalHeaders: ["Content-Type": "text/plain"]
        )
        let serialized = String(decoding: response.serializedData, as: UTF8.self)

        XCTAssertTrue(serialized.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(serialized.contains("Content-Length: 2\r\n"))
        XCTAssertTrue(serialized.contains("Content-Type: text/plain\r\n"))
        XCTAssertTrue(serialized.hasSuffix("\r\n\r\nok"))
    }
}
