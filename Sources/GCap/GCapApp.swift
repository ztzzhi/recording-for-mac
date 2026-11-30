import SwiftUI

@main
struct GCapApp: App {
    static let mainWindowID = "recording-workspace"
    static let appTitle = "mac录屏助手"
    @StateObject private var state = AppState()
    @NSApplicationDelegateAdaptor(AppLifecycle.self) private var lifecycle

    var body: some Scene {
        Window(Self.appTitle, id: Self.mainWindowID) {
            ContentView()
                .environmentObject(state)
                .onAppear { lifecycle.state = state }
        }
        .defaultSize(width: 742, height: 428)
        .defaultLaunchBehavior(.presented)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("录制") {
                Button(state.primaryActionTitle) {
                    Task { await state.performPrimaryAction() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!state.canUsePrimaryAction)
                Button("打开保存目录") { state.revealFolder() }
            }
        }

        MenuBarExtra {
            RecordingMenu().environmentObject(state)
        } label: {
            Image(systemName: state.isRecording ? "record.circle.fill" : "record.circle")
                .symbolRenderingMode(state.isRecording ? .multicolor : .monochrome)
        }
    }
}

@MainActor
final class AppLifecycle: NSObject, NSApplicationDelegate {
    weak var state: AppState?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let state else { return .terminateNow }
        if state.isRecording {
            Task {
                await state.stopRecording()
                if let error = state.errorMessage {
                    let alert = NSAlert()
                    alert.messageText = "保存录制时出现问题"
                    alert.informativeText = error
                    alert.runModal()
                    sender.reply(toApplicationShouldTerminate: false)
                } else {
                    sender.reply(toApplicationShouldTerminate: true)
                }
            }
            return .terminateLater
        }
        return state.isBusy ? .terminateCancel : .terminateNow
    }
}

private struct RecordingMenu: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if state.isRecording || state.selectingSource || state.countdownRemaining != nil {
            Button(state.primaryActionTitle) {
                Task { await state.performPrimaryAction() }
            }
            Divider()
        }
        Button("打开mac录屏助手") {
            openWindow(id: GCapApp.mainWindowID)
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("打开保存目录") { state.revealFolder() }
        Divider()
        Button("退出mac录屏助手") { NSApp.terminate(nil) }
    }
}
