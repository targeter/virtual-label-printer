import Foundation

enum ServerEvent {
    case serverStarted(httpPort: UInt16, httpsPort: UInt16)
    case serverFailed(String)
    case request(method: String, path: String, bodyPreview: String)
    case labelPreview(zpl: String, imageData: Data, printerName: String)
}
