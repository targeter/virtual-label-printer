import Foundation
import CoreGraphics

struct RenderedLabelPage {
    let document: CGPDFDocument
    let number: Int

    var page: CGPDFPage? { document.page(at: number) }
}

final class ZPLRenderer {
    func render(job: PrintJob, labelDimensions: String) async -> [[RenderedLabelPage]] {
        if job.labels.count > 1 {
            let combined = job.labels.map(\.zpl).joined(separator: "\n")
            let pages = await renderedPages(zpl: combined, labelDimensions: labelDimensions)
            if pages.count == job.labels.count {
                return pages.map { [$0] }
            }
        }

        // If a batch fails, a valid format can still produce its own preview.
        var formats: [[RenderedLabelPage]] = []
        for label in job.labels {
            formats.append(await renderedPages(zpl: label.zpl, labelDimensions: labelDimensions))
        }
        return formats
    }

    private func renderedPages(zpl: String, labelDimensions: String) async -> [RenderedLabelPage] {
        guard let document = try? await render(zpl: zpl, labelDimensions: labelDimensions) else { return [] }
        return (1...document.numberOfPages).map { RenderedLabelPage(document: document, number: $0) }
    }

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
