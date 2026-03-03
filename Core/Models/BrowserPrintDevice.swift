import Foundation

struct BrowserPrintDevice: Codable {
    let name: String
    let uid: String
    let connection: String
    let deviceType: String
    let provider: String
    let manufacturer: String
    let version: Int

    static func zebra(port: UInt16, printer: ServerPrinter) -> BrowserPrintDevice {
        BrowserPrintDevice(
            name: printer.name,
            uid: "\(printer.id.uuidString)@localhost:\(port)",
            connection: "network",
            deviceType: "printer",
            provider: "com.zebra.ds.webdriver.desktop.provider.DefaultDeviceProvider",
            manufacturer: "Zebra Technologies",
            version: 5
        )
    }
}
