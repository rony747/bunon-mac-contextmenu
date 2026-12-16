import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ConversionError: LocalizedError {
    case unreadableImage(String)
    case unsupportedFormat(String)
    case encoderMissing(String)
    case writeFailed(String)
    case ffmpegMissing
    case ffmpegFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unreadableImage(let name):
            return "\(name) could not be read as an image."
        case .unsupportedFormat(let format):
            return "\(format) is not supported by this Mac."
        case .encoderMissing(let tool):
            return "\(tool) is required for this format. Install it with brew install \(tool)."
        case .writeFailed(let message):
            return message
        case .ffmpegMissing:
            return "ffmpeg was not found. Install it with brew install ffmpeg, then try again."
        case .ffmpegFailed(let message):
            return message
        case .cancelled:
            return "The conversion was cancelled."
        }
    }
}

enum ImageConverter {
    static func convert(source: URL, to destination: URL, format: ImageFormat, options: ImageOptions) throws {
        if format == .webp {
            try convertToWebP(source: source, destination: destination, options: options)
            return
        }

        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = loadImage(from: imageSource, url: source) else {
            // SVG and a few exotic formats are not readable by ImageIO.
            if let rasterized = rasterizeWithSips(source: source) {
                defer { try? FileManager.default.removeItem(at: rasterized) }
                guard let fallbackSource = CGImageSourceCreateWithURL(rasterized as CFURL, nil),
                      let fallbackImage = loadImage(from: fallbackSource, url: rasterized) else {
                    throw ConversionError.unreadableImage(source.lastPathComponent)
                }
                try write(image: fallbackImage, destination: destination, format: format, options: options)
                return
            }
            throw ConversionError.unreadableImage(source.lastPathComponent)
        }

        try write(image: image, destination: destination, format: format, options: options)
    }

    // MARK: - Decoding and geometry

    private static func loadImage(from source: CGImageSource, url: URL) -> CGImage? {
        guard CGImageSourceGetCount(source) > 0 else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        var width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0

        // Vector sources (PDF) report no pixel size. Without a size hint
        // ImageIO returns a 1x1 thumbnail, so rasterize at 200 dpi instead.
        if width <= 1 || height <= 1, let document = CGPDFDocument(url as CFURL),
           let page = document.page(at: 1) {
            let box = page.getBoxRect(.mediaBox)
            let dpi = 200.0 / 72.0
            width = min(Int((box.width * dpi).rounded()), 12000)
            height = min(Int((box.height * dpi).rounded()), 12000)
        }

        let maxPixelSize = max(width, height, 1)

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
            return image
        }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func targetSize(for image: CGImage, options: ImageOptions) -> CGSize {
        var width = CGFloat(image.width)
        var height = CGFloat(image.height)

        let scale = max(0.01, min(options.scale, 10.0))
        width *= CGFloat(scale)
        height *= CGFloat(scale)

        if options.maximumSize > 0 {
            let maximum = CGFloat(options.maximumSize)
            let longest = max(width, height)
            if longest > maximum {
                let ratio = maximum / longest
                width *= ratio
                height *= ratio
            }
        }

        if options.clampPowerOfTwo {
            width = CGFloat(max(2, nearestPowerOfTwo(Int(width.rounded()))))
            height = CGFloat(max(2, nearestPowerOfTwo(Int(height.rounded()))))
        }

        let rotation = normalizedRotation(options.rotation)
        if rotation == 90 || rotation == 270 {
            swap(&width, &height)
        }
        return CGSize(width: max(1, width.rounded()), height: max(1, height.rounded()))
    }

    private static func render(image: CGImage, options: ImageOptions, opaque: Bool) throws -> CGImage {
        let size = targetSize(for: image, options: options)
        let width = Int(size.width)
        let height = Int(size.height)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ConversionError.writeFailed("Could not create an image canvas for \(width)x\(height).")
        }

        context.interpolationQuality = .high
        if opaque {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }

        let rotation = normalizedRotation(options.rotation)
        let imageWidth = CGFloat(image.width)
        let imageHeight = CGFloat(image.height)

        // Uniform scale that maps the source into the (possibly rotated) canvas.
        let scale: CGFloat
        if rotation == 90 || rotation == 270 {
            scale = min(CGFloat(height) / imageWidth, CGFloat(width) / imageHeight)
        } else {
            scale = min(CGFloat(width) / imageWidth, CGFloat(height) / imageHeight)
        }
        let scaledWidth = imageWidth * scale
        let scaledHeight = imageHeight * scale

        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        if rotation != 0 {
            context.rotate(by: CGFloat(rotation) * .pi / 180)
        }
        context.draw(image, in: CGRect(
            x: -scaledWidth / 2,
            y: -scaledHeight / 2,
            width: scaledWidth,
            height: scaledHeight
        ))

