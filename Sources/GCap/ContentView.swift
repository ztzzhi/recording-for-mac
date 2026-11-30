import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var panels = Panels()

    private final class Panels: ObservableObject {
        @Published var showsQuality = false
        @Published var showsRecent = false
    }

    private var theme: RecorderTheme { RecorderTheme(isDark: colorScheme == .dark) }
    private var controlsLocked: Bool { state.isBusy || state.isRecording }

    var body: some View {
        VStack(spacing: 15) {
            header
            ScrollView {
                HStack(alignment: .top, spacing: 18) {
                    formSection {
                        if state.captureVideo { videoControls } else { audioControls }
                        fileControls
                    }
                    formSection { timingControls }
                        .padding(14)
                        .frame(width: 223)
                        .background(theme.inset, in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(theme.border.opacity(0.65)).allowsHitTesting(false))
                }
                .padding(17)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(theme.panel.opacity(0.88), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(theme.border.opacity(0.75)).allowsHitTesting(false))
            VStack(alignment: .leading, spacing: 9) {
                feedback
                transport
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 11)
            .background(theme.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.border).allowsHitTesting(false))
            .shadow(color: theme.shadow, radius: 10, y: 4)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
        .frame(minWidth: 675, idealWidth: 742, minHeight: 402, idealHeight: 428)
        .background { theme.background.ignoresSafeArea() }
        .tint(theme.accent)
        .sheet(isPresented: Binding(get: { state.galleryKind != nil }, set: { presented in
            if !presented { state.closeGallery() }
        })) {
            if let kind = state.galleryKind {
                VideoSourceGallery(kind: kind, audioOnly: !state.captureVideo, onSelect: state.acceptGallerySource,
                                   onCancel: state.closeGallery, onPermissions: state.openPermissions) {
                    Task { await state.useSystemPickerFromGallery() }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            Text("Mac录屏助手")
                .font(.system(size: 22, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 3) {
                modeButton("录屏", icon: "display", video: true)
                modeButton("电脑内录", icon: "waveform", video: false)
            }
            .padding(3)
            .background(theme.panel.opacity(0.86), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.border.opacity(0.7)))
            .disabled(controlsLocked)
        }
        .padding(.horizontal, 7)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func modeButton(_ title: String, icon: String, video: Bool) -> some View {
        let active = state.captureVideo == video
        return Button {
            state.setMode(video: video)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? .white : theme.muted)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background {
                    if active { RoundedRectangle(cornerRadius: 9).fill(theme.action) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func formSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var videoControls: some View {
        Group {
            sectionTitle("录制来源", icon: "display")
            HStack(spacing: 8) {
                sourceButton(.display, icon: "display")
                sourceButton(.window, icon: "macwindow")
                sourceButton(.application, icon: "square.grid.2x2")
                sourceButton(.region, icon: "viewfinder")
            }
            sourceSelectionRow(
                prompt: state.sourceKind == .region ? "拖选要录制的范围" :
                    "选择要录制的\(state.sourceKind == .display ? "屏幕" : state.sourceKind.rawValue)",
                editTitle: state.sourceKind == .region ? "调整区域" : "更改来源"
            )
            HStack(spacing: 8) {
                Toggle(isOn: $state.captureSystemAudio) { Label("系统声音", systemImage: "speaker.wave.2") }
                    .help("录制电脑播放的声音")
                microphoneToggle
                Toggle(isOn: $state.showsCursor) { Label("指针", systemImage: "cursorarrow") }
                    .help("在录屏中显示鼠标指针")
            }
            .toggleStyle(RecorderToggleStyle(theme: theme))
            if state.captureMicrophone { microphonePicker }
            if state.captureSystemAudio && state.captureMicrophone {
                note("系统声音和麦克风分别保存为独立音轨。")
            }
        }
        .disabled(controlsLocked)
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label {
            Text(title).font(.system(size: 15, weight: .semibold))
        } icon: {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.accent)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func sourceButton(_ kind: SourceKind, icon: String) -> some View {
        sourceTile(kind.rawValue, icon: icon, active: state.sourceKind == kind) {
            state.sourceKind = kind
        }
    }

    private func sourceTile(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(active ? theme.accent : theme.muted)
                Text(title).font(.subheadline.weight(active ? .semibold : .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(active ? theme.selected : theme.control, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? theme.accent : theme.border,
                                                                   lineWidth: active ? 1.35 : 1))
            .overlay(alignment: .topTrailing) {
                if active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(theme.action, in: Circle())
                        .overlay(Circle().strokeBorder(theme.panel, lineWidth: 1))
                        .offset(x: 3, y: -3)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var audioControls: some View {
        Group {
            sectionTitle("声音来源", icon: "waveform")
            HStack(spacing: 8) {
                sourceTile("整机声音", icon: "speaker.wave.2", active: !state.singleAppAudio) {
                    state.setAudioScope(singleApp: false)
                }
                sourceTile("指定应用", icon: "square.grid.2x2", active: state.singleAppAudio) {
                    state.setAudioScope(singleApp: true)
                }
            }

            if state.singleAppAudio {
                sourceSelectionRow(prompt: "选择要内录的应用", editTitle: "更改应用")
            } else {
                Text("录制电脑正在播放的声音。")
                    .font(.subheadline)
                    .foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
                    .padding(.horizontal, 10)
                    .background(theme.control, in: RoundedRectangle(cornerRadius: 9))
            }

            HStack(spacing: 12) {
                Picker("格式", selection: $state.audioChoice) {
                    ForEach(AudioChoice.allCases.filter { $0 != .wave || (!state.singleAppAudio && !state.captureMicrophone) }) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .fixedSize()
                microphoneToggle
                    .toggleStyle(RecorderToggleStyle(theme: theme))
                Spacer(minLength: 0)
            }
            if state.captureMicrophone {
                microphonePicker
                note("系统声音和麦克风分别保存为独立音轨。")
            }
        }
        .disabled(controlsLocked)
    }

    private func sourceSelectionRow(prompt: String, editTitle: String) -> some View {
        HStack(spacing: 8) {
            let description = state.selectedSourceDescription
            Label(description ?? prompt, systemImage: description == nil ? "viewfinder" : "checkmark.circle")
                .foregroundStyle(description == nil ? theme.muted : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(description ?? prompt)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
                .background(theme.control, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
            Button {
                Task { await state.chooseSource() }
            } label: {
                Label(state.hasSelectedSource ? editTitle : state.chooseSourceTitle,
                      systemImage: state.hasSelectedSource ? "slider.horizontal.3" : "plus")
                    .fontWeight(.medium)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(minHeight: 33)
                    .background(description == nil ? theme.selected : theme.control,
                                in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.accent)
        }
        .font(.subheadline)
    }

    private var microphoneToggle: some View {
        Toggle(isOn: Binding(get: { state.captureMicrophone }, set: state.setMicrophone)) {
            Label("麦克风", systemImage: "mic")
        }
    }

    private var microphonePicker: some View {
        Picker("输入设备", selection: $state.selectedMicrophoneID) {
            if state.microphones.isEmpty { Text("系统默认").tag(String?.none) }
            ForEach(state.microphones, id: \.uniqueID) { mic in
                Text(mic.localizedName).tag(Optional(mic.uniqueID))
            }
        }
    }

    private var timingControls: some View {
        Group {
            sectionTitle("录制时间", icon: "clock")
            Rectangle().fill(theme.border).frame(height: 1)
            timingMenu("开始倒计时", icon: "timer", options: [(0, "立即"), (3, "3 秒"), (5, "5 秒"), (10, "10 秒")],
                       selection: $state.countdown)
            timingMenu("自动停止", icon: "stop.circle", options: [(0, "手动停止"), (20, "20 秒"), (60, "1 分钟"), (300, "5 分钟"), (900, "15 分钟")],
                       selection: $state.durationLimit)
            if state.captureVideo {
                Rectangle().fill(theme.border).frame(height: 1)
                Button {
                    panels.showsQuality.toggle()
                } label: {
                    HStack {
                        Label("画质与编码", systemImage: "slider.horizontal.3")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(theme.muted)
                    .frame(minHeight: 25)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $panels.showsQuality, arrowEdge: .trailing) { qualitySettings }
            }
        }
        .disabled(controlsLocked)
    }

    private func timingMenu(_ title: String, icon: String, options: [(Int, String)], selection: Binding<Int>) -> some View {
        let value = options.first { $0.0 == selection.wrappedValue }?.1 ?? ""
        return HStack(spacing: 6) {
            Label {
                Text(title).fixedSize()
            } icon: {
                Image(systemName: icon).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 4)
            Menu {
                ForEach(options, id: \.0) { option in
                    Button {
                        selection.wrappedValue = option.0
                    } label: {
                        if option.0 == selection.wrappedValue { Label(option.1, systemImage: "checkmark") }
                        else { Text(option.1) }
                    }
                }
            } label: {
                Text(value).font(.subheadline.weight(.medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .frame(minWidth: 75, minHeight: 30, alignment: .trailing)
            .background(theme.panel, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
        .font(.subheadline)
    }

    private var qualitySettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("画质与编码").font(.headline)
            Picker("分辨率", selection: $state.resolution) {
                ForEach(Resolution.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("帧率", selection: $state.fps) {
                Text("30 fps").tag(30)
                Text("60 fps").tag(60)
            }
            Picker("编码", selection: $state.codec) {
                ForEach(VideoCodec.allCases) { Text($0.rawValue).tag($0) }
            }
            if state.codec.isProRes {
                note("ProRes 适合剪辑，文件会更大。")
            } else {
                Picker("画质", selection: $state.quality) {
                    Text("高").tag(Quality.high)
                    Text("很高").tag(Quality.veryHigh)
                    Text("最高").tag(Quality.maximum)
                }
            }
        }
        .padding(17)
        .frame(width: 250)
        .background(theme.panel)
        .disabled(controlsLocked)
    }

    private var fileControls: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder").foregroundStyle(theme.muted)
                .accessibilityHidden(true)
            Text("保存到").foregroundStyle(theme.muted).fixedSize()
            Button {
                chooseFolder()
            } label: {
                HStack(spacing: 7) {
                    Text(state.outputFolder.lastPathComponent)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 5)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.muted)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 33)
                .background(theme.control, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
            }
            .disabled(controlsLocked)
            .accessibilityLabel("更改保存目录")
            .accessibilityValue(state.outputFolder.lastPathComponent)
            .help(state.outputFolder.path)
            fileButton("打开保存目录", icon: "folder") { state.revealFolder() }
            fileButton("最近录制", icon: "clock.arrow.circlepath") { panels.showsRecent.toggle() }
                .popover(isPresented: $panels.showsRecent, arrowEdge: .bottom) { recentFiles }
        }
        .font(.subheadline)
        .buttonStyle(.plain)
    }

    private func fileButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .foregroundStyle(theme.muted)
                .frame(width: 33, height: 33)
                .background(theme.control, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
        }
        .accessibilityLabel(title)
        .help(title)
    }

    private var recentFiles: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("最近录制").font(.headline)
            if state.recent.isEmpty { note("保存的录制会显示在这里。") }
            ForEach(state.recent, id: \.self) { url in
                HStack {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label(url.lastPathComponent, systemImage: url.pathExtension == "mov" ? "film" : "waveform")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                    .help("在 Finder 中显示")
                    .accessibilityLabel("在 Finder 中显示 \(url.lastPathComponent)")
                }
            }
        }
        .padding(15)
        .frame(width: 340, alignment: .leading)
        .background(theme.panel)
    }

    private var transport: some View {
        HStack(spacing: 12) {
            timer
                .font(.system(size: 31, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.isRecording ? Color(nsColor: .systemRed) : theme.accent)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(transportStatus)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.muted)
                }
                if state.usesDirectAudio { meter }
            }
            Spacer(minLength: 0)
            if state.canUsePrimaryAction && state.countdownRemaining == nil && !state.selectingSource {
                Text("⇧⌘R").font(.caption.weight(.medium)).foregroundStyle(theme.muted)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(theme.inset, in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
            }
            Button {
                Task { await state.performPrimaryAction() }
            } label: {
                Label(state.primaryActionTitle, systemImage: actionIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(minWidth: 126)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 13)
            }
            .buttonStyle(RecorderActionStyle(theme: theme))
            .disabled(!state.canUsePrimaryAction)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var transportStatus: String {
        if state.selectingSource { return "等待确认来源" }
        if state.countdownRemaining != nil { return "开始倒计时" }
        if state.isRecording { return state.durationLimit > 0 ? "距自动停止" : "录制中" }
        if state.isBusy { return "处理中" }
        if !state.hasSelectedSource { return "请先选择录制来源" }
        return "准备就绪"
    }

    private var actionIcon: String {
        if state.isRecording { return "stop.fill" }
        if state.selectingSource || state.countdownRemaining != nil { return "xmark" }
        return "record.circle"
    }

    @ViewBuilder
    private var timer: some View {
        if let seconds = state.countdownRemaining {
            Text(formatTime(Int64(seconds)))
        } else if let start = state.recordingStart {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let elapsed = max(0, start.duration(to: .now).components.seconds)
                let seconds = state.durationLimit > 0 ? max(0, Int64(state.durationLimit) - elapsed) : elapsed
                Text(formatTime(seconds))
            }
        } else {
            Text("00:00")
        }
    }

    private func formatTime(_ seconds: Int64) -> String {
        if seconds >= 3600 {
            return String(format: "%lld:%02lld:%02lld", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02lld:%02lld", seconds / 60, seconds % 60)
    }

    private var meter: some View {
        HStack(spacing: 2) {
            ForEach(0..<14) { index in
                let normalized = pow(max(0, state.peak), 0.42)
                Capsule()
                    .fill(normalized * 14 > Double(index) ? theme.accent : theme.border)
                    .frame(width: 4, height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("系统音量")
        .accessibilityValue("\(Int(state.peak * 100))%")
    }

    @ViewBuilder
    private var feedback: some View {
        if let error = state.errorMessage {
            HStack(spacing: 6) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if error.contains("权限") || error.contains("隐私与安全性") {
                    Button("打开隐私设置") { state.openPermissions() }.buttonStyle(.link)
                }
            }
        } else if let status = state.status {
            Label(status, systemImage: "speaker.slash").font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = state.outputFolder
        panel.prompt = "选择"
        if panel.runModal() == .OK, let url = panel.url { state.setOutputFolder(url) }
    }
}

private struct RecorderToggleStyle: ToggleStyle {
    let theme: RecorderTheme

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                configuration.label.labelStyle(RecorderOptionLabelStyle(tint: configuration.isOn ? theme.accent : theme.muted))
                Spacer(minLength: 2)
                Capsule()
                    .fill(configuration.isOn ? AnyShapeStyle(theme.action) : AnyShapeStyle(theme.border))
                    .frame(width: 27, height: 15)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 11, height: 11).padding(2)
                    }
                    .accessibilityHidden(true)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .frame(height: 35)
            .background(configuration.isOn ? theme.inset : theme.control, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "已开启" : "已关闭")
    }
}

private struct RecorderOptionLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint)
            configuration.title.fixedSize()
        }
    }
}
