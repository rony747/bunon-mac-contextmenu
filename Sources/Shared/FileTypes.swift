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

    var systemSymbol: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .gif: return "rectangle.stack"
        case .ico: return "app.badge"
        default: return "photo"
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
        "ogv", "ogg", "rm", "rmvb", "vob", "divx", "asf", "dv", "gif"
    ]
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
