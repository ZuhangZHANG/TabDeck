# 发布 TabDeck

## v0.3.5

- 新增「登录时启动」和英文选项 Open at Login，默认关闭。TabDeck 使用系统登录项，登录时只在菜单栏运行，手动打开应用仍显示设置。
- 在系统设置中修改登录项后，切回 TabDeck 即可查看当前状态。需要批准时可直接前往系统登录项页面。

## v0.3.4

- 快捷键唤出后，指向卡片或「聚焦」缩略图，松开修饰键即可切换。指针静止时保留键盘选择，移到空白处可以恢复该选择。
- 设置窗口左上角新增语言菜单。简体中文和英文可即时切换，菜单栏、帮助、示例卡片和检查更新提示同步刷新。首次打开时读取系统语言偏好，手动选择后写入应用独立的 `interfaceLanguage` 设置。

## v0.3.3

- 应用更名为 TabDeck。发行版保留原有应用标识，沿用已有布局、手势和快捷键偏好。升级前先退出旧版，避免重复启动。
- 可选「替代系统应用切换器」。用户主动开启并授予辅助功能权限后才能接管 ⌘ Tab。保留原快捷键，关闭或退出时移除事件监听。
- 层叠视图按照最近使用顺序固定绘制层级。前一张向右滑开露出后一张，反向滑动沿原路径返回。图标、标题和鼠标命中区域跟随卡片。
- 窗口预览开关记住用户选择，授权状态单独显示。点击「重新检测」通过 ScreenCaptureKit 查询可共享内容，不取截图。若系统拒绝访问，停止预览并清理缓存。
- 开发版 `TabDeck Dev` 与发行版使用独立的应用标识和偏好。运行 `./script/build_and_run.sh --build-dev` 只构建开发版，省略参数则构建并启动。
- 菜单栏和设置页新增「检查更新…」。手动查询 GitHub Releases，新版本可跳转到对应的发布页。公开预发布版有单独提示。
- 轻按 ⌥ Tab 可在两个最近使用的应用之间往返。持续按住 ⌥，每次按 Tab 前进一张，松开确认。预设和自定义快捷键遵循相同规则，Esc 可取消。
- 有系统授权时，优先获取应用前方的普通窗口并在卡片停留时刷新。关闭窗口预览可只看图标。
- 精简菜单栏，保留显示应用卡片、设置、检查更新和退出。设置页提供示例卡片，浏览示例无需授权。
- 提供 Apple 芯片版拖拽安装 DMG。源码和应用内均附带 [MITNC-1.0 全文](../LICENSE)。

## 构建

使用 macOS 14 或更高版本、Xcode 16 或更新版本以及 Python 3。在项目根目录运行以下命令。

```sh
./script/package.sh
```

打包脚本执行单元测试、构建当前处理器架构的应用、生成图标、复制许可并本地签名。它创建 HFS+ 磁盘映像，设置 Finder 布局并压缩为只读 DMG。验证包括应用签名、镜像校验和、回读应用文件、可执行权限和 Applications 链接。源码包只包含构建与维护项目需要的文件。

| `dist` 下的产物 | 用途 |
| --- | --- |
| `TabDeck.app` | 用于生成发行镜像的应用副本 |
| `TabDeck-v0.3.5-arm64.dmg` | Apple 芯片 Mac 的安装包 |
| `TabDeck-v0.3.5-arm64.dmg.sha256` | 对应安装包的完整性校验 |
| `TabDeck-v0.3.5-source.zip` | 便于移交的干净源码，含隐藏的 GitHub 配置文件 |

