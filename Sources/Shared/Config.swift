import Foundation

// MARK: - Options

enum OutputMode: String, Codable, CaseIterable, Identifiable {
    case sameFolder
    case subfolder
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sameFolder: return "Next to the original"
        case .subfolder: return "In a subfolder"
        case .custom: return "In a fixed folder"
        }
    }
}

struct ImageOptions: Codable, Equatable {
    var format: String = ImageFormat.jpeg.rawValue
    var quality: Int = 85
    var scale: Double = 1.0
    var rotation: Int = 0
    var maximumSize: Int = 0
    var clampPowerOfTwo: Bool = false

    init() {}

    /// Hand-edited config files often contain only the keys the user cares
    /// about; merge them over the defaults instead of resetting the section.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(String.self, forKey: .format) { format = v }
        if let v = try? c.decode(Int.self, forKey: .quality) { quality = v }
        if let v = try? c.decode(Double.self, forKey: .scale) { scale = v }
        if let v = try? c.decode(Int.self, forKey: .rotation) { rotation = v }
        if let v = try? c.decode(Int.self, forKey: .maximumSize) { maximumSize = v }
        if let v = try? c.decode(Bool.self, forKey: .clampPowerOfTwo) { clampPowerOfTwo = v }
    }
}

struct VideoOptions: Codable, Equatable {
    var format: String = VideoFormat.mp4.rawValue
    var quality: Int = 23
    var scale: Double = 1.0
    var rotation: Int = 0
    var speed: String = "medium"
    var audioBitrate: Int = 160
    var keepAudio: Bool = true
    var gifFPS: Int = 15

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(String.self, forKey: .format) { format = v }
        if let v = try? c.decode(Int.self, forKey: .quality) { quality = v }
        if let v = try? c.decode(Double.self, forKey: .scale) { scale = v }
        if let v = try? c.decode(Int.self, forKey: .rotation) { rotation = v }
        if let v = try? c.decode(String.self, forKey: .speed) { speed = v }
        if let v = try? c.decode(Int.self, forKey: .audioBitrate) { audioBitrate = v }
        if let v = try? c.decode(Bool.self, forKey: .keepAudio) { keepAudio = v }
        if let v = try? c.decode(Int.self, forKey: .gifFPS) { gifFPS = v }
    }
}

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case shell
    case application
    case url

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shell: return "Shell Command"
        case .application: return "Open Application"
        case .url: return "Open URL"
        }
    }
}

enum ActionScope: String, Codable, CaseIterable, Identifiable {
    case any
    case files
    case folders
    case images
    case videos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: return "Any selection"
        case .files: return "Files only"
        case .folders: return "Folders only"
        case .images: return "Images only"
        case .videos: return "Videos only"
        }
    }
}

struct CustomAction: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String = "New Action"
    var symbol: String = "bolt"
    var kind: ActionKind = .shell
    var command: String = ""
    var scope: ActionScope = .any
    var isEnabled: Bool = true

    static let symbolChoices: [String] = [
        "bolt", "terminal", "folder", "doc", "arrow.down.doc", "printer", "scissors",
        "magnifyingglass", "link", "square.and.arrow.up", "play", "hammer", "wand.and.stars",
        "textformat", "photo", "film", "chevron.left.forwardslash.chevron.right", "globe"
    ]

    static func symbolTitle(for symbol: String) -> String {
        switch symbol {
        case "bolt": return "Bolt"
        case "terminal": return "Terminal"
        case "folder": return "Folder"
        case "doc": return "Document"
        case "arrow.down.doc": return "Download Document"
        case "printer": return "Print"
        case "scissors": return "Scissors"
        case "magnifyingglass": return "Search"
        case "link": return "Link"
        case "square.and.arrow.up": return "Share"
        case "play": return "Play"
        case "hammer": return "Build"
        case "wand.and.stars": return "Magic Wand"
        case "textformat": return "Text"
        case "photo": return "Photo"
        case "film": return "Film"
        case "chevron.left.forwardslash.chevron.right": return "Code"
        case "globe": return "Globe"
        default: return symbol
        }
    }
}

// MARK: - Config

struct AppConfig: Codable, Equatable {
    var version: Int = 1
    var menuTitle: String = "Bunon Context"

    // Menu composition
    var showNewMenu: Bool = true
    var showConvertMenu: Bool = true
    var showTerminalMenu: Bool = true
    var showCopyPath: Bool = true
    var showQualityMenu: Bool = true
    var showScaleMenu: Bool = true
    var showSettingsItem: Bool = true

