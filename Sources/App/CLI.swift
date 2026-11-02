import AppKit
import Foundation

/// Headless entry points used for testing and for the short-lived conversion
/// process spawned by the Finder extension.
enum CLIRunner {
    static func runIfNeeded() {
        let arguments = CommandLine.arguments
        guard arguments.count > 1 else { return }
        let command = arguments[1]

        switch command {
        case "--run-job":
            guard arguments.count > 2 else { exit(2) }
            runJob(path: arguments[2])
        case "--dump-menu":
            dumpMenu(paths: Array(arguments.dropFirst(2)))
        case "--convert-image":
            convertImage(Array(arguments.dropFirst(2)))
        case "--convert-video":
            convertVideo(Array(arguments.dropFirst(2)))
        case "--new":
            createNew(Array(arguments.dropFirst(2)))
        case "--handle-request":
            guard arguments.count > 2 else { exit(2) }
            guard let request = RequestBroker.consumeRequest(id: arguments[2]) else {
                print("FAIL missing request")
                exit(1)
            }
            ActionDispatcher.perform(
                request.action,
                selection: request.selection.map { URL(fileURLWithPath: $0) },
                target: request.target.map { URL(fileURLWithPath: $0) }
            )
            exit(0)
        case "--selftest":
            selfTest()
        default:
            return
        }
    }

