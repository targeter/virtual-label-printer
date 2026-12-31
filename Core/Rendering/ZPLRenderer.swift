import Foundation
import CoreGraphics

final class ZPLRenderer {
    func render(zpl: String, labelDimensions: String) async throws -> CGPDFDocument {
        guard let url = URL(string: "https://api.labelary.com/v1/printers/8dpmm/labels/\(labelDimensions)/") else {
            throw RendererError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data(zpl.utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/pdf", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw RendererError.remoteError
        }

        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              document.numberOfPages > 0 else {
            throw RendererError.invalidDocument
        }
        return document
    }
}

enum RendererError: Error {
    case invalidURL
    case remoteError
    case invalidDocument
}
