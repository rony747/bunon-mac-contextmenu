import Foundation

enum FileNaming {
    static func uniqueURL(in directory: URL, baseName: String, fileExtension: String) -> URL {
        var candidate = directory.appendingPathComponent("\(baseName).\(fileExtension)")
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) \(index).\(fileExtension)")
            index += 1
        }
        return candidate
    }
}

enum NewFileCreator {
    static func create(type: NewFileType, in directory: URL) throws -> URL {
        let destination = FileNaming.uniqueURL(
            in: directory,
            baseName: type.defaultBaseName,
            fileExtension: type.fileExtension
        )

        if let template = templateURL(for: type) {
            try FileManager.default.copyItem(at: template, to: destination)
        } else {
            try Data(content(for: type).utf8).write(to: destination, options: .atomic)
        }

        if type == .sh {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: destination.path
            )
        }
        return destination
    }

    private static func templateURL(for type: NewFileType) -> URL? {
        let name: String
        switch type {
        case .docx: name = "blank"
        case .xlsx: name = "blank"
        case .pptx: name = "blank"
        default: return nil
        }
        if let url = Bundle.main.url(forResource: name, withExtension: type.fileExtension, subdirectory: "Templates") {
            return url
        }
        // The Finder extension lives inside the app; the templates ship with the host app.
        if let host = AppPaths.hostAppBundleURL, let bundle = Bundle(url: host),
           let url = bundle.url(forResource: name, withExtension: type.fileExtension, subdirectory: "Templates") {
            return url
        }
        return nil
    }

    private static func content(for type: NewFileType) -> String {
        switch type {
        case .txt:
            return ""
        case .md:
            return "# Untitled\n\n"
        case .rtf:
            return #"""
            {\rtf1\ansi\ansicpg1252\cocoartf2761
            \f0\fnil\fcharset0 Helvetica;\pard\pardeftab720\sa240\partightenfactor0
            \f0\fs24 \cf0
            }
            """#
        case .html:
            return """
            <!DOCTYPE html>
            <html lang="en">
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1">
              <title>Untitled</title>
            </head>
            <body>
            </body>
            </html>
            """
        case .json:
            return "{}\n"
        case .csv:
            return ""
        case .sh:
            return "#!/bin/zsh\n\n"
        case .docx, .xlsx, .pptx:
            return ""
        }
    }
}
