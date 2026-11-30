import AppKit
import SwiftUI

@MainActor
final class CountdownOverlay {
    private var panel: NSPanel?
    private var content: NSHostingView<CountdownView>?

    func show(seconds: Int, region: ScreenRegion?) {
        let regionScreen = region.flatMap { NSScreen.withDisplayID($0.displayID) }
        let pointer = NSEvent.mouseLocation
        guard let screen = regionScreen ?? NSScreen.screens.first(where: { $0.frame.contains(pointer) })
                ?? NSScreen.main else { return }

        let view = NSHostingView(rootView: CountdownView(seconds: seconds))
        let size = view.fittingSize
        let visible = screen.visibleFrame
        let target = regionScreen.flatMap { screen in region.map { screen.cocoaRect(fromTopLeft: $0.rect) } }
            ?? visible
        let frame = CGRect(
            x: min(max(target.midX - size.width / 2, visible.minX), visible.maxX - size.width),
            y: min(max(target.midY - size.height / 2, visible.minY), visible.maxY - size.height),
            width: size.width,
            height: size.height
        )
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.setFrame(frame, display: false)
        panel.title = "录制倒计时"
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
        self.panel = panel
        content = view
        panel.orderFrontRegardless()
    }

    func update(seconds: Int) {
        content?.rootView.seconds = seconds
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        content = nil
    }
}

private struct CountdownView: View {
    var seconds: Int

    var body: some View {
        Text(seconds.formatted())
            .font(.system(size: 65, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: 122, height: 122)
            .background(.black.opacity(0.66), in: .circle)
            .overlay(Circle().strokeBorder(.white.opacity(0.09)))
            .accessibilityLabel("录制将在 \(seconds) 秒后开始")
            .fixedSize()
    }
}
