<p align="center">
  <img src="Resources/AppIcon.png" width="88" height="88" alt="mac录屏助手图标" />
</p>

<h1 align="center">recording-for-mac</h1>

<p align="center">
  <strong>macOS 原生录屏与电脑内录工具</strong><br/>
  框选画面、录下系统声音，保存后直接在 Finder 中定位文件。
</p>

<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/platform-macOS%2015%2B-5747D9?style=flat-square&amp;logo=apple&amp;logoColor=white" />
  <img alt="Apple 芯片" src="https://img.shields.io/badge/architecture-Apple%20Silicon-6455EB?style=flat-square" />
  <img alt="SwiftUI" src="https://img.shields.io/badge/native-SwiftUI-765AF2?style=flat-square&amp;logo=swift&amp;logoColor=white" />
  <img alt="MIT 许可证" src="https://img.shields.io/badge/license-MIT-6B7280?style=flat-square" />
</p>

<p align="center">
  <a href="https://github.com/ztzzhi/recording-for-mac/releases/latest/download/recording-for-mac-arm64.dmg">
    <img alt="直接下载 macOS 安装包 (.dmg)" src="https://img.shields.io/badge/%E7%9B%B4%E6%8E%A5%E4%B8%8B%E8%BD%BD%20macOS%20%E5%AE%89%E8%A3%85%E5%8C%85%20(.dmg)-arm64-5747D9?style=for-the-badge&amp;logo=apple&amp;logoColor=white" />
  </a>
  &nbsp;
  <a href="https://github.com/ztzzhi/recording-for-mac/releases/latest">
    <img alt="查看 Release 与历史版本" src="https://img.shields.io/badge/%E6%9F%A5%E7%9C%8B%E6%89%80%E6%9C%89%E7%89%88%E6%9C%AC-Releases-374151?style=for-the-badge&amp;logo=github&amp;logoColor=white" />
  </a>
</p>

<p align="center">
  <img src="assets/preview-hero.png" alt="mac录屏助手浅色主窗口，显示区域录制、声音和计时设置" width="100%" />
</p>

---

## 为什么做这个工具？

录一段演示时，经常只需要屏幕的一块区域。录一段电脑声音时，又只需要音频文件。**mac录屏助手**把录屏和电脑内录放在同一个窗口，选好来源再开录，文件直接保存在本机。

| 功能 | 怎么操作 | 实际效果 |
| :--- | :--- | :--- |
| **录屏** | 选择整屏、窗口、应用或区域 | 保存为 MOV，支持 H.264、HEVC 和 ProRes |
| **电脑内录** | 选择整机声音或指定应用 | 整机声音可保存为无损 WAV，指定应用支持 AAC 或 ALAC |
| **开始倒计时** | 选择立即、3、5 或 10 秒 | 主窗口收起，屏幕上只显示倒计时数字 |
| **自动停止** | 选择手动停止，或设置 20 秒、1、5 或 15 分钟 | 到时保存，Finder 打开目标目录并选中新文件 |

### 自适应明暗主题

两种外观随 macOS 系统设置自动切换。录屏、电脑内录和来源选择器共用相同的外观设置。

<p align="center">
  <img src="assets/preview-hero.png" alt="浅色模式" width="48%" />
  <img src="assets/preview-dark.png" alt="深色模式" width="48%" />
</p>

---

## 安装方式

> 系统要求为 Apple 芯片 Mac，运行 macOS 15 或更新版本。

### 方式一：直接下载安装包（推荐）

点击直接下载最新安装包：[recording-for-mac-arm64.dmg](https://github.com/ztzzhi/recording-for-mac/releases/latest/download/recording-for-mac-arm64.dmg)（也可在 [Releases 页面](https://github.com/ztzzhi/recording-for-mac/releases/latest) 查看历史版本）。

双击打开 `.dmg` 后，把「mac录屏助手.app」拖入「Applications（应用程序）」文件夹，然后打开。

### 方式二：终端构建或下载源码 ZIP

```bash
git clone --depth 1 https://github.com/ztzzhi/recording-for-mac.git
cd recording-for-mac
./build.sh
open "build/mac录屏助手.app"
```

也可以点 GitHub 页面右上角的 **Code → Download ZIP**，解压后在项目目录运行 `./build.sh`。源码构建需要 Swift 6 和 macOS 15 或更新版本的 SDK。

---

## 第一次打开怎么用？

1. 按 macOS 提示授权「屏幕与系统音频录制」。使用麦克风时，再按提示允许麦克风录制。授权后如有提示，请退出并重新打开应用。
2. 录屏时先选择来源。选「区域」时，拖出范围后点「确认区域」，再点「开始录屏」。电脑内录可以直接录整机声音，或者先从预览卡片选择一个应用。
3. 从菜单栏的录制图标点「停止并保存」。主窗口处于活动状态时，也可用 `⇧⌘R` 操作录制。
4. Finder 会打开保存目录并选中新文件。默认路径为 `~/Movies/mac录屏助手`，可以在主窗口更改。

默认设置为 **最高 720p、30 fps、手动停止**。画质和编码可在「画质与编码」中调整。系统声音和麦克风同时开启时，会保存为独立音轨。

---

## 本地开发与构建

`./build.sh` 生成 `build/mac录屏助手.app`。本地构建默认使用临时签名。有签名身份时可通过 `SIGN_ID` 指定。Release 安装包尚未提交 Apple 公证，首次打开如被系统拦截，可在「系统设置 → 隐私与安全性」确认打开。

推送版本标签后，GitHub Actions 会构建并发布 Apple 芯片版安装包。项目模块和保存流程见 [设计说明](DESIGN.md)。

## License

基于 [G-Cap](https://github.com/greggman/g-cap) 的源码版本 [a0216c2](https://github.com/greggman/g-cap/tree/a0216c25517f06c6b35077d834af6544c93630c1)，保留上游版权声明及 [MIT 许可证](LICENSE.md)。
