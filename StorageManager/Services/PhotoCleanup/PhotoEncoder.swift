import Foundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Makes a smaller HEIC copy of a photo and checks it. Date, place and camera details are kept in the file,
/// and so is the HDR gain map.
nonisolated enum PhotoEncoder {
    enum Failure: LocalizedError {
        case unreadable
        case encodingFailed
        case checkFailed

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "Couldn't read the original photo.")
            case .encodingFailed: String(localized: "Couldn't make a smaller copy.")
            case .checkFailed: String(localized: "The smaller copy didn't pass the check, so the original was kept.")
            }
        }
    }

    /// Writes the copy to `destination` and returns its size.
    @concurrent static func encode(_ data: Data, preset: PhotoShrinkPreset, to destination: URL) async throws -> Int64 {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = pixelSize(of: source) else { throw Failure.unreadable }
        let maxSide = preset.maxSide(width: size.width, height: size.height)
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        if type?.conforms(to: .rawImage) == true {
            try encodeRAW(data, source: source, preset: preset, maxSide: maxSide, to: destination)
        } else {
            guard let output = CGImageDestinationCreateWithURL(destination as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
                throw Failure.encodingFailed
            }
            var options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: preset.quality,
                kCGImageDestinationPreserveGainMap: true,
            ]
            if let maxSide { options[kCGImageDestinationImageMaxPixelSize] = maxSide }
            CGImageDestinationAddImageFromSource(output, source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
            guard CGImageDestinationFinalize(output) else { throw Failure.encodingFailed }
        }
        try check(destination, expected: size, maxSide: maxSide)
        return try FileHasher.fileSize(of: destination)
    }

    /// RAW is developed first, then saved with 10 bits per color.
    private static func encodeRAW(_ data: Data, source: CGImageSource, preset: PhotoShrinkPreset, maxSide: Int?, to destination: URL) throws {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: CGImageSourceGetType(source) as String?),
              var image = filter.outputImage else { throw Failure.unreadable }
        if let maxSide {
            let scale = Double(maxSide) / Double(max(image.extent.width, image.extent.height))
            if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        }
        if var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] {
            // The developed picture is already upright.
            properties[kCGImagePropertyOrientation as String] = 1
            image = image.settingProperties(properties)
        }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) else { throw Failure.encodingFailed }
        do {
            try CIContext().writeHEIF10Representation(of: image, to: destination, colorSpace: colorSpace,
                                                      options: [quality: preset.quality])
        } catch {
            throw Failure.encodingFailed
        }
    }

    /// The copy has to open, decode, and have the shape of the original (to 2%, for RAW's trimmed edges) at
    /// the size asked for.
    static func check(_ url: URL, expected: (width: Int, height: Int), maxSide: Int?) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let size = pixelSize(of: source),
              CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256,
              ] as CFDictionary) != nil else { throw Failure.checkFailed }
        let wantedSide = Double(maxSide ?? max(expected.width, expected.height))
        let side = Double(max(size.width, size.height))
        let wantedShape = Double(max(expected.width, expected.height)) / Double(max(1, min(expected.width, expected.height)))
        let shape = side / Double(max(1, min(size.width, size.height)))
        guard abs(side - wantedSide) <= wantedSide * 0.02, abs(shape - wantedShape) <= wantedShape * 0.02 else {
            throw Failure.checkFailed
        }
    }

    static func pixelSize(of source: CGImageSource) -> (width: Int, height: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, width > 0, height > 0 else { return nil }
        return (width, height)
    }
}
