// Renders the app icons drawn in Sources/SessionHistoryUI/Icons/AppIconArtwork.swift.
// Compiled together with that file by scripts/render_icons.sh; not part of the app.
//
// Usage: render_icons <icns-path> <preview-dir>
//   <icns-path>                    the bundled icon (AppIconStyle.bundled) with every macOS size
//   <preview-dir>/icon-<style>.png  256 px previews of all icons, for the README
//
// The .icns container is written directly (a header plus one PNG per size), so no
// external tool such as iconutil is needed.
import AppKit
import ImageIO
import UniformTypeIdentifiers

@main
struct IconRenderer {
    /// ICNS entry types that hold PNG data, with their pixel sizes.
    static let icnsEntries: [(type: String, pixels: Int)] = [
        ("icp4", 16), ("ic11", 32), ("icp5", 32), ("ic12", 64), ("ic07", 128), ("ic13", 256),
        ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024),
    ]

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 3 else {
            FileHandle.standardError.write(Data("usage: render_icons <icns-path> <preview-dir>\n".utf8))
            exit(2)
        }
        let icnsURL = URL(fileURLWithPath: arguments[1])
        let previewRoot = URL(fileURLWithPath: arguments[2], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: previewRoot, withIntermediateDirectories: true)
            for style in AppIconStyle.allCases {
                try png(style, pixels: 256).write(to: previewRoot.appendingPathComponent("icon-\(style.rawValue).png"))
            }
            try icns(AppIconStyle.bundled).write(to: icnsURL)
            print("wrote \(icnsURL.lastPathComponent) (\(AppIconStyle.bundled.rawValue)) and \(AppIconStyle.allCases.count) previews")
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
    }

    /// ICNS layout: "icns" + total length, then per entry its 4-letter type + length + PNG bytes.
    /// Lengths are big-endian and include their own 8-byte headers.
    static func icns(_ style: AppIconStyle) throws -> Data {
        var body = Data()
        for entry in icnsEntries {
            let image = try png(style, pixels: entry.pixels)
            body.append(Data(entry.type.utf8))
            body.append(bigEndian(UInt32(image.count + 8)))
            body.append(image)
        }
        var file = Data("icns".utf8)
        file.append(bigEndian(UInt32(body.count + 8)))
        file.append(body)
        return file
    }

    static func bigEndian(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    static func png(_ style: AppIconStyle, pixels: Int) throws -> Data {
        let data = NSMutableData()
        guard let image = style.bitmap(pixels: pixels),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }
}
