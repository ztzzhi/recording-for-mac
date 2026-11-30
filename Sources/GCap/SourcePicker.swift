import ScreenCaptureKit

@MainActor
final class SourcePicker: NSObject, SCContentSharingPickerObserver {
    private let picker = SCContentSharingPicker.shared
    private var active = false
    private var selection: CheckedContinuation<SCContentFilter?, Error>?

    func choose(_ style: SCShareableContentStyle) async throws -> SCContentFilter? {
        var config = SCContentSharingPickerConfiguration()
        switch style {
        case .window: config.allowedPickerModes = [.singleWindow]
        case .application: config.allowedPickerModes = [.singleApplication]
        default: config.allowedPickerModes = [.singleDisplay]
        }
        config.allowsChangingSelectedContent = false
        if let id = Bundle.main.bundleIdentifier { config.excludedBundleIDs = [id] }
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        active = true
        return try await withCheckedThrowingContinuation { continuation in
            selection = continuation
            picker.present(using: style)
        }
    }

    func cancel() {
        finish(.success(nil))
        deactivate()
    }

    func deactivate() {
        guard active else { return }
        active = false
        picker.remove(self)
        picker.isActive = false
    }

    private func finish(_ result: Result<SCContentFilter?, Error>) {
        let continuation = selection
        selection = nil
        continuation?.resume(with: result)
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in finish(.success(nil)) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter,
                                         for stream: SCStream?) {
        guard stream == nil else { return }
        Task { @MainActor in finish(.success(filter)) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in finish(.failure(error)) }
    }
}