在 `dist` 目录运行 `shasum -a 256 -c TabDeck-v0.3.5-arm64.dmg.sha256`，确认返回 `OK`。临时签名用于本机构建，不能证明开发者身份。下载后的系统提示请参考 [Apple 安全说明](https://support.apple.com/zh-cn/102445)。

### 登录时启动

在「应用程序」中手动打开 TabDeck。全新安装时应为关闭，且首次注册前不显示错误。开启后核对系统登录项，切换到系统设置关闭该项，再回到 TabDeck 核对开关。保持开启并在方便时重新登录，确认只有菜单栏图标，没有设置窗口。手动打开应用确认仍能进入设置。测试完恢复原来的开关状态。

### 录屏授权与版本更新

发行版使用 `org.macdeck.MacDeck`，开发版使用 `org.tabdeck.TabDeck.dev`。当前发行包采用临时签名，重新构建后 macOS 可能无法将旧授权匹配到新版本。测试更新时请保留旧偏好，确认「重新检测」可用。若仍未获授权，按 [窗口预览说明](../README.md#让卡片显示窗口) 只移除并重新添加对应应用。核对应用的路径和版本，避免给磁盘映像、开发副本或其他程序授权。

### ⌘ Tab 与辅助功能

首次安装默认关闭。开启后允许「辅助功能」，检查首按选中上一应用、连续选择、⇧ 反向、Esc 取消以及先松开 ⌘ 的快按。再检查原始快捷键、非目标组合、休眠唤醒、取消授权、关闭开关和退出后的原生切换。快捷键录制时暂停接管。自动化测试在进程内部传递键盘事件，不向桌面发送按键。真实系统授权和全局按键需要在桌面会话中核实。

## 发布前检查

切换一次中英文，核对菜单、快捷键录制、权限提示和示例卡片，重启后确认语言保留。在四种视图中按住 ⌥，按一次 Tab，将指针移到另一张卡片后松开 ⌥，确认激活的是高亮应用。再分别测试指针静止、移出卡片、加按 Tab、Esc 取消和自定义快捷键。

1. 从 DMG 拖到「应用程序」，推出后冷启动。确认设置页、菜单栏和退出正常。再从浏览器下载一份独立测试，核对首次启动提示。
2. 打开三个应用，试轻按往返、连续选择后立刻松手、反向选择、Esc 取消，换自定义组合后复测。检查冲突提示、重启后的设置与用户偏好。
3. 分别检查未授权、已授权和关闭预览三种状态。换一个浏览器标签页，确认选中卡片能更新。覆盖最小化、多个桌面、外接显示器、减少动态效果和休眠恢复。
4. 用实际触控板测试三指和四指上滑。手势依赖非公开接口，记录测试系统和设备。按需在有桌面会话的 Mac 运行 `./script/build_and_run.sh --check-ui` 检查示例窗口动画。
5. 提交与安装包对应的源码，在 [GitHub Releases](https://docs.github.com/zh/repositories/releasing-projects-on-github/managing-releases-in-a-repository) 为该提交创建同名版本标签，附上 DMG 和对应校验文件。说明架构、最低系统、签名和许可。GitHub Actions 只负责构建和归档测试产物，不会自动发布。
6. 新版本修改 `Resources/Info.plist` 中的 `CFBundleShortVersionString`，递增 `CFBundleVersion`。已发布版本应使用新的标签和文件名。

## 检查更新的发布约定

使用公开的 GitHub 仓库 `ZuhangZHANG/TabDeck`。每次更新同时修改应用版本号和 Git 标签，例如应用 `0.3.5` 配标签 `v0.3.5`。正式发布或勾选预发布均可。仅推送提交、创建标签或保存草稿都不会触发新版通知。

手动检查会读取最近一页最多 100 个公开发行版，以可识别的最高版本号进行比较。若更换仓库，请在 `Sources/TabDeck/Services/UpdateChecker.swift` 同步修改 `repository`，更新两份 README 的下载地址，重新打包并复测。已发布客户端保留构建时写入的地址。

## 性能复测

```sh
TABDECK_BENCH=1 ./script/swiftpm test -c release --filter PerformanceTests
```

性能用例使用 36 张模拟应用卡片，在 1512 × 982 点的视图中对每种布局执行 2400 次位置更新，报告主线程 CPU 耗时，单位为微秒。它还分别测试快按、正常展开以及设置页图像大小。比较内存时单独运行 `PerformanceTests.testSampleFootprint`，减少先前测试产生的缓存干扰。IMAGES 行的 bytes 是示例图的像素字节数，initial 和 open 是当前测试进程的内存占用。

这些结果只覆盖主线程视图更新，不包括系统窗口抓取和屏幕合成。实际帧间隔需要在有桌面会话的真机上检查。常规测试另行验证快速切换跳过截图、移出画面的卡片解除引用、闲置清理及普通触控过滤。

## 维护项目图片

```sh
mkdir -p .build/gallery
TABDECK_GALLERY="$PWD/.build/gallery" ./script/swiftpm test -c release --filter RenderingTests.testArtwork
cp .build/gallery/{stack,flow,grid,zoom}.jpg docs/images/
./script/build_and_run.sh --build
cp .build/TabDeck.iconset/icon_512x512@2x.png docs/images/TabDeck.png
xcrun swift script/Artwork.swift
```

图标母版在 `Artwork`，示例湖景在 `Resources`。设置 `TABDECK_MOVIE` 为已创建的目录，可由同一测试输出 30 fps 的 8 秒 JPEG 序列。示例不读取真实窗口。GitHub 分享图使用 `docs/images/social-preview.jpg`。