        guard let rendered = context.makeImage() else {
            throw ConversionError.writeFailed("Could not render the converted image.")
        }
        return rendered
    }

    private static func write(image: CGImage, destination: URL, format: ImageFormat, options: ImageOptions) throws {
        let rendered = try render(image: image, options: options, opaque: format == .jpeg)

        if format == .pdf {
            try writePDF(image: rendered, destination: destination)
            return
        }

        if format == .ico {
            try writeICO(image: rendered, destination: destination)
            return
        }

        guard let destinationRef = CGImageDestinationCreateWithURL(destination as CFURL, format.uti as CFString, 1, nil) else {
            throw ConversionError.unsupportedFormat(format.displayName)
        }

        var properties: [CFString: Any] = [:]
        if format.supportsQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = Double(max(0, min(options.quality, 100))) / 100.0
        }

        CGImageDestinationAddImage(destinationRef, rendered, properties as CFDictionary)
        guard CGImageDestinationFinalize(destinationRef) else {
            throw ConversionError.writeFailed("Could not write \(destination.lastPathComponent).")
        }
    }

    private static func writePDF(image: CGImage, destination: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let consumer = CGDataConsumer(url: destination as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ConversionError.writeFailed("Could not create \(destination.lastPathComponent).")
        }
        context.beginPDFPage(nil)
        context.draw(image, in: mediaBox)
        context.endPDFPage()
        context.closePDF()
    }

    private static func writeICO(image: CGImage, destination: URL) throws {
        let side = 256
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ConversionError.writeFailed("Could not render the icon.")
        }
        context.interpolationQuality = .high
        let scale = min(CGFloat(side) / CGFloat(image.width), CGFloat(side) / CGFloat(image.height))
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        context.draw(image, in: CGRect(
            x: (CGFloat(side) - width) / 2,
            y: (CGFloat(side) - height) / 2,
            width: width,
            height: height
        ))
        guard let square = context.makeImage() else {
            throw ConversionError.writeFailed("Could not render the icon.")
        }

        let pngData = NSMutableData()
        guard let pngDestination = CGImageDestinationCreateWithData(pngData, "public.png" as CFString, 1, nil) else {
            throw ConversionError.writeFailed("Could not encode the icon.")
        }
        CGImageDestinationAddImage(pngDestination, square, nil)
        guard CGImageDestinationFinalize(pngDestination) else {
            throw ConversionError.writeFailed("Could not encode the icon.")
        }

        var data = Data()
        let payload = pngData as Data
        data.append(contentsOf: [0, 0, 1, 0, 1, 0])
        data.append(contentsOf: [0, 0, 0, 0, 1, 0, 32, 0])
        data.append(contentsOf: littleEndian32(UInt32(payload.count)))
        data.append(contentsOf: littleEndian32(22))
        data.append(payload)
        try data.write(to: destination, options: .atomic)
    }

    // MARK: - WebP

    private static func convertToWebP(source: URL, destination: URL, options: ImageOptions) throws {
        guard let cwebp = ToolLocator.locate("cwebp") else {
            throw ConversionError.encoderMissing("webp")
        }

        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunon-webp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let intermediate = temporaryDirectory.appendingPathComponent("source.png")
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = loadImage(from: imageSource, url: source) else {
            throw ConversionError.unreadableImage(source.lastPathComponent)
        }
        try write(image: image, destination: intermediate, format: .png, options: options)

        let process = Process()
        process.executableURL = cwebp
        process.arguments = [
            "-quiet",
            "-q", String(max(0, min(options.quality, 100))),
            "-mt",
            intermediate.path,
            "-o", destination.path
        ]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw ConversionError.writeFailed("cwebp failed: \(error.localizedDescription)")
        }
        if process.terminationStatus != 0 {
            let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw ConversionError.writeFailed("WebP encoding failed. \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    // MARK: - Fallbacks

    private static func rasterizeWithSips(source: URL) -> URL? {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunon-raster-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        process.arguments = ["-s", "format", "png", source.path, "--out", output.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }
        return process.terminationStatus == 0 ? output : nil
    }

    // MARK: - Helpers

    static func normalizedRotation(_ value: Int) -> Int {
        let normalized = ((value % 360) + 360) % 360
        return [0, 90, 180, 270].first { $0 == normalized } ?? 0
    }

    private static func nearestPowerOfTwo(_ value: Int) -> Int {
        guard value > 0 else { return 2 }
        var lower = 1
        while lower * 2 <= value { lower *= 2 }
        let upper = lower * 2
        return (value - lower) <= (upper - value) ? lower : upper
    }

    private static func littleEndian32(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }
}
