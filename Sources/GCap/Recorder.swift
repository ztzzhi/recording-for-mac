import AVFoundation
import CoreMedia

enum VideoCodec: String, CaseIterable, Identifiable {
    case hevc = "HEVC (H.265)"
    case h264 = "H.264"
    case proRes422 = "ProRes 422"
    case proRes422HQ = "ProRes 422 HQ"

    var id: String { rawValue }
    var isProRes: Bool { self == .proRes422 || self == .proRes422HQ }

    var avCodec: AVVideoCodecType {
        switch self {
        case .hevc: .hevc
        case .h264: .h264
        case .proRes422: .proRes422
        case .proRes422HQ: .proRes422HQ
        }
    }
}

enum Quality: String, CaseIterable, Identifiable {
    case high = "High"
    case veryHigh = "Very High"
    case maximum = "Maximum"

    var id: String { rawValue }

    /// Target bits per pixel per frame. Screen content is mostly sharp edges
    /// and text, so these are deliberately generous.
    var bitsPerPixel: Double {
        switch self {
        case .high: 0.1
        case .veryHigh: 0.2
        case .maximum: 0.4
        }
    }

    func bitrate(width: Int, height: Int, fps: Int) -> Int {
        Int(Double(width * height * fps) * bitsPerPixel)
    }
}

enum RecorderError: LocalizedError {
    case noFrames
    case writer(Error?)
    case unsupported

    var errorDescription: String? {
        switch self {
        case .noFrames: "没有录到画面或声音，请确认录制来源后重试。"
        case .writer(let e): "写入录制文件失败。\(e?.localizedDescription ?? "请检查保存位置和可用空间。")"
        case .unsupported: "当前编码与录制来源不兼容，请降低分辨率或更换编码。"
        }
    }
}

enum AudioFormat: String, CaseIterable, Identifiable {
    case aac = "AAC 256 kbps"
    case appleLossless = "Apple Lossless"
    case pcm = "24-bit PCM"

    var id: String { rawValue }

    /// The choices offered for audio-only recordings (.m4a can't hold PCM).
    static let audioOnlyChoices: [AudioFormat] = [.aac, .appleLossless]
}

struct VideoSettings {
    var width: Int
    var height: Int
    var fps: Int
    var codec: VideoCodec
    var quality: Quality
}

/// Writes ScreenCaptureKit sample buffers to a .mov file, or an .m4a file when there's no video.
/// Not thread safe: every call must come from the same serial queue.
final class Recorder {
    enum AudioSource { case system, microphone }

    let url: URL
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput?
    private let systemAudioInput: AVAssetWriterInput?
    private let micInput: AVAssetWriterInput?
    private var sessionStart: CMTime?
    private let durationLimit: CMTime?
    private var deadline: CMTime? { sessionStart.flatMap { start in durationLimit.map { start + $0 } } }
    private var lastVideo: CMSampleBuffer?
    private var lastVideoTime = CMTime.invalid

    static func fileExtension(hasVideo: Bool) -> String { hasVideo ? "mov" : "m4a" }

    init(url: URL, video: VideoSettings?, audioFormat: AudioFormat, systemAudio: Bool, microphone: Bool,
         durationLimit: Int = 0) throws {
        self.url = url
        self.durationLimit = durationLimit > 0 ? CMTime(value: Int64(durationLimit), timescale: 1) : nil
        writer = try AVAssetWriter(outputURL: url, fileType: video == nil ? .m4a : .mov)

        if let video {
            var videoSettings: [String: Any] = [
                AVVideoCodecKey: video.codec.avCodec,
                AVVideoWidthKey: video.width,
                AVVideoHeightKey: video.height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ]
            if !video.codec.isProRes {
                var props: [String: Any] = [
                    AVVideoAverageBitRateKey: video.quality.bitrate(width: video.width, height: video.height, fps: video.fps),
                    AVVideoExpectedSourceFrameRateKey: video.fps,
                    AVVideoMaxKeyFrameIntervalKey: video.fps * 2,
                ]
                if video.codec == .h264 {
                    props[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
                }
                videoSettings[AVVideoCompressionPropertiesKey] = props
            }
            guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
                throw RecorderError.unsupported
            }
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecorderError.unsupported }
            writer.add(input)
            videoInput = input
        } else {
            videoInput = nil
        }

