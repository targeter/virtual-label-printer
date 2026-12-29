import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let resourcesDir = root.appendingPathComponent("App/Resources", isDirectory: true)
let iconsetDir = resourcesDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let outputIcns = resourcesDir.appendingPathComponent("AppIcon.icns")

try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

struct IconSpec {
    let fileName: String
    let pixels: Int
    let icnsType: String
}

let specs: [IconSpec] = [
    .init(fileName: "icon_16x16.png", pixels: 16, icnsType: "icp4"),
    .init(fileName: "icon_16x16@2x.png", pixels: 32, icnsType: "ic11"),
    .init(fileName: "icon_32x32.png", pixels: 32, icnsType: "icp5"),
    .init(fileName: "icon_32x32@2x.png", pixels: 64, icnsType: "ic12"),
    .init(fileName: "icon_128x128.png", pixels: 128, icnsType: "ic07"),
    .init(fileName: "icon_128x128@2x.png", pixels: 256, icnsType: "ic13"),
    .init(fileName: "icon_256x256.png", pixels: 256, icnsType: "ic08"),
    .init(fileName: "icon_256x256@2x.png", pixels: 512, icnsType: "ic14"),
    .init(fileName: "icon_512x512.png", pixels: 512, icnsType: "ic09"),
    .init(fileName: "icon_512x512@2x.png", pixels: 1024, icnsType: "ic10")
]

let sourceURL = resourcesDir.appendingPathComponent("source-icon.png")
guard let source = NSBitmapImageRep(data: try Data(contentsOf: sourceURL))?.cgImage,
      source.width == 1024, source.height == 1024 else {
    fatalError("Expected a 1024 × 1024 source-icon.png")
}

func icnsChunk(type: String, payload: Data) -> Data {
    // Each ICNS chunk starts with a four-character type and its total byte count.
    var size = UInt32(payload.count + 8).bigEndian
    var chunk = Data(type.utf8)
    withUnsafeBytes(of: &size) { chunk.append(contentsOf: $0) }
    chunk.append(payload)
    return chunk
}

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
var representations = Data()
for spec in specs {
    let size = spec.pixels
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed creating bitmap for \(spec.fileName)")
    }

    // Keep the source artwork's transparent margins at every icon size.
    context.interpolationQuality = .high
    context.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let image = context.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        fatalError("Failed encoding \(spec.fileName)")
    }
    let url = iconsetDir.appendingPathComponent(spec.fileName)
    try data.write(to: url)
    representations.append(icnsChunk(type: spec.icnsType, payload: data))
}

try icnsChunk(type: "icns", payload: representations).write(to: outputIcns, options: .atomic)
