import Foundation

struct ServerPrinter {
    let id: UUID
    let name: String
    let labelDimensions: String

    var labelLengthDots: Int {
        let height = labelDimensions.split(separator: "x").last.flatMap { Double($0) } ?? 1.97
        return Int((height * 25.4).rounded()) * 8
    }
}
