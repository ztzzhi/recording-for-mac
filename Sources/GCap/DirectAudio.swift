import AudioTap
import Foundation

/// Owns the Core Audio tap for WAV recordings. The controller reads its level and
/// finishes it from the main actor. The Core Audio callback runs on its own queue.
final class DirectAudio: @unchecked Sendable {
    private var handle: OpaquePointer?
    let url: URL

    init(url: URL, limit: Int) throws {
        self.url = url
        var status: Int32 = 0
        guard let handle = url.withUnsafeFileSystemRepresentation({ path in
            path.flatMap { recAudioStart($0, Double(limit), &status) }
        }) else {
            throw AudioError.start(status)
        }
        self.handle = handle
    }

    var peak: Double { handle.map { Double(recAudioLevel($0)) } ?? 0 }
    var failure: Int32 { handle.map { recAudioError($0) } ?? 0 }

    func finish() throws -> (url: URL, containsSound: Bool) {
        guard let handle else { throw AudioError.empty }
        self.handle = nil
        var frames: UInt64 = 0
        var containsSound = false
        let error = recAudioFinish(handle, &frames, &containsSound)
        if error != 0 { throw AudioError.write(error) }
        guard frames > 0 else { throw AudioError.empty }
        return (url, containsSound)
    }

    deinit {
        if let handle {
            var frames: UInt64 = 0
            var containsSound = false
            recAudioFinish(handle, &frames, &containsSound)
        }
    }

    enum AudioError: LocalizedError {
        case start(Int32), write(Int32), empty
        var errorDescription: String? {
            switch self {
            case .start(let code):
                "无法启动系统内录（\(code)）。请在「隐私与安全性 → 屏幕与系统音频录制」检查mac录屏助手的权限，然后重试。"
            case .write(let code):
                "写入 WAV 失败（\(code)）。请检查录制目录和剩余磁盘空间。"
            case .empty:
                "没有收到系统声音。请确认mac录屏助手有系统音频权限，并在播放声音后重试。"
            }
        }
    }
}
