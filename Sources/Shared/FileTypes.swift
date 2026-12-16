import Foundation
import UniformTypeIdentifiers

// MARK: - Image formats

enum ImageFormat: String, Codable, CaseIterable, Identifiable {
    case jpeg, png, webp, heic, avif, tiff, bmp, gif, ico, pdf

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .webp: return "WebP"
        case .heic: return "HEIC"
        case .avif: return "AVIF"
        case .tiff: return "TIFF"
        case .bmp: return "BMP"
        case .gif: return "GIF"
        case .ico: return "ICO"
        case .pdf: return "PDF"
        }
    }

    var fileExtension: String { rawValue == "jpeg" ? "jpg" : rawValue }

    var uti: String {
        switch self {
        case .jpeg: return "public.jpeg"
        case .png: return "public.png"
        case .webp: return "org.webmproject.webp"
        case .heic: return "public.heic"
        case .avif: return "public.avif"
        case .tiff: return "public.tiff"
        case .bmp: return "com.microsoft.bmp"
        case .gif: return "com.compuserve.gif"
        case .ico: return "com.microsoft.ico"
        case .pdf: return "com.adobe.pdf"
        }
    }

    var supportsQuality: Bool {
        switch self {
        case .jpeg, .webp, .heic, .avif: return true
        default: return false
        }
    }

    /// Re-encoding into the same format is useful for resizing or compression,
    /// except for formats where it would silently change the meaning of the
    /// file (animation is lost for GIF, a PDF is rasterized, ICO is forced to
    /// 256 px).
    var supportsSameFormatReencode: Bool {
        switch self {
        case .jpeg, .png, .webp, .heic, .avif, .tiff, .bmp: return true
        case .gif, .ico, .pdf: return false
        }
    }

    /// Targets worth putting at the top when a selection is already this format.
    var recommendedConversions: [ImageFormat] {
        switch self {
        case .jpeg, .webp, .heic, .avif, .tiff, .bmp, .gif, .ico:
            return [.png, .webp].filter { $0 != self }
        case .png:
            return [.jpeg, .webp]
        case .pdf:
            return [.png, .jpeg]
        }
    }

    var systemSymbol: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .gif: return "rectangle.stack"
        case .ico: return "app.badge"
        default: return "photo"
        }
    }

    /// The format an input file already is, when we can tell from its
    /// extension. Formats that only exist as inputs (raw camera files, SVG,
    /// PSD, ...) return nil so every output stays available.
    static func sourceFormat(forPathExtension pathExtension: String) -> ImageFormat? {
        switch pathExtension.lowercased() {
        case "jpg", "jpeg", "jpe", "jfif": return .jpeg
        case "png": return .png
        case "webp": return .webp
        case "heic", "heics", "heif": return .heic
        case "avif": return .avif
        case "tif", "tiff": return .tiff
        case "bmp": return .bmp
        case "gif": return .gif
        case "ico": return .ico
        case "pdf": return .pdf
        default: return nil
        }
    }
}

// MARK: - Video formats

enum VideoFormat: String, Codable, CaseIterable, Identifiable {
    case mp4, hevc, mov, webm, mkv, gif

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mp4: return "MP4 (H.264)"
        case .hevc: return "MP4 (HEVC)"
        case .mov: return "MOV"
        case .webm: return "WebM (VP9)"
        case .mkv: return "MKV"
        case .gif: return "Animated GIF"
        }
    }

    var shortName: String {
        switch self {
        case .mp4: return "MP4"
        case .hevc: return "HEVC"
        case .mov: return "MOV"
        case .webm: return "WebM"
        case .mkv: return "MKV"
        case .gif: return "GIF"
        }
    }

    var fileExtension: String {
        switch self {
        case .mp4, .hevc: return "mp4"
        case .mov: return "mov"
        case .webm: return "webm"
        case .mkv: return "mkv"
        case .gif: return "gif"
        }
    }

    var systemSymbol: String {
        switch self {
        case .gif: return "rectangle.stack"
        case .webm, .mkv: return "film.stack"
        default: return "film"
        }
    }

    var recommendedConversions: [VideoFormat] {
        switch self {
        case .mp4, .hevc:
            return [.hevc, .webm].filter { $0 != self }
        case .mov, .mkv:
            return [.mp4, .webm]
        case .webm:
            return [.mp4, .mov]
        case .gif:
            return [.mp4]
        }
    }

    /// Video extensions don't always name the encoder (MP4 can be H.264 or
    /// HEVC), so map containers conservatively. An MP4 source skips the MP4
    /// (H.264) target but can still be suggested MP4 (HEVC).
    static func sourceFormat(forPathExtension pathExtension: String) -> VideoFormat? {
        switch pathExtension.lowercased() {
        case "mp4", "m4v": return .mp4
        case "mov", "qt": return .mov
        case "webm": return .webm
        case "mkv": return .mkv
        default: return nil
        }
    }
}