    // Behaviour
    var revealAfterConversion: Bool = true
    var notificationsEnabled: Bool = true
    var playSoundAfterConversion: Bool = false
    var showProgressWindow: Bool = true

    // Conversion defaults
    var image: ImageOptions = ImageOptions()
    var video: VideoOptions = VideoOptions()

    // Output
    var outputMode: OutputMode = .sameFolder
    var outputSubfolderName: String = "Converted"
    var customOutputPath: String = ""

    // New file menu
    var enabledNewFileTypes: [String] = NewFileType.allCases.map(\.rawValue)

    // Terminal
    /// Terminals the menu may show (empty means "everything installed").
    var terminalBundleIDs: [String] = []
    var defaultTerminalBundleID: String? = nil
    /// Installed terminals mirrored by the host so the sandboxed extension can
    /// list them without querying LaunchServices.
    var installedTerminalBundleIDs: [String] = []

    // Custom actions
    var actions: [CustomAction] = []

    // Tools
    var ffmpegPath: String = ""
    /// Mirrored by the host after it checks for ffmpeg, because the sandboxed
    /// Finder extension cannot probe outside its container.
    var ffmpegAvailable: Bool = false
    /// Image and video targets the host can actually encode right now.
    var supportedImageFormats: [String] = ImageFormat.allCases.map(\.rawValue)
    var supportedVideoFormats: [String] = VideoFormat.allCases.map(\.rawValue)

    init() {}

    private enum CodingKeys: String, CodingKey {
        case version, menuTitle, showNewMenu, showConvertMenu, showTerminalMenu, showCopyPath
        case showQualityMenu, showScaleMenu, showSettingsItem, revealAfterConversion
        case notificationsEnabled, playSoundAfterConversion, showProgressWindow, image, video
        case outputMode, outputSubfolderName, customOutputPath, enabledNewFileTypes
        case terminalBundleIDs, defaultTerminalBundleID, installedTerminalBundleIDs, actions, ffmpegPath
        case ffmpegAvailable, supportedImageFormats, supportedVideoFormats
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        version = c.value(.version, d.version)
        menuTitle = c.value(.menuTitle, d.menuTitle)
        showNewMenu = c.value(.showNewMenu, d.showNewMenu)
        showConvertMenu = c.value(.showConvertMenu, d.showConvertMenu)
        showTerminalMenu = c.value(.showTerminalMenu, d.showTerminalMenu)
        showCopyPath = c.value(.showCopyPath, d.showCopyPath)
        showQualityMenu = c.value(.showQualityMenu, d.showQualityMenu)
        showScaleMenu = c.value(.showScaleMenu, d.showScaleMenu)
        showSettingsItem = c.value(.showSettingsItem, d.showSettingsItem)
        revealAfterConversion = c.value(.revealAfterConversion, d.revealAfterConversion)
        notificationsEnabled = c.value(.notificationsEnabled, d.notificationsEnabled)
        playSoundAfterConversion = c.value(.playSoundAfterConversion, d.playSoundAfterConversion)
        showProgressWindow = c.value(.showProgressWindow, d.showProgressWindow)
        image = c.value(.image, d.image)
        video = c.value(.video, d.video)
        outputMode = c.value(.outputMode, d.outputMode)
        outputSubfolderName = c.value(.outputSubfolderName, d.outputSubfolderName)
        customOutputPath = c.value(.customOutputPath, d.customOutputPath)
        enabledNewFileTypes = c.value(.enabledNewFileTypes, d.enabledNewFileTypes)
        terminalBundleIDs = c.value(.terminalBundleIDs, d.terminalBundleIDs)
        defaultTerminalBundleID = try? c.decodeIfPresent(String.self, forKey: .defaultTerminalBundleID)
        installedTerminalBundleIDs = c.value(.installedTerminalBundleIDs, d.installedTerminalBundleIDs)
        actions = c.value(.actions, d.actions)
        ffmpegPath = c.value(.ffmpegPath, d.ffmpegPath)
        ffmpegAvailable = c.value(.ffmpegAvailable, d.ffmpegAvailable)
        supportedImageFormats = c.value(.supportedImageFormats, d.supportedImageFormats)
        supportedVideoFormats = c.value(.supportedVideoFormats, d.supportedVideoFormats)
    }
}

private extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        guard let decoded = try? decodeIfPresent(T.self, forKey: key) else {
            return fallback
        }
        return decoded
    }
}

// MARK: - Menu choices shared by the extension and settings UI

enum MenuChoices {
    struct IntChoice { let title: String; let value: Int }
    struct DoubleChoice { let title: String; let value: Double }
    struct StringChoice { let title: String; let value: String }

    static let imageQualities: [IntChoice] = [
        .init(title: "Maximum (95)", value: 95),
        .init(title: "High (85)", value: 85),
        .init(title: "Balanced (70)", value: 70),
        .init(title: "Small (50)", value: 50),
        .init(title: "Tiny (30)", value: 30)
    ]

    static let videoQualities: [IntChoice] = [
        .init(title: "High (CRF 18)", value: 18),
        .init(title: "Balanced (CRF 23)", value: 23),
        .init(title: "Small (CRF 28)", value: 28),
        .init(title: "Tiny (CRF 32)", value: 32)
    ]

    static let scales: [DoubleChoice] = [
        .init(title: "25%", value: 0.25),
        .init(title: "50%", value: 0.5),
        .init(title: "75%", value: 0.75),
        .init(title: "100% (original)", value: 1.0),
        .init(title: "150%", value: 1.5),
        .init(title: "200%", value: 2.0)
    ]

    static let videoScales: [DoubleChoice] = [
        .init(title: "25%", value: 0.25),
        .init(title: "50%", value: 0.5),
        .init(title: "75%", value: 0.75),
        .init(title: "100% (original)", value: 1.0),
        .init(title: "150%", value: 1.5)
    ]

    static let encodingSpeeds: [StringChoice] = [
        .init(title: "Ultrafast", value: "ultrafast"),
        .init(title: "Very Fast", value: "veryfast"),
        .init(title: "Fast", value: "fast"),
        .init(title: "Medium", value: "medium"),
        .init(title: "Slow", value: "slow"),
        .init(title: "Very Slow", value: "veryslow")
    ]

    static func scaleLabel(_ value: Double) -> String {
        if abs(value - 1.0) < 0.001 { return "100% (original)" }
        return "\(Int((value * 100).rounded()))%"
    }
}

// MARK: - Store

final class ConfigStore {
    static let shared = ConfigStore()

    private let lock = NSLock()
    private var cachedConfig: AppConfig?
    private var cachedModificationDate: Date?

    private init() {}

    var fileURL: URL { AppPaths.configURL }

    func load() -> AppConfig {
        lock.lock()
        defer { lock.unlock() }
        AppPaths.ensureDirectories()

        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let modificationDate = attributes?[.modificationDate] as? Date

        if let cachedConfig, let cachedModificationDate, cachedModificationDate == modificationDate {
            return cachedConfig
        }

        var config = AppConfig()
        if let data = try? Data(contentsOf: fileURL) {
            do {
                config = try JSONDecoder().decode(AppConfig.self, from: data)
            } catch {
                Log.error("Failed to decode config: \(error). Using defaults.")
            }
        } else {
            // First launch: persist the defaults so both processes agree.
            saveLocked(config)
        }

        cachedConfig = config
        cachedModificationDate = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.modificationDate] as? Date
        return config
    }

    func save(_ config: AppConfig) {
        lock.lock()
        defer { lock.unlock() }
        saveLocked(config)
        mirrorToExtension(config)
        cachedConfig = config
        cachedModificationDate = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.modificationDate] as? Date
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.bunon.context.configDidChange"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func saveLocked(_ config: AppConfig) {
        AppPaths.ensureDirectories()
        do {
            try encoded(config).write(to: fileURL, options: .atomic)
        } catch {
            Log.error("Failed to save config: \(error)")
        }
    }

    /// Copy the configuration into the extension container so the sandboxed
    /// Finder extension can read it.
    func syncToExtension() {
        lock.lock()
        defer { lock.unlock() }
        mirrorToExtension(loadLocked())
    }

    private func mirrorToExtension(_ config: AppConfig) {
        guard !AppPaths.isExtension else { return }
        let url = AppPaths.mirroredConfigURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try encoded(config).write(to: url, options: .atomic)
        } catch {
            Log.error("Failed to mirror config to the Finder extension: \(error)")
        }
    }

    private func encoded(_ config: AppConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    private func loadLocked() -> AppConfig {
        if let data = try? Data(contentsOf: fileURL),
           let config = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return config
        }
        return AppConfig()
    }
}
