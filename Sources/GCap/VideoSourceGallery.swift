import AppKit
import ScreenCaptureKit
import SwiftUI

struct VideoSourceGalleryItem: Identifiable {
    enum Target {
        case window(SCWindow)
        case application(SCRunningApplication, SCDisplay)
    }

    let id: String
    let title: String
    let subtitle: String
    let icon: NSImage?
    let previewWindow: SCWindow
    let target: Target

    var captureFilter: SCContentFilter {
        switch target {
        case .window(let window):
            return SCContentFilter(desktopIndependentWindow: window)
        case .application(let app, let display):
            return SCContentFilter(display: display, including: [app], exceptingWindows: [])
        }
    }
}

@MainActor
private final class GalleryModel: ObservableObject {
    @Published var query = ""
    @Published var selectedID: String?
    @Published var revision = 0
    @Published private(set) var items: [VideoSourceGalleryItem] = []
    @Published private(set) var previews: [String: CGImage] = [:]
    @Published private(set) var isLoading = true
    @Published private(set) var failed = false

    var visibleItems: [VideoSourceGalleryItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return items }
        return items.filter { $0.title.localizedStandardContains(term) || $0.subtitle.localizedStandardContains(term) }
    }

    var selected: VideoSourceGalleryItem? { visibleItems.first { $0.id == selectedID } }

    func load(kind: SourceKind, audioOnly: Bool) async {
        isLoading = true
        failed = false
        items = []
        previews = [:]
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard !Task.isCancelled else { return }
            let windows = content.windows.filter {
                $0.isOnScreen && $0.windowLayer == 0 && $0.frame.width >= 40 && $0.frame.height >= 40 &&
                    $0.owningApplication.map { $0.processID != ProcessInfo.processInfo.processIdentifier &&
                        $0.bundleIdentifier != Bundle.main.bundleIdentifier } == true
            }
            items = kind == .window ? windowItems(windows) :
                applicationItems(windows, displays: content.displays, audioOnly: audioOnly)
            if !items.contains(where: { $0.id == selectedID }) { selectedID = nil }
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
        isLoading = false
    }

    func loadPreview(for item: VideoSourceGalleryItem, revision: Int) async {
        guard previews[item.id] == nil else { return }
        let window = item.previewWindow
        let scale = min(360 / window.frame.width, 204 / window.frame.height)
        let config = SCStreamConfiguration()
        config.width = max(2, Int(window.frame.width * scale) & ~1)
        config.height = max(2, Int(window.frame.height * scale) & ~1)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              !Task.isCancelled, revision == self.revision else { return }
        previews[item.id] = image
    }

    private func windowItems(_ windows: [SCWindow]) -> [VideoSourceGalleryItem] {
        windows.compactMap { window in
            guard let app = window.owningApplication else { return nil }
            let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            return VideoSourceGalleryItem(
                id: "window-\(window.windowID)", title: title.flatMap { $0.isEmpty ? nil : $0 } ?? app.applicationName,
                subtitle: app.applicationName, icon: NSRunningApplication(processIdentifier: app.processID)?.icon,
                previewWindow: window, target: .window(window)
            )
        }
    }

    private func applicationItems(_ windows: [SCWindow], displays: [SCDisplay],
                                  audioOnly: Bool) -> [VideoSourceGalleryItem] {
        let groups = Dictionary(grouping: windows) { $0.owningApplication?.processID }
        return groups.values.flatMap { windows -> [VideoSourceGalleryItem] in
            guard let app = windows.first?.owningApplication else { return [] }
            let icon = NSRunningApplication(processIdentifier: app.processID)?.icon
            let sources: [VideoSourceGalleryItem] = displays.compactMap { display in
                let onDisplay = windows.filter { window in
                    let overlap = display.frame.intersection(window.frame)
                    return !overlap.isNull && overlap.width >= 32 && overlap.height >= 32
                }
                guard let preview = onDisplay.first else { return nil }
                let count = "\(audioOnly ? windows.count : onDisplay.count) 个窗口"
                let name = NSScreen.withDisplayID(display.displayID)?.localizedName
                return VideoSourceGalleryItem(
                    id: "app-\(app.processID)-\(display.displayID)", title: app.applicationName,
                    subtitle: !audioOnly && displays.count > 1 ? [count, name].compactMap { $0 }.joined(separator: " · ") : count,
                    icon: icon, previewWindow: preview, target: .application(app, display)
                )
            }
            return audioOnly ? Array(sources.prefix(1)) : sources
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

struct VideoSourceGallery: View {
    @Environment(\.colorScheme) private var colorScheme
    let kind: SourceKind
    let audioOnly: Bool
    let onSelect: (VideoSourceGalleryItem) -> Void
    let onCancel: () -> Void
    let onPermissions: () -> Void
    let onSystemPicker: () -> Void

    @StateObject private var model = GalleryModel()
    private var theme: RecorderTheme { RecorderTheme(isDark: colorScheme == .dark) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 3)
    private var isWindow: Bool { kind == .window }
    private var category: String { isWindow ? "窗口" : "应用" }
    private var description: String {
        if audioOnly { return "仅录制该应用播放的声音" }
        return isWindow ? "仅录制选中的窗口" : "录制应用在所选显示器上的窗口"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline) {
                    Label("选择录制\(category)", systemImage: isWindow ? "macwindow" : "square.grid.2x2")
                        .font(.title2.weight(.semibold))
                        .symbolRenderingMode(.monochrome)
                    Spacer()
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                }
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField("搜索\(category)", text: $model.query)
                            .textFieldStyle(.plain)
                        if !model.query.isEmpty {
                            Button {
                                model.query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索")
                        }
                    }
                    .padding(7)
                    .background(theme.control, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border).allowsHitTesting(false))
                    Button {
                        model.revision += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.isLoading)
                    .accessibilityLabel("刷新")
                    .help("刷新列表")
                }
            }
            .padding(.horizontal, 17)
            .padding(.top, 17)
            .padding(.bottom, 12)
            Divider()

            gallery
                .frame(height: 275)

            Divider()
            HStack(spacing: 9) {
                Button("使用系统选择器", action: onSystemPicker)
                    .buttonStyle(.borderless)
                Spacer()
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction)
                Button {
                    if let selected = model.selected { onSelect(selected) }
                } label: {
                    Text("确认来源").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 13).padding(.vertical, 7)
                }
                .buttonStyle(RecorderActionStyle(theme: theme))
                .keyboardShortcut(.defaultAction)
                .disabled(model.selected == nil)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 11)
        }
        .frame(width: 560)
        .background(theme.panel)
        .task(id: model.revision) { await model.load(kind: kind, audioOnly: audioOnly) }
    }

    @ViewBuilder
    private var gallery: some View {
        if model.isLoading {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在查找可录制的\(category)…").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.failed {
            VStack(spacing: 9) {
                Label("无法读取录制来源", systemImage: "rectangle.badge.exclamationmark")
                    .font(.headline)
                Text("允许屏幕录制权限后，再刷新列表。")
                    .foregroundStyle(.secondary)
                Button("打开隐私设置", action: onPermissions)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.visibleItems.isEmpty {
            VStack(spacing: 7) {
                Text(model.items.isEmpty ? "没有找到可录制的\(category)" : "没有匹配的结果")
                    .font(.headline)
                Text(model.items.isEmpty ? "打开要录制的窗口后，点刷新。" : "试试窗口标题或应用名称。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(model.visibleItems) { item in
                        card(item)
                            .task(id: model.revision) { await model.loadPreview(for: item, revision: model.revision) }
                    }
                }
                .padding(13)
            }
        }
    }

    private func card(_ item: VideoSourceGalleryItem) -> some View {
        let selected = model.selectedID == item.id
        return Button {
            model.selectedID = item.id
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(theme.inset)
                        .overlay {
                            if let preview = model.previews[item.id] {
                                Image(decorative: preview, scale: 1)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(2)
                            } else if let icon = item.icon {
                                Image(nsImage: icon).resizable().scaledToFit().frame(width: 38, height: 38)
                            } else {
                                Image(systemName: isWindow ? "macwindow" : "square.grid.2x2")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(theme.action, in: Circle())
                            .padding(6)
                    }
                }
                .frame(height: 77)
                .clipped()
                HStack(spacing: 5) {
                    if let icon = item.icon {
                        Image(nsImage: icon)
                            .resizable().scaledToFit().frame(width: 14, height: 14)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.subheadline.weight(.medium))
                        Text(item.subtitle).font(.caption).foregroundStyle(theme.muted)
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? theme.selected : theme.control,
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
                selected ? theme.accent : theme.border, lineWidth: selected ? 1.5 : 1
            ))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .help(item.title)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