// MARK: - Input type detection

enum FileKind {
    case image
    case video
    case folder
    case other

    static func detect(_ url: URL) -> FileKind {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return .folder
        }
        let ext = url.pathExtension.lowercased()
        if InputTypes.image.contains(ext) { return .image }
        if InputTypes.video.contains(ext) { return .video }
        return .other
    }
}

enum InputTypes {
    static let image: Set<String> = [
        "jpg", "jpeg", "jpe", "jfif", "png", "webp", "heic", "heics", "heif", "avif",
        "tif", "tiff", "bmp", "gif", "ico", "icns", "psd", "psb", "svg", "pdf",
        "exr", "tga", "dds", "jp2", "j2k", "ppm", "pgm", "pbm", "xcf",
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2", "dng", "raf",
        "orf", "rw2", "raw", "pef", "srw", "iiq", "3fr", "erf", "mrw", "mos"
    ]

    static let video: Set<String> = [
        "mp4", "m4v", "mov", "qt", "mkv", "avi", "webm", "wmv", "flv", "f4v",
        "mpg", "mpeg", "mpe", "m2v", "ts", "mts", "m2ts", "3gp", "3gpp", "3g2",
        "ogv", "ogg", "rm", "rmvb", "vob", "divx", "asf", "dv"
    ]
}

/// The part of the Finder selection that each converter can act on. Shared by
/// the menu and the action runner so both agree on formats such as GIF, which
/// is handled as an image rather than a video input.
struct ConversionSelection {
    let images: [URL]
    let videos: [URL]
    let ignored: [URL]

    init(selection: [URL]) {
        var images: [URL] = []
        var videos: [URL] = []
        var ignored: [URL] = []
        for url in selection {
            switch FileKind.detect(url) {
            case .image: images.append(url)
            case .video: videos.append(url)
            case .folder, .other: ignored.append(url)
            }
        }
        self.images = images
        self.videos = videos
        self.ignored = ignored
    }

    var hasImages: Bool { !images.isEmpty }
    var hasVideos: Bool { !videos.isEmpty }
    var isMixedMedia: Bool { hasImages && hasVideos }
    var ignoredCount: Int { ignored.count }

    /// When every image is already the same format, offering that format as a
    /// conversion target is noise. Mixed selections keep every target because
    /// the format can still be useful for the other files.
    var uniformImageSource: ImageFormat? {
        let formats = images.compactMap { ImageFormat.sourceFormat(forPathExtension: $0.pathExtension) }
        guard !images.isEmpty, formats.count == images.count, let first = formats.first else { return nil }
        return formats.allSatisfy { $0 == first } ? first : nil
    }

    var uniformVideoSource: VideoFormat? {
        let formats = videos.compactMap { VideoFormat.sourceFormat(forPathExtension: $0.pathExtension) }
        guard !videos.isEmpty, formats.count == videos.count, let first = formats.first else { return nil }
        return formats.allSatisfy { $0 == first } ? first : nil
    }