        systemAudioInput = systemAudio ? Self.makeAudioInput(channels: 2, format: audioFormat) : nil
        micInput = microphone ? Self.makeAudioInput(channels: 1, format: audioFormat) : nil
        for input in [systemAudioInput, micInput].compactMap({ $0 }) {
            guard writer.canAdd(input) else { throw RecorderError.unsupported }
            writer.add(input)
        }

        guard writer.startWriting() else { throw RecorderError.writer(writer.error) }
    }

    private static func makeAudioInput(channels: Int, format: AudioFormat) -> AVAssetWriterInput {
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        let layoutData = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
        var settings: [String: Any] = [
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: channels,
            AVChannelLayoutKey: layoutData,
        ]
        switch format {
        case .pcm:
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 24
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = false
            settings[AVLinearPCMIsNonInterleaved] = false
        case .appleLossless:
            settings[AVFormatIDKey] = kAudioFormatAppleLossless
            settings[AVEncoderBitDepthHintKey] = 24
        case .aac:
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            settings[AVEncoderBitRateKey] = channels == 1 ? 128_000 : 256_000
        }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        return input
    }

    func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        guard writer.status == .writing, let videoInput else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if sessionStart == nil {
            writer.startSession(atSourceTime: pts)
            sessionStart = pts
        }
        if let deadline, pts >= deadline { return }
        guard videoInput.isReadyForMoreMediaData, pts > lastVideoTime || !lastVideoTime.isValid else { return }
        if videoInput.append(sampleBuffer) {
            lastVideo = sampleBuffer
            lastVideoTime = pts
        }
    }

    func appendAudio(_ sampleBuffer: CMSampleBuffer, from source: AudioSource) {
        guard writer.status == .writing else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        // With video, the first frame starts the session; without, the first audio does.
        if videoInput == nil && sessionStart == nil {
            writer.startSession(atSourceTime: pts)
            sessionStart = pts
        }
        if let deadline, pts >= deadline { return }
        guard let start = sessionStart, pts >= start,
              let input = source == .system ? systemAudioInput : micInput,
              input.isReadyForMoreMediaData else { return }
        input.append(sampleBuffer)
    }

    func finish(stoppedAt: CMTime = CMClockGetTime(CMClockGetHostTimeClock()),
                completion: @escaping (Result<URL, Error>) -> Void) {
        guard let sessionStart else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            completion(.failure(RecorderError.noFrames))
            return
        }

        // ScreenCaptureKit only delivers frames when something changes, so
        // repeat the last frame at "now" to make the video run to the end.
        let end = max(sessionStart, min(stoppedAt, deadline ?? stoppedAt))
        if let videoInput, let last = lastVideo, end > lastVideoTime, videoInput.isReadyForMoreMediaData {
            var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: end, decodeTimeStamp: .invalid)
            var copy: CMSampleBuffer?
            CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: last, sampleTimingEntryCount: 1,
                                                  sampleTimingArray: &timing, sampleBufferOut: &copy)
            if let copy { videoInput.append(copy) }
        }
        lastVideo = nil

        if videoInput != nil || deadline != nil {
            writer.endSession(atSourceTime: end)
        }
        videoInput?.markAsFinished()
        systemAudioInput?.markAsFinished()
        micInput?.markAsFinished()
        writer.finishWriting { [writer, url] in
            if writer.status == .completed {
                completion(.success(url))
            } else {
                completion(.failure(RecorderError.writer(writer.error)))
            }
        }
    }
}
