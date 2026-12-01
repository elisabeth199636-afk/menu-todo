# 阶段 B 测试记录

日期：2026-12-02（Asia/Shanghai）。版本：0.2.0（2）。本轮范围：核心任务操作、本地保存与输入保护。

## 开发环境

沿用阶段 A 的独立工程与 `local.menutodo.app` 标识。macOS 27.2.1 / Apple Silicon；Xcode 27.2，Swift 6.4.2 编译器、Swift 5 语言模式、macOS 27.2 SDK；最低部署目标暂定 macOS 14。仅为构建进程设置 DEVELOPER_DIR，没有修改系统默认工具链、其他项目或 PRD 原文。

## 编译与包检查

- 最终 Debug 构建成功。
- 最终 Release 构建成功，版本 0.2.0（2），含 arm64、x86_64；仅 arm64 运行实测。
- `codesign --verify --strict` 通过，采用本地 ad-hoc 签名。
- Xcode 工程和 Info.plist 格式校验通过，LSUIElement 保持 true。
- SwiftUI 的编译宏在执行沙箱中启动失败；在正常桌面开发会话中编译通过。构建日志中没有 Swift 源码错误，仍有 Xcode 自动跳过未使用 AppIntents metadata 的提示。

## 20 项 XCTest

最终源码全部通过，0 failures。`Validation/StageB-LogicTests.log` 保存原始结果。

- 原有 10 项 Hover/定位回归。
- 8 项任务与会话测试：10 项任务增改/完成/恢复/删除后的磁盘重读一致；空白拦截；跨天与恢复后的顺序；损坏及未知版本禁止覆盖；写入失败不改变已保存状态并保留草稿；Esc/外部关闭/删除确认；编辑与删除确认期间暂停收起；长文本、换行与 Unicode 完整保存。
- 2 项原生 NSTextView 测试：marked text 期间 Enter 不提交；普通 Esc 取消、unmark 保留显示文字。

测试命令为 `./scripts/test.sh`，先 build-for-testing，再直接执行 XCTest 包。沿用阶段 A 对本机 testmanagerd 启动超时的替代路径。

## 真实桌面与离线验收

使用独立 Debug 数据目录 `work/StageB-UITestData`，通过 macOS 系统事件和辅助功能接口操作真实应用。测试应用进程由 `sandbox-exec` 以禁止 network 操作的规则启动；没有关闭或修改用户的 Wi-Fi、代理或全局网络设置。应用没有网络代码或第三方依赖。

最终完整脚本全部通过，见 `Validation/StageB-DesktopTests.log`：

| 场景 | 实际结果 |
|---|---|
| 新增 10 项 | Enter 和保存按钮均可新增，每项即时出现在本地 JSON |
| 空白 / Esc | 空白 Enter 不保存；Esc 取消新增与修改，原任务保持 |
| 编辑时鼠标移出 | 等待超过 350 ms 后面板仍打开，尚未确认的输入未写入任务 |
| 原位编辑 | 使用键盘全选替换中文任务标题；外部点击后先保存再关闭 |
| 完成 / 恢复 | 复选框切换状态并写入磁盘；完成时间和恢复语义由逻辑测试核验 |
| 删除 | Hover 显示删除入口；首次点击不删除，再次确认后才删除并保存 |
| 长任务 / 长清单 | 10 项中包含长中文任务；可滚动，底部添加行位置不变 |
| 正常退出重开 | 新增 10 项后编辑、完成、恢复并删除一项；退出和禁网重开后 9 项任务完整，JSON 字节完全一致 |

验收中修复了父级 SwiftUI accessibilityIdentifier 覆盖子按钮标识、自定义 NSHostingView 吞掉 SwiftUI Hover，以及单项任务完成重排后 Hover 更新不稳定的问题。最终使用原生 NSTrackingArea 跟踪行范围，并在布局后核对鼠标位置；保持 Hover 显示删除入口。

验收脚本本身也修正了模拟 Command 键未释放及 NSRunningApplication 终止状态缓存的判断；这些不是应用保存或退出故障。最终日志使用修正后的脚本产生。

## 真实中文输入法验收

通过本机自带简体拼音输入法实际按键输入 `nihao`。最终全部通过，见 `Validation/StageB-ChineseInput.log`：

- 组词中移出鼠标，面板保持打开，任务数量不变。
- 组词期间按 Enter 不提交任务，编辑框继续存在。系统拼音的 Return 可将拼音按原文确认，随后 Esc 能取消该草稿。
- 新输入中用 Space 选择系统中文候选“你好”，任务尚未提交。
- 再按 Enter 保存，磁盘标题与已确认的“你好”完全一致。
- 测试结束恢复原输入法，未改变输入法安装或启用设置。

## 最终 Release 实测

交付 `.app` 已实际启动，并在正式 Application Support 路径完成新增、勾选完成和确认删除，全部通过；只删除本次唯一的检查任务，原有任务不变。运行时仍为 accessory，不显示 Dock 图标。见 `Validation/StageB-ReleaseSmoke.log`。

## 数据与错误处理

正式路径为 `~/Library/Application Support/MenuTodo/tasks.json`，不在应用包内。schemaVersion 为 1，Codable 模型包含 PRD 所需字段。

数据变更先写临时文件并原子替换，成功后才发布新清单；写入失败时原状态保留，编辑草稿继续显示。加载失败或未知版本时禁写并提示，不把原文件覆盖为空列表。正常退出会先处理正在编辑的内容；若有效草稿无法保存，则取消退出，让用户重试或取消草稿。

## 尚未覆盖与已知限制

- 保留阶段 A 的非活动显示器镜像菜单栏 Hover 限制：先激活对应屏幕后可用。完整多屏、全屏与屏幕热插拔在阶段 D 继续处理。
- 当前实测为 macOS 27.2.1 / arm64；最低 macOS 14 与 Intel 真机尚未实测。
- 尚未执行整台 Mac 的关机重启、系统更新或升级安装测试；已执行应用正常退出重开和磁盘恢复测试。
- 正式视觉稿、动画与减少动态效果由阶段 C 处理。中文鼠标点选候选窗、其他输入法及复杂跨应用键盘焦点切换仍需扩大实测覆盖。
- 写入失败与损坏数据已做自动化测试；没有改动用户目录权限或故意损坏正式数据文件进行 UI 测试。
- 不包含 P1 快捷键配置、开机启动、排序设置、归档和导出；没有账号、同步、服务器、第三方 API 或发布操作。

阶段 A 历史记录见 `TEST_REPORT_STAGE_A.md`。
