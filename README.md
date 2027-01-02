# 右键助手 · Right-Click Assistant

[![macOS](https://img.shields.io/badge/macOS-14%2B-blue)](https://www.apple.com/macos/)
[![Architecture](https://img.shields.io/badge/Apple%20Silicon-arm64-black)](#安装与启用)
[![Swift](https://img.shields.io/badge/Swift-6-orange)](https://www.swift.org/)
[![Version](https://img.shields.io/badge/version-1.4.2-green)](CHANGELOG.md)

一个可配置的 macOS Finder 右键助手，支持文件操作、应用启动、文件模板及脚本，并提供中英文界面。

A configurable Finder context-menu utility for macOS, with file actions, app launchers, templates, scripts, and Chinese/English interfaces.

[功能](#主要功能) · [安装](#安装与启用) · [开发](#开发与验证) · [更新日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [问题反馈](https://github.com/heropml/Assistant/issues)

## 主要功能

| 功能 | 说明 |
| --- | --- |
| 文件操作 | 复制路径（六种格式）、复制文件名、剪切、粘贴 |
| 打开方式 | 从“应用程序”选择应用或终端，打开所选项目或常用目录 |
| 文件模板 | 内置每日笔记、TXT、Markdown、JSON、YAML、Shell、Python、HTML 预设，支持动态文件名和正文，同名文件自动编号 |
| 脚本动作 | 执行 Shell 或 AppleScript，传入所选路径与当前目录 |
| 上下文条件 | 按文件、文件夹、空白处、扩展名、选择数量和作用目录显示 |
| 菜单管理 | 侧栏筛选、搜索、复制动作、拖拽排序和分组、自定义 SF Symbol、一级收藏直达、菜单预览及隐藏原因 |
| 窗口外观 | macOS 26 及以上使用系统 Liquid Glass 侧栏、搜索框和工具栏，macOS 14 / 15 使用磨砂材质，跟随系统浅色和深色外观 |
| 配置备份 | 导入、导出 JSON，导入前校验并确认替换 |
| 执行反馈 | 显示运行任务及最近 20 条完成记录和失败详情 |
| 中英文切换 | 主界面、Finder 菜单及应用名称支持中文和英文 |
| GitHub 更新 | 检查版本、显示下载进度并校验安装包大小和 SHA-256 |

执行记录仅保留在本次进程中。由 Finder 临时启动的后台进程会在全部任务完成后退出；执行期间打开主窗口可保留应用和记录。

## 安装与启用

- 系统：macOS 14 或更新版本。
- 架构：Apple Silicon（arm64）；当前打包脚本不提供 Intel 安装包。
- 源码构建需要 Xcode 26 或更高版本及 macOS 26 或更高版本的 SDK。

### 从源码安装

```sh
git clone https://github.com/heropml/Assistant.git
cd Assistant
./Scripts/build-local.sh
```

1. 将生成的 `dist/RightClickAssistant.app` 拖入“应用程序”并打开一次。
2. 点击“扩展设置…”，打开系统的“登录项与扩展”设置，启用“右键助手扩展”。
3. 重新打开 Finder 窗口，在文件、文件夹或空白处使用右键菜单。

打包输出还包括 `dist/RightClickAssistant-macOS.zip`。发布后的安装包可在 [Releases](https://github.com/heropml/Assistant/releases) 获取；没有发布资产时请从源码构建。

当前构建使用本机 ad-hoc 签名，无需 Apple 开发者账号。该签名不等同于 Developer ID 签名或 Apple 公证，其他 Mac 上可能被 Gatekeeper 拦截。

## 使用说明

### 窗口外观

打开主窗口侧栏底部或菜单栏中的“外观”，可通过缩略图预览并切换四套外观。缩略图随当前明暗模式变化。也可以在设置窗口顶部切换外观。选择保存在本机，不会改动 Finder 动作或导出的配置文件。

| 外观 | 窗口与动作列表 | Finder 右键菜单 |
| --- | --- | --- |
| 月白（默认） | 银蓝玻璃、分色图标 | 随系统明暗变化的单色符号 |
| 极光 | 蓝紫光带、霓虹切角图标 | 彩色插画与霓虹符号 |
| 松岚 | 青绿山雾、松林与玉色方形图标 | 青绿色符号 |
| 落霞 | 暖色夕阳、水面倒影与珊瑚色圆形图标 | 珊瑚色符号 |

菜单中的“系统”“浅色”“深色”分别对应设置中的“跟随系统”“始终浅色”“始终深色”。默认跟随系统。如果希望助手随昼夜切换，请在 macOS「系统设置 → 外观」中选“自动”。固定助手的明暗模式不会影响系统和其他应用。更换皮肤或重新启动后，明暗选择会保留。

切换皮肤时，侧栏、菜单栏、运行中的 Dock 和菜单预览会同步更新，下次打开 Finder 右键菜单即可看到对应图标。Finder 菜单底色由 macOS 控制，符号颜色适应菜单明暗。自定义符号和第三方应用图标会保留。Finder 中的应用文件始终使用安装包自带的“月白”图标。

系统开启“降低透明度”时，应用会隐藏彩色背景并使用更实的底色。开启“减弱动态效果”时，侧栏和菜单预览会直接切换选项。窗口较窄时，底部工具栏会收起部分文字，将指针停留在图标上即可查看用途。

### 语言与名称

点击主窗口底部的地球图标，或在设置中选择“简体中文 / English”。界面及下一次打开的 Finder 菜单即时切换。Dock 和 macOS 系统菜单中的应用名称在退出并重新打开后刷新。

中文名称为“右键助手”，英文名称为“Right-Click Assistant”。自定义动作名称、脚本、模板内容及已有配置不会因语言切换而改写。

### 启用向导与菜单预览

首次打开主窗口会显示启用向导，之后可从主窗口或设置重新打开。向导读取系统的 Finder 扩展开关状态；实际菜单是否可用，需要按引导在 Finder 中确认。目录检查只打开已有文件夹，不创建或修改文件。系统开关已开而状态未更新时，可在向导或设置页点击“重启应用”；有动作执行时不可重启，重启前请保存编辑。重启只重新打开当前应用，不会更改系统扩展开关。

按 ⌘P 或点击侧栏底部的“菜单预览”，可直接切换 Markdown、PNG、双选 JPG、单个文件夹和空白处五个示例。预览显示菜单顺序和动作隐藏原因，不会执行动作。要核对作用目录，请选择或拖入真实样例。选中单个文件夹后，可勾选“文件夹空白处”切换右键位置。

单次最多选择 4,096 项。超过上限时 Finder 不显示助手菜单，预览会说明原因。空白处操作只对应当前的一个文件夹。

### 整理动作

- 侧栏可按启用状态、收藏或分组筛选。按 ⌘F 搜索动作名、类型、分组、扩展名或复制路径格式，按 Esc 清空搜索。
- 在“全部动作”中清空搜索后拖动排序。把动作拖到侧栏分组或“未分组”即可移动，拖动分组也可排序。在某个分组内添加动作，编辑器会预选该组。
- 点击动作名称编辑，或在行尾“…”中选择“复制动作…”。副本保留原动作设置，默认不收藏，保存后才写入配置。
- “我的收藏”显示所有已标星的动作。打开“收藏显示在一级菜单”后，Finder 只把当前匹配的前 6 个收藏放在一级，其余匹配项仍在子菜单中。

### 模板与路径格式

在“添加动作 → 文件模板”选择预设，修改名称及内容后保存。默认使用已有的“文件”分组，已选中其他分组时使用所选分组。普通模板的文件名跟随界面语言，例如英文界面生成 `Markdown File.md`，中文界面生成 `Markdown 文件.md`。同名文件存在时自动编号。预设只创建文本文件，Shell 和 Python 文件不会自动执行。

选择“每日笔记”即可体验动态模板。其他模板可手动开启“动态文件名与内容”。在文件名和正文里使用 `{{date}}`（本地日期 `YYYY-MM-DD`）、`{{time}}`（本地时间 `HH-mm-ss`）和 `{{folder}}`（目标文件夹名）。例如在“项目文档”里用 `{{date}} - {{folder}}` 和扩展名 `md` 可创建 `2026-12-26 - 项目文档.md`。编辑器使用示例文件夹预览，实际生成时取目标文件夹与创建时间。关闭动态模式后正文按原文写入，旧模板默认关闭。

编辑“复制路径”动作可选择绝对路径、Shell 引号路径、相对路径、文件 URL、Markdown 链接或无扩展名文件名。多选时逐行复制。相对路径以所选项目父目录的最近共同祖先为基准；单项使用其父目录。旧配置默认保持绝对路径格式。

### 配置与脚本

- 使用右上角“配置备份”导出 JSON。导入时先校验文件、动作和显示条件，再确认替换。脚本内容不会在导入时执行。
- 旧配置会迁移到当前配置格式（V3）。如果配置来自更高版本，当前应用会暂停编辑。此时可导出新版原始配置，有兼容备份时还可单独导出备份。升级应用或明确确认导入兼容配置后可继续编辑。
- 多个窗口交替操作时，修改开关、收藏和分组前会先读取最新配置。如果正在编辑的动作或分组已被其他窗口修改或删除，保存时会提示冲突并保留当前草稿。
- Shell 由 `zsh` 执行，所选路径通过位置参数传入，当前目录通过 `$RCA_DIRECTORY` 提供。
- AppleScript 由 `osascript` 执行，所选路径传入 `on run argv`。
- 脚本默认 30 秒超时，可在动作编辑器中设为 1–3600 秒；超时后会停止脚本及其子进程。
- 执行失败时弹出提示；多个动作同时失败会合并为一条提示，详情见执行记录。

### 检查更新

点击窗口右下角的“检查更新”。发现新版本后可查看说明并下载 ARM DMG；校验通过后打开映像，退出旧应用并将新版拖入“应用程序”替换。现有配置保留，检查和下载均可取消。

更新清单位于 [`latest.json`](latest.json)，清单与对应 Release 安装包均须公开可读。客户端不内置 GitHub Token，也不会静默安装更新。

## 开发与验证

主应用使用 SwiftUI 管理动作与执行任务；Finder Sync 扩展采集上下文并生成菜单。

```text
RightClickAssistant/       主应用、设置、语言及更新界面
RightClickFinderExtension/ Finder Sync 扩展
Shared/                    配置、动作模型和本地化
Tests/                     核心回归测试
Scripts/                   构建、验证及打包脚本
```

运行核心测试及 Swift 6 严格并发类型检查：

```sh
./Scripts/test-core.sh
```

仅使用 Command Line Tools 时：

```sh
DEVELOPER_DIR=/Library/Developer/CommandLineTools ./Scripts/test-core.sh
```

若 SDK 缺少 SwiftUI 宏插件，可通过 `SDKROOT` 指定本机已安装且兼容的 SDK。完整构建、签名、扩展与 ZIP 解包验证使用：

```sh
./Scripts/verify-local.sh
```

每次推送和 Pull Request 都会由 GitHub Actions 在 macOS 26（Xcode 26）上运行 `verify-local.sh` 和 `package-update.sh`，并校验生成的更新清单。

## 发布与协作

- [发布规范](docs/RELEASING.md)：版本号、标签、安装包及更新清单的发布顺序。
- [贡献指南](CONTRIBUTING.md)：开发检查、提交格式与 Pull Request 要求。
- [更新日志](CHANGELOG.md)：按版本记录用户可见变更。
- [问题反馈](https://github.com/heropml/Assistant/issues/new/choose)：提交缺陷或功能建议。

本仓库尚未声明开源许可证；公开可见不代表已授予开源许可。
