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
            if report.cancelled { print("CANCELLED") }
            exit(report.failed == 0 && !report.cancelled ? 0 : 1)
        } catch {
            print("FAIL could not run job: \(error)")
            exit(1)
        }
    }

    private static func dumpMenu(paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let config = ConfigStore.shared.load()
        let target = urls.first?.deletingLastPathComponent()
        let capabilities = ConversionCapabilities.detect(config: config)
        let input = MenuBuildInput(
            selection: urls,
            target: target,
            config: config,
            ffmpegAvailable: capabilities.ffmpegAvailable,
            imageFormats: capabilities.imageFormats,
            videoFormats: capabilities.videoFormats
        )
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

        // 5. Menu composition: conversion targets follow the selection.
        let image = root.appendingPathComponent("out-jpeg.jpg")
        let video = root.appendingPathComponent("video-mp4.mp4")
        var menuConfig = AppConfig()
        menuConfig.showNewMenu = false
        menuConfig.showTerminalMenu = false
        menuConfig.showCopyPath = false
        menuConfig.showSettingsItem = false
        menuConfig.showQualityMenu = false
        menuConfig.showScaleMenu = false
        menuConfig.actions = []

        let jpegMenu = menu(for: [image], target: root, config: menuConfig)
        let jpegConvertMenu = convertMenu(in: jpegMenu)
        check(jpegMenu.actions.contains(.convertImages(.png)), "JPEG menu offers PNG", &failures)
        check(!(jpegConvertMenu?.items.contains { $0.title == "JPEG" } ?? true), "JPEG menu omits a plain JPEG target", &failures)
        check(jpegConvertMenu?.items.contains { $0.title == "Compress JPEG" } == true, "JPEG menu offers same-format compression", &failures)
        check(!hasVideoTargets(jpegMenu.actions), "JPEG menu has no video targets", &failures)
        check(jpegMenu.actions.count == ImageFormat.allCases.count, "JPEG menu offers every image format plus compression", &failures)
        check(jpegConvertMenu?.items.first?.title == "Recommended", "Homogeneous selection labels recommended targets", &failures)
        check(jpegConvertMenu?.items.first?.isEnabled == false, "Recommended label is informational", &failures)

        let pngMenu = menu(for: [root.appendingPathComponent("sample.png")], target: root, config: menuConfig)
        let pngConvertMenu = convertMenu(in: pngMenu)
        check(!(pngConvertMenu?.items.contains { $0.title == "PNG" } ?? true), "PNG menu omits a plain PNG target", &failures)
        check(pngConvertMenu?.items.contains { $0.title == "Re-encode PNG" } == true, "PNG menu offers same-format re-encoding", &failures)
        check(pngMenu.actions.contains(.convertImages(.jpeg)), "PNG menu offers JPEG", &failures)

        let gifMenu = menu(for: [root.appendingPathComponent("animated.gif")], target: root, config: menuConfig)
        check(!gifMenu.actions.contains(.convertImages(.gif)), "GIF menu omits GIF target", &failures)
        check(!hasVideoTargets(gifMenu.actions), "GIF is handled as an image input only", &failures)

        let mp4Menu = menu(for: [video], target: root, config: menuConfig, ffmpegAvailable: true)
        let mp4ConvertMenu = convertMenu(in: mp4Menu)
        check(!(mp4ConvertMenu?.items.contains { $0.title == "MP4 (H.264)" } ?? true), "MP4 menu omits a plain MP4 (H.264) target", &failures)
        check(mp4ConvertMenu?.items.contains { $0.title == "Re-encode MP4 (H.264)" } == true, "MP4 menu offers same-format re-encoding", &failures)
        check(mp4Menu.actions.contains(.convertVideos(.hevc)), "MP4 menu still offers MP4 (HEVC)", &failures)
        check(mp4Menu.actions.contains(.convertVideos(.mov)), "MP4 menu offers MOV", &failures)
        check(!mp4Menu.actions.contains(where: isImageTarget), "MP4 menu has no image targets", &failures)

        let unavailableVideoMenu = menu(for: [video], target: root, config: menuConfig, ffmpegAvailable: false)
        check(unavailableVideoMenu.actions == [.openSettings], "Missing ffmpeg replaces video targets with a settings link", &failures)

        let webpUnavailableMenu = menu(
            for: [image],
            target: root,
            config: menuConfig,
            imageFormats: ImageFormat.allCases.filter { $0 != .webp }
        )
        let webpUnavailableConvert = convertMenu(in: webpUnavailableMenu)
        check(webpUnavailableConvert?.items.contains { $0.title == "WebP" } == false, "Unavailable WebP encoder is hidden", &failures)

        let reducedImageMenu = menu(
            for: [image],
            target: root,
            config: menuConfig,
            imageFormats: [.png, .webp]
        )
        let reducedImageConvert = convertMenu(in: reducedImageMenu)
        check(reducedImageConvert?.items.contains { $0.title == "WebP" } == true, "Available WebP encoder is shown", &failures)
        check(reducedImageConvert?.items.contains { $0.title == "HEIC" } == false, "Unsupported image encoders are hidden", &failures)
        check(reducedImageConvert?.items.contains { $0.title == "Compress JPEG" } == false, "Same-format compression is hidden when the encoder is unavailable", &failures)

        let reducedVideoMenu = menu(
            for: [video],
            target: root,
            config: menuConfig,
            videoFormats: [.hevc]
        )
        let reducedVideoConvert = convertMenu(in: reducedVideoMenu)
        check(reducedVideoConvert?.items.contains { $0.title == "MP4 (HEVC)" } == true, "Available video encoder is shown", &failures)
        check(reducedVideoConvert?.items.contains { $0.title == "MOV" } == false, "Unsupported video encoders are hidden", &failures)

        let noVideoEncoderMenu = menu(
            for: [video],
            target: root,
            config: menuConfig,
            ffmpegAvailable: true,
            videoFormats: []
        )
        check(noVideoEncoderMenu.actions == [.openSettings], "Missing video encoders produce a settings link", &failures)

        var preferredConfig = menuConfig
        preferredConfig.image.format = ImageFormat.webp.rawValue
        let preferredMenu = menu(for: [root.appendingPathComponent("sample.png")], target: root, config: preferredConfig)
        check(preferredMenu.actions.first == .convertImages(.webp), "Preferred image format is listed first", &failures)

        let mixedMenu = menu(for: [image, video], target: root, config: menuConfig)
        check(mixedMenu.actions.contains(.convertImages(.png)), "Mixed menu offers image targets", &failures)
        check(mixedMenu.actions.contains(.convertVideos(.mov)), "Mixed menu offers video targets", &failures)
        let mixedConvertMenu = mixedMenu.menu.items.first?.submenu?
            .items.first { $0.title == "Convert" }?.submenu
        check(mixedConvertMenu?.items.contains { $0.title == "Image" && $0.submenu != nil } == true, "Mixed menu keeps an Image submenu", &failures)
        check(mixedConvertMenu?.items.contains { $0.title == "Video" && $0.submenu != nil } == true, "Mixed menu keeps a Video submenu", &failures)

        let textMenu = menu(for: [root.appendingPathComponent("notes.txt")], target: root, config: menuConfig)
        check(textMenu.actions.isEmpty, "Non-media files get no Convert menu", &failures)

        var orderedConfig = menuConfig
        orderedConfig.showNewMenu = true
        let mediaOrderMenu = menu(for: [image], target: root, config: orderedConfig)
        let mediaRootTitles = mediaOrderMenu.menu.items.first?.submenu?.items.map(\.title) ?? []
        check(
            Array(mediaRootTitles.prefix(2)) == ["Convert", "New"],
            "Convert is listed above New for convertible selections",
            &failures
        )
        let textOrderMenu = menu(for: [root.appendingPathComponent("notes.txt")], target: root, config: orderedConfig)
        let textRootTitles = textOrderMenu.menu.items.first?.submenu?.items.map(\.title) ?? []
        check(textRootTitles.first == "New", "New stays first for non-convertible selections", &failures)
        check(!textRootTitles.contains("Convert"), "Non-convertible selections have no Convert item", &failures)

        let jpegAndTextMenu = menu(for: [image, root.appendingPathComponent("notes.txt")], target: root, config: menuConfig)
        check(jpegAndTextMenu.actions.count == jpegMenu.actions.count, "Non-media neighbours are skipped", &failures)
        check(jpegAndTextMenu.menu.items.isEmpty == false, "Conversion menu still appears with non-media neighbours", &failures)

        let settingsFormMenu = menu(
            for: [image],
            target: root,
            config: {
                var config = menuConfig
                config.showCopyPath = true
                return config
            }()
        )
        check(settingsFormMenu.actions.contains(.copyPath), "Copy Path is available for a selected file", &failures)

        let containerMenu = menu(for: [], target: root, config: {
            var config = menuConfig
            config.showCopyPath = true
            return config
        }())
        check(containerMenu.actions.contains(.copyPath), "Copy Path is available from a folder's empty area", &failures)

        print("OK menu composition checks")

        // 6. Job status: cancellation markers stop a queued job and leave a
        // durable record for the Conversion Jobs window.
        let cancelledJobID = UUID().uuidString
        let cancelledJob = ConversionJob(
            id: cancelledJobID,
            kind: .image,
            files: [image.path],
            image: ImageOptions(),
            outputMode: .sameFolder,
            revealWhenDone: false,
            notifyWhenDone: false,
            playSound: false
        )
        try? JobFiles.requestCancel(id: cancelledJobID)
        let cancelledReport = ConversionJobRunner.run(job: cancelledJob)
        let cancelledStatus = JobFiles.loadStatuses().first { $0.id == cancelledJobID }
        check(cancelledReport.cancelled, "Cancellation marker stops a queued job", &failures)
        check(cancelledStatus?.state == .cancelled, "Cancelled job publishes its status", &failures)
        JobFiles.removeStatus(id: cancelledJobID)
        print("OK job status checks")

        print(failures == 0 ? "SELFTEST passed" : "SELFTEST failed (\(failures) failures)")
        exit(failures == 0 ? 0 : 1)
    }

    private static func menu(
        for selection: [URL],
        target: URL,
        config: AppConfig,
        ffmpegAvailable: Bool = true,
        imageFormats: [ImageFormat] = ImageFormat.allCases,
        videoFormats: [VideoFormat] = VideoFormat.allCases
    ) -> MenuBuildResult {
        MenuBuilder(
            input: MenuBuildInput(
                selection: selection,
                target: target,
                config: config,
                ffmpegAvailable: ffmpegAvailable,
                imageFormats: imageFormats,
                videoFormats: videoFormats
            )
        ).build()
    }

    private static func convertMenu(in result: MenuBuildResult) -> NSMenu? {
        result.menu.items.first?.submenu?
            .items.first { $0.title == "Convert" }?.submenu
    }

    private static func hasVideoTargets(_ actions: [MenuAction]) -> Bool {
        actions.contains { action in
            if case .convertVideos = action { return true }
            return false
        }
    }

    private static func isImageTarget(_ action: MenuAction) -> Bool {
        if case .convertImages = action { return true }
        return false
    }

    private static func check(_ condition: Bool, _ label: String, _ failures: inout Int) {
        if condition {
            print("OK \(label)")
        } else {
            print("FAIL \(label)")
            failures += 1
        }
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