    func imageTargetPlan(preferred: ImageFormat?, supported: [ImageFormat]) -> ConversionTargetPlan<ImageFormat> {
        let source = uniformImageSource
        let supportedFormats = Self.unique(supported)
        let available = supportedFormats.filter { $0 != source }
        let sameFormat = source.flatMap { format in
            format.supportsSameFormatReencode && supportedFormats.contains(format) ? format : nil
        }
        let recommended = source.map { _ in
            Self.recommended(
                preferred: preferred,
                from: available,
                generatedBy: source?.recommendedConversions ?? []
            )
        } ?? []
        var others = available.filter { !recommended.contains($0) }
        if recommended.isEmpty, let preferred, let index = others.firstIndex(of: preferred) {
            others.remove(at: index)
            others.insert(preferred, at: 0)
        }
        return ConversionTargetPlan(
            recommended: recommended,
            others: others,
            sameFormatReencode: sameFormat
        )
    }

    func videoTargetPlan(preferred: VideoFormat?, supported: [VideoFormat]) -> ConversionTargetPlan<VideoFormat> {
        let source = uniformVideoSource
        let supportedFormats = Self.unique(supported)
        let available = supportedFormats.filter { $0 != source }
        let sameFormat = source.flatMap { format in
            supportedFormats.contains(format) ? format : nil
        }
        let recommended = source.map { _ in
            Self.recommended(
                preferred: preferred,
                from: available,
                generatedBy: source?.recommendedConversions ?? []
            )
        } ?? []
        var others = available.filter { !recommended.contains($0) }
        if recommended.isEmpty, let preferred, let index = others.firstIndex(of: preferred) {
            others.remove(at: index)
            others.insert(preferred, at: 0)
        }
        return ConversionTargetPlan(
            recommended: recommended,
            others: others,
            sameFormatReencode: sameFormat
        )
    }

    private static func recommended<T: Equatable>(
        preferred: T?,
        from available: [T],
        generatedBy suggestions: [T]
    ) -> [T] {
        var recommended: [T] = []
        if let preferred, available.contains(preferred) {
            recommended.append(preferred)
        }
        for suggestion in suggestions where available.contains(suggestion) && !recommended.contains(suggestion) {
            recommended.append(suggestion)
        }
        return recommended
    }

    private static func unique<T: Hashable>(_ formats: [T]) -> [T] {
        var seen = Set<T>()
        return formats.filter { seen.insert($0).inserted }
    }
}

struct ConversionTargetPlan<Format: Equatable> {
    let recommended: [Format]
    let others: [Format]
    let sameFormatReencode: Format?

    var isEmpty: Bool {
        recommended.isEmpty && others.isEmpty && sameFormatReencode == nil
    }
}

// MARK: - New file types

enum NewFileType: String, Codable, CaseIterable, Identifiable {
    case txt, md, rtf, docx, xlsx, pptx, html, json, csv, sh

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .txt: return "Text Document"
        case .md: return "Markdown Document"
        case .rtf: return "Rich Text Document"
        case .docx: return "Word Document"
        case .xlsx: return "Excel Spreadsheet"
        case .pptx: return "PowerPoint Presentation"
        case .html: return "HTML Page"
        case .json: return "JSON File"
        case .csv: return "CSV File"
        case .sh: return "Shell Script"
        }
    }

    var fileExtension: String { rawValue }

    var defaultBaseName: String {
        switch self {
        case .txt, .rtf, .docx: return "Untitled"
        case .md: return "Untitled"
        case .xlsx: return "Untitled Spreadsheet"
        case .pptx: return "Untitled Presentation"
        case .html: return "Untitled"
        case .json: return "Untitled"
        case .csv: return "Untitled"
        case .sh: return "script"
        }
    }

    var systemSymbol: String {
        switch self {
        case .txt: return "doc.text"
        case .md: return "text.alignleft"
        case .rtf: return "doc.richtext"
        case .docx: return "doc.text.fill"
        case .xlsx: return "tablecells"
        case .pptx: return "rectangle.on.rectangle"
        case .html: return "chevron.left.forwardslash.chevron.right"
        case .json: return "curlybraces"
        case .csv: return "tablecells.badge.ellipsis"
        case .sh: return "terminal"
        }
    }
}