    private static func runJob(path: String) {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let job = try JSONDecoder().decode(ConversionJob.self, from: data)
            let report = ConversionJobRunner.run(job: job)
            try? FileManager.default.removeItem(atPath: path)
            for output in report.outputs { print("OK \(output.path)") }
            for failure in report.failures { print("FAIL \(failure.file): \(failure.message)") }
            exit(report.failed == 0 ? 0 : 1)
        } catch {
            print("FAIL could not run job: \(error)")
            exit(1)
        }
    }

    private static func dumpMenu(paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let config = ConfigStore.shared.load()
        let target = urls.first?.deletingLastPathComponent()
        let input = MenuBuildInput(selection: urls, target: target, config: config)
        let result = MenuBuilder(input: input).build()

        print("MENU title=\(result.menu.title) actions=\(result.actions.count)")
        for item in result.menu.items {
            printItem(item, actions: result.actions, depth: 1)
        }
        exit(0)
    }

    private static func printItem(_ item: NSMenuItem, actions: [MenuAction], depth: Int) {
        if item.isSeparatorItem {
            print(String(repeating: "  ", count: depth) + "-----")
            return
        }
        var flags: [String] = []
        if !item.isEnabled { flags.append("disabled") }
        if item.state == .on { flags.append("checked") }
        if item.tag > 0, item.tag - 1 < actions.count {
            flags.append(actions[item.tag - 1].debugDescription)
        }
        let suffix = flags.isEmpty ? "" : "  [" + flags.joined(separator: ", ") + "]"
        print(String(repeating: "  ", count: depth) + item.title + suffix)
        if let submenu = item.submenu {
            for child in submenu.items {
                printItem(child, actions: actions, depth: depth + 1)
            }
        }
    }

    private static func convertImage(_ arguments: [String]) {
        guard arguments.count >= 2, let format = ImageFormat(rawValue: arguments[0]) else {
            print("usage: --convert-image <format> <file>...")
            exit(2)
        }
        let config = ConfigStore.shared.load()
        for path in arguments.dropFirst() {
            let source = URL(fileURLWithPath: path)
            let destination = FileNaming.uniqueURL(
                in: source.deletingLastPathComponent(),
                baseName: source.deletingPathExtension().lastPathComponent + "-\(format.rawValue)",
                fileExtension: format.fileExtension
            )
            do {
                try ImageConverter.convert(source: source, to: destination, format: format, options: config.image)
                print("OK \(destination.path)")
            } catch {
                print("FAIL \(path): \(error.localizedDescription)")
            }
        }
        exit(0)
    }

    private static func convertVideo(_ arguments: [String]) {
        guard arguments.count >= 2, let format = VideoFormat(rawValue: arguments[0]) else {
            print("usage: --convert-video <format> <file>...")
            exit(2)
        }
        let config = ConfigStore.shared.load()
        for path in arguments.dropFirst() {
            let source = URL(fileURLWithPath: path)
            let destination = FileNaming.uniqueURL(
                in: source.deletingLastPathComponent(),
                baseName: source.deletingPathExtension().lastPathComponent + "-\(format.rawValue)",
                fileExtension: format.fileExtension
            )
            do {
                try VideoConverter.convert(source: source, to: destination, format: format, options: config.video)
                print("OK \(destination.path)")
            } catch {
                print("FAIL \(path): \(error.localizedDescription)")
            }
        }
        exit(0)
    }

    private static func createNew(_ arguments: [String]) {
        guard arguments.count >= 2, let type = NewFileType(rawValue: arguments[0]) else {
            print("usage: --new <type> <directory>")
            exit(2)
        }
        let directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
        do {
            let url = try NewFileCreator.create(type: type, in: directory)
            print("OK \(url.path)")
        } catch {
            print("FAIL \(error.localizedDescription)")
        }
        exit(0)
    }

    // MARK: - Self test

    private static func selfTest() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunon-selftest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        print("SELFTEST root=\(root.path)")

        var failures = 0

        // 1. Source image
        let sourceImage = root.appendingPathComponent("source.png")
        if makeTestImage(at: sourceImage, size: CGSize(width: 1200, height: 800)) {
            print("OK image fixture \(sourceImage.path)")
        } else {
            print("FAIL could not create image fixture")
            failures += 1
        }

        // 2. Every image format
        var imageOptions = ImageOptions()
        imageOptions.quality = 80
        for format in ImageFormat.allCases {
            let destination = root.appendingPathComponent("out-\(format.rawValue).\(format.fileExtension)")
            do {
                try ImageConverter.convert(source: sourceImage, to: destination, format: format, options: imageOptions)
                let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.intValue ?? 0
                if size > 0 {
                    print("OK image \(format.rawValue) \(size) bytes")
                } else {
                    print("FAIL image \(format.rawValue) empty")
                    failures += 1
                }
            } catch {
                print("FAIL image \(format.rawValue): \(error.localizedDescription)")
                failures += 1
            }
        }

        // 3. New file types
        for type in NewFileType.allCases {
            do {
                let url = try NewFileCreator.create(type: type, in: root)
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
                let header = (try? Data(contentsOf: url).prefix(2)) ?? Data()
                let isZip = header == Data([0x50, 0x4B])
                let needsZip = [.docx, .xlsx, .pptx].contains(type)
                if needsZip && !isZip {
                    print("FAIL new \(type.rawValue): not a zip (\(size) bytes)")
                    failures += 1
                } else {
                    print("OK new \(type.rawValue) \(size) bytes")
                }
            } catch {
                print("FAIL new \(type.rawValue): \(error.localizedDescription)")
                failures += 1
            }
        }

        // 4. Video pipeline
        if let ffmpeg = FFmpegLocator.locate() {
            print("OK ffmpeg \(ffmpeg.path)")
            let video = root.appendingPathComponent("source.mp4")
            if runProcess(ffmpeg.path, ["-hide_banner", "-loglevel", "error", "-y",
                                        "-f", "lavfi", "-i", "testsrc=size=640x360:rate=30",
                                        "-t", "1", "-pix_fmt", "yuv420p", video.path]) {
                print("OK video fixture \(video.path)")
                for format in VideoFormat.allCases {
                    let destination = root.appendingPathComponent("video-\(format.rawValue).\(format.fileExtension)")
                    do {
                        try VideoConverter.convert(source: video, to: destination, format: format, options: VideoOptions())
                        let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.intValue ?? 0
                        print(size > 0 ? "OK video \(format.rawValue) \(size) bytes" : "FAIL video \(format.rawValue) empty")
                        if size == 0 { failures += 1 }
                    } catch {
                        print("FAIL video \(format.rawValue): \(error.localizedDescription)")
                        failures += 1
                    }
                }
            } else {
                print("FAIL could not generate video fixture")
                failures += 1
            }
        } else {
            print("SKIP video (ffmpeg not found)")
        }

        // 5. Menu composition
        let image = root.appendingPathComponent("out-jpeg.jpg")
        let video = root.appendingPathComponent("video-mp4.mp4")
        let menu = MenuBuilder(input: MenuBuildInput(selection: [image, video], target: root, config: ConfigStore.shared.load())).build()
        print("OK menu actions=\(menu.actions.count) topItems=\(menu.menu.items.first?.submenu?.items.count ?? 0)")

        print(failures == 0 ? "SELFTEST passed" : "SELFTEST failed (\(failures) failures)")
        exit(failures == 0 ? 0 : 1)
    }

    private static func runProcess(_ executable: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func makeTestImage(at url: URL, size: CGSize) -> Bool {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return false }

        context.setFillColor(CGColor(red: 0.20, green: 0.22, blue: 0.65, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(CGColor(red: 1, green: 0.45, blue: 0.25, alpha: 1))
        context.fillEllipse(in: CGRect(x: 80, y: 120, width: 520, height: 520))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        context.fill(CGRect(x: 680, y: 220, width: 380, height: 300))

        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}
