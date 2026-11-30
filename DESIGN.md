# recording-for-mac 设计说明

应用以 Swift 和 SwiftUI 实现，面向运行 macOS 15 或更新版本的 Apple 芯片 Mac。界面和录制均在本地运行。

## 模块

| 模块 | 职责 |
| :--- | :--- |
| `ContentView`、`RecorderTheme` | 主窗口、录制与内录设置、系统明暗外观 |
| `SourcePicker`、`VideoSourceGallery` | 系统来源选择器以及带缩略图和搜索的窗口、应用选择器 |
| `RegionEditor` | 拖选、缩放、像素尺寸、比例预设和录制边框 |
| `AppState`、`CountdownOverlay` | 选源、开始倒计时、自动停止、保存与 Finder 定位 |
| `CaptureEngine`、`Recorder` | ScreenCaptureKit 采样和 AVAssetWriter 写入，视频、系统声音和麦克风分轨 |
| `DirectAudio`、`AudioTap` | Core Audio 直采整机声音，保存为无损立体声 WAV |

## 保存流程

确认来源后才开始倒计时。倒计时结束后启动采样并写入同一目录下的临时文件。停止录制时先完成写入，再把文件移动到最终文件名。写入成功后，应用会打开实际保存目录并在 Finder 中选中新文件。若保存失败但临时文件仍有录制内容，界面会显示它的位置。

应用保留现有的 `local.shilu.gcap` Bundle ID，以沿用现有录屏权限和偏好设置。构建与发布方式见 [README](README.md)。
