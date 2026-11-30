import AVFoundation
import AppKit
import ScreenCaptureKit

enum SourceKind: String, CaseIterable, Identifiable {
    case display = "整屏"
    case window = "窗口"
    case application = "应用"
    case region = "区域"
    var id: String { rawValue }

    var pickerStyle: SCShareableContentStyle {
        switch self {
        case .window: return .window
        case .application: return .application
        case .display, .region: return .display
        }
    }
}

enum AudioChoice: String, CaseIterable, Identifiable {
    case wave = "WAV · 无损"
    case aac = "AAC · 体积小"
    case lossless = "ALAC · 无损压缩"
    var id: String { rawValue }
    var codec: AudioFormat { self == .lossless ? .appleLossless : .aac }
}

enum Resolution: String, CaseIterable, Identifiable {
    case native = "原始分辨率"
    case fullHD = "最高 1080p"
    case hd = "最高 720p"
    var id: String { rawValue }

    func dimensions(size: CGSize, scale: CGFloat) -> (Int, Int) {
        let width = size.width * scale
        let height = size.height * scale
        let ceiling: CGSize
        switch self {
        case .native: ceiling = CGSize(width: 8192, height: 8192)
        case .fullHD: ceiling = CGSize(width: 1920, height: 1080)
        case .hd: ceiling = CGSize(width: 1280, height: 720)
        }
        let factor = min(1, ceiling.width / max(width, height), ceiling.height / min(width, height))
        return (max(2, Int((width * factor).rounded()) & ~1), max(2, Int((height * factor).rounded()) & ~1))
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var sourceKind = SourceKind.display {
        didSet {
            guard sourceKind != oldValue else { return }
            UserDefaults.standard.set(sourceKind.rawValue, forKey: "videoSourceKind")
            resetSelectedSource()
            clearFeedback()
        }
    }
    @Published var region: ScreenRegion? {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(region), forKey: "region") }
    }
    @Published private var selectedFilter: SCContentFilter?
    @Published private(set) var galleryKind: SourceKind?
    private var gallerySourceName: String?

    @Published var captureSystemAudio = true
    @Published var captureMicrophone = false
    @Published private(set) var microphones: [AVCaptureDevice] = []
    @Published var selectedMicrophoneID: String?
    @Published var captureVideo = true
    @Published var singleAppAudio = false
    @Published var audioChoice = AudioChoice.wave
    @Published var codec = VideoCodec.h264
    @Published var quality = Quality.high
    @Published var resolution = Resolution.hd
    @Published var fps = 30
    @Published var showsCursor = true
    @Published var countdown = 0 {
        didSet { UserDefaults.standard.set(countdown, forKey: "countdown") }
    }
    @Published var durationLimit = 0 {
        didSet { UserDefaults.standard.set(durationLimit, forKey: "durationLimit") }
    }
    @Published private(set) var outputFolder: URL
    @Published private(set) var recent: [URL] = []

    @Published private(set) var isRecording = false
    @Published private(set) var isBusy = false
    @Published private(set) var recordingStart: ContinuousClock.Instant?
    @Published private(set) var selectingSource = false
    @Published private(set) var countdownRemaining: Int?
    @Published private(set) var peak: Double = 0
    @Published private(set) var status: String?
    @Published var errorMessage: String?

    private let sourcePicker = SourcePicker()
    private let engine = CaptureEngine()
    private let regionEditor = RegionEditor()
    private let regionOutline = RegionOutline()
    private let countdownOverlay = CountdownOverlay()
    private var directAudio: DirectAudio?
    private var countdownTask: Task<Bool, Never>?
    private var autoStopTask: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?
    private var destination: URL?
    private var partialFile: URL?
    private weak var hiddenRecorderWindow: NSWindow?

    static let permissionMessage =
        "请在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」允许mac录屏助手，然后退出并重新打开。"

    init() {
        let defaults = UserDefaults.standard
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let override = ProcessInfo.processInfo.environment["SHILU_OUTPUT_FOLDER"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        let legacyFolder = movies.appendingPathComponent("拾录", isDirectory: true)
        var legacyIsDirectory: ObjCBool = false
        let hasLegacyFolder = FileManager.default.fileExists(
            atPath: legacyFolder.path, isDirectory: &legacyIsDirectory
        ) && legacyIsDirectory.boolValue
        let defaultFolder = hasLegacyFolder
            ? legacyFolder : movies.appendingPathComponent("mac录屏助手", isDirectory: true)
        outputFolder = override ?? defaults.url(forKey: "outputFolder") ?? defaultFolder
        sourceKind = defaults.string(forKey: "videoSourceKind").flatMap(SourceKind.init(rawValue:)) ?? .display
        region = defaults.data(forKey: "region").flatMap { try? JSONDecoder().decode(ScreenRegion.self, from: $0) }
        let savedCountdown = defaults.object(forKey: "countdown") == nil ? 3 : defaults.integer(forKey: "countdown")
        countdown = [0, 3, 5, 10].contains(savedCountdown) ? savedCountdown : 3
        durationLimit = [0, 20, 60, 300, 900].contains(defaults.integer(forKey: "durationLimit"))
            ? defaults.integer(forKey: "durationLimit") : 0
        engine.onUnexpectedStop = { [weak self] error in
            guard let self, self.isRecording else { return }
            Task { await self.stopRecording(reason: error) }
        }
        refreshMicrophones()
        refreshRecent()
    }

    var usesDirectAudio: Bool {
        !captureVideo && !singleAppAudio && !captureMicrophone && audioChoice == .wave
    }

    var outputExtension: String {
        usesDirectAudio ? "wav" : Recorder.fileExtension(hasVideo: captureVideo)
    }

    var canUsePrimaryAction: Bool {
        if isRecording || selectingSource || countdownRemaining != nil { return true }
        return !isBusy && hasSelectedSource
    }

    private var activeSourceKind: SourceKind { captureVideo ? sourceKind : .application }

    var hasSelectedSource: Bool {
        if !captureVideo && !singleAppAudio { return true }
        return activeSourceKind == .region ? validRegion != nil : selectedFilter != nil
    }

    var chooseSourceTitle: String {
        switch activeSourceKind {
        case .display: return "选择屏幕"
        case .window: return "选择窗口"
        case .application: return "选择应用"
        case .region: return "选择区域"
        }
    }

    var primaryActionTitle: String {
        if selectingSource { return "取消选择" }
        if countdownRemaining != nil { return "取消倒计时" }
        if isRecording { return "停止并保存" }
        return captureVideo ? "开始录屏" : "开始录音"
    }

    func setMode(video: Bool) {
        guard video != captureVideo else { return }
        resetSelectedSource()
        captureVideo = video
        if !video {
            captureSystemAudio = true
            if captureMicrophone && audioChoice == .wave { audioChoice = .lossless }
        }
        errorMessage = nil
        status = nil
    }

    func setAudioScope(singleApp: Bool) {
        guard singleAppAudio != singleApp else { return }
        resetSelectedSource()
        singleAppAudio = singleApp
        if singleApp && audioChoice == .wave { audioChoice = .lossless }
        clearFeedback()
    }

    func setMicrophone(_ enabled: Bool) {
        captureMicrophone = enabled
        if !captureVideo && enabled && audioChoice == .wave { audioChoice = .lossless }
        if enabled { refreshMicrophones() }
    }

    func clearFeedback() {
        errorMessage = nil
        status = nil
    }

    func setOutputFolder(_ url: URL) {
        outputFolder = url
        UserDefaults.standard.set(url, forKey: "outputFolder")
        refreshRecent()
    }

    func revealFolder() {
        do {
            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(outputFolder)
        } catch {
            errorMessage = "无法打开保存目录。\(error.localizedDescription)"
        }
    }

    private func refreshRecent() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: outputFolder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        recent = urls.compactMap { url -> (URL, Date)? in
            let name = url.lastPathComponent
            guard name.hasPrefix("mac录屏助手 ") || name.hasPrefix("拾录 "),
                  ["wav", "m4a", "mov"].contains(url.pathExtension),
                  let info = try? url.resourceValues(forKeys: keys),
                  info.isRegularFile == true, let date = info.contentModificationDate else { return nil }
            return (url, date)
        }.sorted { $0.1 > $1.1 }.prefix(3).map(\.0)
    }

    func openPermissions() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshMicrophones() {
        microphones = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices
        if selectedMicrophoneID.map({ id in !microphones.contains { $0.uniqueID == id } }) ?? true {
            selectedMicrophoneID = AVCaptureDevice.default(for: .audio)?.uniqueID ?? microphones.first?.uniqueID
        }
    }

    func chooseSource() async {
        guard captureVideo || singleAppAudio, !isBusy, !isRecording else { return }
        clearFeedback()
        isBusy = true
        if activeSourceKind == .region {
            editRegion()
            return
        }
        if activeSourceKind == .window || activeSourceKind == .application {
            galleryKind = activeSourceKind
            return
        }

        await chooseSourceInSystem()
    }

    private func chooseSourceInSystem() async {
        resetSelectedSource()
        defer {
            isBusy = false
            if selectedFilter == nil { sourcePicker.deactivate() }
        }
        do {
            selectedFilter = try await chooseSystemSource(activeSourceKind.pickerStyle)
        } catch {
            errorMessage = "无法选择录制来源。\(error.localizedDescription)"
        }
    }

    func acceptGallerySource(_ source: VideoSourceGalleryItem) {
        guard galleryKind != nil else { return }
        resetSelectedSource()
        gallerySourceName = source.title
        selectedFilter = source.captureFilter
        closeGallery()
    }

    func closeGallery() {
        guard galleryKind != nil else { return }
        galleryKind = nil
        isBusy = false
    }

    func useSystemPickerFromGallery() async {
        guard galleryKind != nil else { return }
        galleryKind = nil
        await chooseSourceInSystem()
    }

    private func editRegion() {
        regionEditor.begin(initial: region) { [weak self] result in
            guard let self else { return }
            if let result { self.region = result }
            self.isBusy = false
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private var validRegion: ScreenRegion? {
        guard let region, let screen = NSScreen.withDisplayID(region.displayID),
              CGRect(origin: .zero, size: screen.frame.size).contains(region.rect) else { return nil }
        return region
    }

    var selectedSourceDescription: String? {
        if activeSourceKind != .region {
            guard let selectedFilter else { return nil }
            if let gallerySourceName { return gallerySourceName }
            if #available(macOS 15.2, *) {
                switch activeSourceKind {
                case .display:
                    if let id = selectedFilter.includedDisplays.first?.displayID,
                       let screen = NSScreen.withDisplayID(id) { return screen.localizedName }
                case .window:
                    if let window = selectedFilter.includedWindows.first,
                       let name = window.title ?? window.owningApplication?.applicationName, !name.isEmpty {
                        return name
                    }
                case .application:
                    if let app = selectedFilter.includedApplications.first { return app.applicationName }
                case .region: break
                }
            }
            return "已选择\(activeSourceKind.rawValue)"
        }
        guard let region = validRegion, let screen = NSScreen.withDisplayID(region.displayID) else { return nil }
        let rect = region.rect
        let scale = screen.backingScaleFactor
        return "\(Int(rect.width * scale)) × \(Int(rect.height * scale)) px · \(screen.localizedName)"
    }

    private func resetSelectedSource() {
        gallerySourceName = nil
        selectedFilter = nil
        sourcePicker.deactivate()
    }

    func performPrimaryAction() async {
        if selectingSource {
            sourcePicker.cancel()
        } else if countdownRemaining != nil {
            cancelCountdown()
        } else if isRecording {
            await stopRecording()
        } else if canUsePrimaryAction {
            await startRecording()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
    }

    private func hideRecorderWindow() {
        guard let window = NSApp.windows.first(where: {
            $0.title == GCapApp.appTitle && $0.isVisible && !$0.isMiniaturized
        }) else { return }
        hiddenRecorderWindow = window
        window.orderOut(nil)
    }

    private func restoreRecorderWindow() {
        hiddenRecorderWindow?.orderFrontRegardless()
        hiddenRecorderWindow = nil
    }

    private func runCountdown(region: ScreenRegion?) async -> Bool {
        let seconds = countdown
        guard seconds > 0 else { return true }
        countdownRemaining = seconds
        countdownOverlay.show(seconds: seconds, region: region)
        let deadline = ContinuousClock.now + .seconds(seconds)
        let task = Task { @MainActor [weak self] in
            guard let self else { return false }
            for second in stride(from: seconds - 1, through: 0, by: -1) {
                do { try await Task.sleep(until: deadline - .seconds(second), clock: .continuous) }
                catch { return false }
                if second > 0 {
                    self.countdownRemaining = second
                    self.countdownOverlay.update(seconds: second)
                }
            }
            return true
        }
        countdownTask = task
        let completed = await task.value
        countdownTask = nil
        countdownOverlay.hide()
        countdownRemaining = nil
        return completed && !task.isCancelled
    }

    private func startRecording() async {
        guard !isRecording, !isBusy else { return }
        isBusy = true
        defer {
            isBusy = false
            if !isRecording {
                if selectedFilter == nil { sourcePicker.deactivate() }
                restoreRecorderWindow()
            }
        }
        clearFeedback()

        if captureMicrophone, !(await AVCaptureDevice.requestAccess(for: .audio)) {
            errorMessage = "请在「系统设置 → 隐私与安全性 → 麦克风」允许mac录屏助手，再重试。"
            return
        }

        do {
            let captureSource = try await selectCaptureSource()
            if !usesDirectAudio && captureSource == nil { return }
            hideRecorderWindow()
            guard await runCountdown(region: captureSource?.1) else { return }

            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            let final = nextOutputURL()
            let partial = outputFolder
                .appendingPathComponent(".mac录屏助手-\(UUID().uuidString)")
                .appendingPathExtension(outputExtension)
            destination = final
            partialFile = partial

            if usesDirectAudio {
                let limit = durationLimit
                directAudio = try await Task.detached {
                    try DirectAudio(url: partial, limit: limit)
                }.value
            } else if let captureSource {
                let (filter, outlineRegion) = captureSource
                let config = makeConfiguration(filter: filter, region: outlineRegion)
                let video = captureVideo ? VideoSettings(width: config.width, height: config.height,
                                                          fps: fps, codec: codec, quality: quality) : nil
                let audioFormat = captureVideo ? (codec.isProRes ? .pcm : .aac) : audioChoice.codec
                let recorder = try Recorder(url: partial, video: video, audioFormat: audioFormat,
                                            systemAudio: config.capturesAudio, microphone: config.captureMicrophone,
                                            durationLimit: durationLimit)
                do {
                    try await engine.start(filter: filter, configuration: config, captureVideo: captureVideo, recorder: recorder)
                } catch {
                    if selectedFilter != nil { resetSelectedSource() }
                    throw error
                }
                if let outlineRegion { regionOutline.show(outlineRegion) }
            }
            let start = ContinuousClock.now
            recordingStart = start
            isRecording = true
            startTimers(from: start)
        } catch {
            discardPartial()
            errorMessage = "无法开始录制。\(error.localizedDescription)"
        }
    }

    private func startTimers(from start: ContinuousClock.Instant) {
        if durationLimit > 0 {
            let deadline = start + .seconds(durationLimit)
            autoStopTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                self?.autoStopTask = nil
                await self?.stopRecording()
            }
        }
        if directAudio != nil {
            meterTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard let self, let audio = self.directAudio else { return }
                    if audio.failure != 0 {
                        self.meterTask = nil
                        await self.stopRecording(reason: DirectAudio.AudioError.write(audio.failure))
                        return
                    }
                    self.peak = max(audio.peak, self.peak * 0.7)
                    do { try await Task.sleep(for: .milliseconds(100)) }
                    catch { return }
                }
            }
        }
    }

    func stopRecording(reason: Error? = nil) async {
        guard isRecording else { return }
        isBusy = true
        isRecording = false
        recordingStart = nil
        autoStopTask?.cancel()
        meterTask?.cancel()
        autoStopTask = nil
        meterTask = nil
        peak = 0
        regionOutline.hide()
        defer {
            if selectedFilter == nil { sourcePicker.deactivate() }
            isBusy = false
            restoreRecorderWindow()
        }

        let final: URL
        do {
            let captured: URL
            var hasSound = true
            if let directAudio {
                self.directAudio = nil
                let result = try await Task.detached { try directAudio.finish() }.value
                captured = result.url
                hasSound = result.containsSound
            } else {
                captured = try await engine.stop()
            }
            guard let destination else { throw SetupError(errorDescription: "找不到录制文件的保存位置。") }
            final = FileManager.default.fileExists(atPath: destination.path) ? nextOutputURL() : destination
            try FileManager.default.moveItem(at: captured, to: final)
            partialFile = nil
            self.destination = nil
            refreshRecent()
            status = hasSound ? nil : "这段录音没有检测到可闻的系统声音。"
            if let reason, (reason as NSError).code != SCStreamError.userStopped.rawValue {
                errorMessage = "录制提前结束，已保存已录内容。\(reason.localizedDescription)"
            }
        } catch {
            if let partialFile,
               ((try? partialFile.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 4096 {
                errorMessage = "无法完成保存。临时文件位于 \(partialFile.path)。\(error.localizedDescription)"
                self.partialFile = nil
                destination = nil
            } else {
                discardPartial()
                errorMessage = error.localizedDescription
            }
            return
        }

        do {
            try await openSavedRecordingInFinder(final)
            hiddenRecorderWindow = nil
        } catch {
            errorMessage = "录制文件已保存到「\(final.deletingLastPathComponent().path)」，但无法打开 Finder。\(error.localizedDescription)"
        }
    }

    private func openSavedRecordingInFinder(_ file: URL) async throws {
        let workspace = NSWorkspace.shared
        let folder = file.deletingLastPathComponent()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        if let finder = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder") {
            _ = try await workspace.open([folder], withApplicationAt: finder, configuration: configuration)
        } else {
            _ = try await workspace.open(folder, configuration: configuration)
        }
        workspace.activateFileViewerSelecting([file])
    }

    private func discardPartial() {
        if let partialFile { try? FileManager.default.removeItem(at: partialFile) }
        partialFile = nil
        destination = nil
    }

    private struct SetupError: LocalizedError {
        var errorDescription: String?
    }

    private func selectCaptureSource() async throws -> (SCContentFilter, ScreenRegion?)? {
        if usesDirectAudio { return nil }
        if let selectedFilter { return (selectedFilter, nil) }
        if !captureVideo && singleAppAudio {
            throw SetupError(errorDescription: "请先选择要内录的应用。")
        }

        let region = captureVideo ? validRegion : nil
        if captureVideo && region == nil {
            throw SetupError(errorDescription: "请重新选择要录制的区域。")
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            throw SetupError(errorDescription: Self.permissionMessage)
        }
        let displayID = region?.displayID ?? CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw SetupError(errorDescription: region == nil ? "找不到可用的显示器。" : "区域所在的显示器已不可用，请重新选择区域。")
        }
        let ownApp = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApp, exceptingWindows: [])
        return (filter, region)
    }

    private func chooseSystemSource(_ style: SCShareableContentStyle) async throws -> SCContentFilter? {
        selectingSource = true
        defer { selectingSource = false }
        return try await sourcePicker.choose(style)
    }

    private func makeConfiguration(filter: SCContentFilter, region: ScreenRegion?) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        if let region { config.sourceRect = region.rect }
        config.ignoreShadowsSingleWindow = filter.style == .window
        let size = region?.rect.size ?? filter.contentRect.size

        if captureVideo {
            let (width, height) = resolution.dimensions(size: size, scale: CGFloat(filter.pointPixelScale))
            let longestSide = max(width, height)
            let codecScale = codec == .h264 && longestSide > 4096 ? 4096.0 / Double(longestSide) : 1
            config.width = max(2, Int(Double(width) * codecScale) & ~1)
            config.height = max(2, Int(Double(height) * codecScale) & ~1)
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        } else {
            config.width = 64
            config.height = 64
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        }
        config.queueDepth = 6
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = showsCursor
        config.capturesAudio = !captureVideo || captureSystemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.captureMicrophone = captureMicrophone
        if captureMicrophone { config.microphoneCaptureDeviceID = selectedMicrophoneID }
        return config
    }

    private func nextOutputURL() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let kind = captureVideo ? "录屏" : "录音"
        let base = "mac录屏助手 \(kind) \(formatter.string(from: Date()))"
        var url = outputFolder.appendingPathComponent(base).appendingPathExtension(outputExtension)
        var index = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = outputFolder.appendingPathComponent("\(base) \(index)").appendingPathExtension(outputExtension)
            index += 1
        }
        return url
    }
}
