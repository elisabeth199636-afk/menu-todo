# Menu To-do

独立的 macOS 原生菜单栏待办应用，SwiftUI + AppKit，当前预览版本 **0.2.0（阶段 A + B）**。可以添加、编辑、完成、恢复和删除任务，内容自动保存在本机。

![Menu To-do 界面预览](Preview.png)

## 下载与安装

从 [GitHub Releases](https://github.com/elisabeth199636-afk/menu-todo/releases) 下载 `MenuTodo-v0.2.0-macos-universal.zip`，解压后打开 `MenuTodo.app`；也可将应用移入「应用程序」文件夹。启动后只显示菜单栏清单图标，无常驻主窗口和 Dock 图标。

需要 macOS 14+。应用包包含 Apple Silicon 和 Intel 两种架构，当前仅在 Apple Silicon / macOS 27.2.1 实测。此预览版采用 ad-hoc 本地签名，尚未进行 Developer ID 签名和 Apple 公证。如果系统阻止此构建，请按下文使用源码在本机编译，无需关闭系统安全保护。

安装更新前，请从菜单栏退出旧版，再替换应用。本地任务保存在 Application Support，替换 `.app` 不需要删除数据目录。

## 如何添加任务

1. 启动下载解压或自行构建的 `MenuTodo.app`。
2. 鼠标移入菜单栏清单图标，或点击图标，展开面板。
3. 点击底部整行「＋ 添加任务」，输入内容。
4. 按 Enter 或点「保存」。空白内容不会保存，Esc 取消。

使用中文输入法时，组词中的 Enter 不提交任务；按输入法规则选定候选词，完成组词后再按 Enter 保存。组词中的 Esc 先交给输入法处理，再按 Esc 可取消任务编辑。

## 其他操作

- 点击任务文字：原位编辑，Enter/保存确认，Esc 取消修改。
- 点击圆形复选框：完成或恢复。完成态显示删除线，移到未完成任务之后；恢复后回到原有顺序。
- 鼠标移入任务行：右侧显示删除按钮。点击后还需确认「删除」，取消则保留任务。
- 编辑或确认删除时，移出鼠标不会自动收起。
- 点击面板外部或图标收起时，先保存有效编辑；空白草稿取消，已有任务不被空白覆盖。若写入失败，保留草稿和错误提示，可重试或取消。
- 离开图标及面板约 350 ms 自动收起；移入图标约 150 ms 展开。Hover 不激活应用，只有编辑时接收键盘输入。
- 右键图标或点击右上角「…」，选择「退出 Menu To-do」。正常退出时会先处理正在编辑的内容。

清单支持长任务换行与滚动，底部添加入口固定。跨天保留任务，已完成任务不会自动删除。

## 本地保存

正式运行的数据位置：

```text
~/Library/Application Support/MenuTodo/tasks.json
```

每次确认新增、编辑、完成/恢复及删除时立即进行原子写入，成功后才更新清单。JSON 文档带 `schemaVersion`；任务含唯一 ID、标题、完成状态、创建/更新时间、完成时间与排序字段。

无法读取、内容损坏或遇到未知版本时会提示错误并禁用写入，保留原文件。不要在应用运行时手动修改任务文件。无需联网、服务器、账号、第三方 API 或第三方依赖。

## 开发与测试

需要 macOS 14+ 和完整 Xcode。打开 `MenuTodo.xcodeproj`，选择 `MenuTodo` scheme 和 `My Mac` 后 Run。默认使用本地 ad-hoc 签名，不需要开发者账号；当前为公开预览版，尚未进行 Developer ID 签名或公证。

也可在项目目录运行：

```bash
./scripts/build.sh
open .build/Build/Products/Debug/MenuTodo.app
./scripts/test.sh
./scripts/build.sh Release
```

脚本仅为当前进程选择完整 Xcode，不更改系统的 `xcode-select` 设置。用 `MENUTODO_BUILD_DIR` 可指定构建目录。逻辑及 AppKit 编辑器测试共 20 项，`test.sh` 使用 `build-for-testing` 后直接运行 XCTest 包，绕开本机先前遇到的 testmanagerd 启动超时问题。

Debug 版本可用 `MENUTODO_TEST_DATA_DIR` 指定隔离测试目录；Release 忽略该变量，固定使用上述正式数据路径。桌面验收使用临时数据，未将测试任务写入交付包。

## 当前边界

已完成菜单栏原型及核心任务功能。正式设计稿、视觉动效属于阶段 C；完整兼容性、签名公证与发布属于阶段 D。

已知阶段 A 延续限制：多屏时，非活动显示器上的镜像菜单栏 Hover 不保证展开；先点击该屏现有窗口激活该屏后可用。尚未在 macOS 14 实机、Intel Mac、全屏应用及所有多屏场景完成验证。

预览图 `Preview.png` 来自隔离测试数据；交付应用不内置示例任务。

详细验收、环境问题及未通过/未覆盖项目见 `TEST_REPORT.md`；阶段 A 的历史记录保存在 `TEST_REPORT_STAGE_A.md`。
