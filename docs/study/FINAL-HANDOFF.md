# Saber 学习库最终交接说明（阶段 0–5）

> 日期：2026-12-25
> 项目目录：`D:\DSH\STU\Saber-Study-Phase01`
> 上游基线：Saber `v1.38.0`，分支 `study-tool`
> 当前状态：**阶段 0–5 工程实现完成，自动化测试与 Windows/Android 最终构建通过；真机/真实 GUI/真实 AI 服务与阶段 0 人工验收尚未完成**。详见 `ARCHITECTURE.md`。
> 交付后修复（2026-12-25）：用户实测 Windows 发布版打开“学习库”报 `PathAccessException ... Roaming\com.adilhanney errno=5`。已新增 `StudyStorageResolver`（Windows 优先使用可写的 `LocalLow\Saber\study`，带旧库兼容与回退），补充 9 项测试并重新构建发布版。详见本文第 8 节与 `ARCHITECTURE.md` 第 6.4 节。
>
> 交付后修复 2（2026-12-25）：用户 Android 手机导入 `math-g7-up-knowledge-base.json` 报 `PlatformException(unknown_path, Failed to retrieve path., null, null)`。用户 JSON 经真实 `study_core` 校验 0 错误/0 警告（苏科版 2024 七上、六章、60 个知识点，可导入/导出再校验），问题在 Android `file_picker` 的 SAF 缓存路径获取。已新增 MainActivity 原生 MethodChannel 直接通过 `ContentResolver` 读取所选 JSON 字节（不解析路径、流式 32 MiB 上限、中文错误），补充 9 项文件服务测试并重建 APK。详见本文第 9 节与 `ARCHITECTURE.md` 第 6.5 节。
>
> 交付后修复 3（2026-12-25）：用户 Windows 版导入 PDF 笔记后点保存无反应、无返回入口，且每次启动弹出“帮我们改善程序”提示。根因是 `D:\DSH\STU` 的构建产物继承了 Low Mandatory Level，Explorer 启动的 Saber 是 Low Integrity，无法写入 `Documents\Saber` 与 Roaming 偏好；原编辑器保存失败时 release 静默返回，导致 SaveIndicator 不切换为返回箭头。已把 Release 目录递归改为 Medium 标签并实测 Explorer 启动进程为 `0x2000`；同时 release 构建关闭自动 Sentry 同意弹窗、默认拒绝错误上报（设置页仍可手动开启）。详见本文第 10 节与 `ARCHITECTURE.md` 第 6.6 节。

> v1.4 新增（2026-12-25，用户确认）：**学习库笔记关联**——学习库首页混合多选或知识库/题库列表多选生成可编辑 `.sbn2` 笔记；已有笔记编辑器菜单“插入学习库引用”追加到末尾新文字页；笔记与知识点/题目双向查看/跳转；公式转 PNG 内嵌、其余文字可编辑；关联存独立 SQLite v2 `study_note_links`；不改 `.sbn2` 格式、手写/PDF/同步/JSON schema 1.0；不写 AI 解析。最新自动化：`study_core` **77 项**、学习库 Flutter **86 项**通过；详见本文第 11 节与 `ARCHITECTURE.md` 第 11 节。

> v1.5 入口调整（2026-12-25，用户要求）：学习库从设置页入口提升为**首页主导航一级标签“学习库”**（手机底部导航/桌面左侧导航/Linux 顶栏，与“白板”同级，`/home/study`），点击直接进入学习库；设置页快捷入口与 `/study` 路由保留。`lib/pages/home/home.dart` 新增 `HomePage.studySubpage='study'` 与 `StudyHomePage` 分支；`lib/data/routes.dart` 在“白板”和“设置”之间新增“学习库”目的地，5 个目的地与 `HomePage.subpages` 顺序一致；新增 `test/home_study_tab_test.dart`。原有首屏/白板/设置/浏览索引不变，白板未保存退出检查仍只针对白板。
>
> v1.5 验证/重建：新增导航/路由相关测试共 **6 项通过**（`home_study_tab_test`、`home_subpage_transition_test`、`routes_test`）；改动文件 `flutter analyze` 无 error/warning。Windows 重建 299.6s，产物 `saber.exe` 不变、`data/app.so` SHA-256 `ba8158…7dcaa`、ZIP SHA-256 `0db86a…70b9a`；Android 重建 `assembleRelease` 410.5s，APK **166,552,245 字节**，SHA-256 `0fb8b9c34d53c688dadc606df62a2a5a770509285ecd3b34ea0ed91391575e5d`（v2 通过）；`lastRealease/SHA256SUMS.txt` 已更新。真实 Windows/Android GUI 点击“学习库”标签的视觉/触控体验仍需用户手动确认；根项目既有 golden 因新增导航标签可能产生预期截图差异，未重跑全量 golden。

> v1.6 管理增强（2026-12-26 用户确认）：知识库/题库支持**删除**（详情单条、列表多选批量；本机彻底删除并清理关联；笔记正文不改；不删试卷与附件文件）；知识库支持**难度多选筛选**（1–5 级 + 未标记难度）与**重点标记**（详情/列表星标 + “只看重点”筛选；仅本机保存、不导出 JSON）；数据库升级 **v3**（`study_key_knowledge_points`）；不改 JSON Schema 1.0 / `.sbn2`。最新自动化：`study_core` **93 项通过**、学习库 Flutter **89 项通过**；详见本文第 12 节、`ARCHITECTURE.md` 第 12 节与 `DEVELOPMENT-DESIGN.md` 第 16 节。
>
> v1.6 构建/产物：Windows 最新 Dart AOT/编译完成，`app.so` 29,115,352 字节 SHA-256 `6a59a765fee98898293b546ba8f2fb8aff54a973629beed1c3c5db772aff33f4`，`saber.exe` 82,944 字节不变 `4db7cb…c7021`，ZIP 27,680,972 字节 SHA-256 `5f410a0e3b0896f7b364d4a71f7761470f984d71c49a41ea2967a3af8f8429c4`；`flutter build windows` 的最后 MSBuild INSTALL 因本机工作区既有目录 ACL 报 Permission denied（非编译错误），随后执行 `cmake --build build/windows/x64 --config Release --target INSTALL` 成功（退出码 0）并核对产物。Android `flutter build apk --release --no-pub` 退出码 0（`assembleRelease` 382.9s，`Built ... app-release.apk (159.0MB)`），APK **166,765,269 字节**，SHA-256 `4041adc751c63cd3f829dfd870b38cd7d911f88020e2dae88c01160afba606b2`，v2 签名通过；已同步 `lastRealease/` 并重生成/校验 `SHA256SUMS.txt`。本机测试/构建需把 `TEMP/TMP` 指向工作区可写临时目录（`.tmp_flutter_tests`）以避开不可写系统临时目录导致的 native asset/cl 错误；Android 临时 Gradle/MICROSOFT JDK 属性已恢复上游值。真实 Windows/Android GUI 人工验收仍未完成。

## 1. 交付结论

- 已完成阶段 3（题库界面）、阶段 4（应用内 AI）和阶段 5（集成与交付），并按用户要求做了可行的前置优化（导入大小前置检查、知识库/题库导入导出与文件服务统一）。
- 最终自动化结果：
  - `packages/study_core`：`dart test -r expanded` → **57 项全部通过**；`dart analyze` → **No issues found!**
  - `flutter test --no-pub test/study -r expanded` → **66 项全部通过**（含交付后存储解析 9 项、全流程 1 项与 Android 文件服务 9 项）。
  - `flutter analyze --no-pub lib/study test/study` → **无 error/warning**，163 条既有风格的 info 级提示（analyze 因 info 返回退出码 1）。
  - `dart format --output none --set-exit-if-changed lib/study test/study` → 通过。
  - 最终 `flutter build windows` 与 `flutter build apk` 均退出码 0。
- **没有宣称真机/人工验收通过**：本环境无 Android 设备/模拟器（`adb devices` 为空）；Windows Computer Use 打开构建产物曾报 `APP_ACCESS_TIMED_OUT`，未获应用访问授权；真实模型 Key 与服务请求、真实系统安全存储、三端实际触控/字体/文件对话框均未人工验证。
- 没有修改原 Saber 手写、打字、PDF、笔记格式、Nextcloud 同步与许可证；没有创建 Git commit（用户未要求）。

## 2. 阶段状态

| 阶段 | 状态 | 说明 |
|---|---|---|
| 0 基线/入口/工具链/构建 | 工程完成，**人工未签收** | `/study` 入口、Windows/Android 首次构建、既有测试只读核查（125 通过、17 唯一失败、12 跳过）；原功能真机回归未完成 |
| 1 数据层与格式 | 完成 | 两份 Schema、SQLite 数据层、导入导出/原子写入/合并/附件校验；最终 `study_core` 57 项通过 |
| 2 知识库界面 | 完成 | 首页、列表/筛选/搜索/章节、详情 Markdown+LaTeX、导入预览、导出；自动化与打包通过 |
| 3 题库界面 | 完成 | 题库列表筛选/搜索、题目详情、答案显隐、原/AI 解析分区、附件图、手动关联添加/撤销、AI 建议采纳/忽略、题库导入确认/导出 |
| 4 应用内 AI | 完成（真实服务未验证） | AI 设置与安全存储、测试连接、手动 AI 分析/重新生成、中文提示词、JSON 校验/丢弃非法建议、保存与采纳/忽略、冲突/依据不足/错误提示 |
| 5 集成与交付 | 工程完成，人工未完成 | 首页三卡片、共享预览/文件服务、响应式布局、全量测试、最终双端打包、文档；真机手工与基线清理仍列为后续 |

## 3. 主要新增/修改文件

- 新增：`lib/study/ai/`（`study_ai_config.dart`、`study_ai_prompts.dart`、`study_ai_candidates.dart`、`study_ai_service.dart`、`study_ai_settings_page.dart`）
- 新增：`lib/study/questions/`（`question_list_controller.dart`、`question_list_page.dart`、`question_detail_page.dart`）
- 新增：`lib/study/files/study_file_service.dart`、`lib/study/widgets/study_markdown.dart`、`lib/study/knowledge/**`、`lib/study/study_home.dart`、`lib/study/data/study_data_layer.dart`
- 扩展（阶段 3/4）：`packages/study_core/lib/src/data/study_repository.dart` 新增 `addManualLink`、`removePersonalLink`、`updateAiLinkStatus`、`saveAdoptedAiGeneration`、`getAdoptedAiGeneration`；新增 `packages/study_core/test/study_repository_ai_links_test.dart`（16 项）
- 新增测试：`test/study/` 下 AI/题库/首页/存储解析/全流程/文件服务测试及测试夹具（最终 66 项）；`knowledge_import_preview_page_test.dart` 扩展为题库可确认导入；交付后修复新增 `study_storage_resolver_test.dart`（9 项）、`full_flow_test.dart`（1 项）、`study_file_service_test.dart`（9 项）与 `lib/study/data/study_storage_resolver.dart`
- Android 修复：`lib/study/files/study_file_service.dart` 的 Android 分支改用 `MethodChannelStudyAndroidFilePicker`（`saber/study/file_picker` 的 `pickJson`）；`android/app/src/main/kotlin/com/adilhanney/saber/MainActivity.kt` 新增原生 SAF 文档选择/读取通道
- 修改：`lib/study/study_home.dart`、`lib/study/knowledge/knowledge_actions.dart`、`lib/study/knowledge/knowledge_import_preview_page.dart`、`lib/study/knowledge/knowledge_detail_page.dart`、`lib/study/files/study_file_service.dart`、`test/study/study_test_harness.dart`、`docs/study/ARCHITECTURE.md`、`docs/study/STAGE2-HANDOFF.md`（顶部历史说明）
- 原 Saber 侧此前阶段修改：`lib/main.dart`、`lib/data/routes.dart`、`lib/pages/home/settings.dart`、`pubspec.yaml`、`pubspec.lock` 及平台插件注册生成文件；阶段 3–5 未新增第三方依赖，未改 PDF/笔记/同步核心。

## 4. 已验证的最终产物与日志

### Windows

- 路径：`build/windows/x64/runner/Release/`（约 62 MB，**包含存储目录、SnackBar 与 Android 文件读取修复后的最终代码**）
- `saber.exe`：82,944 字节，SHA-256 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`
- `data/app.so`：28,459,992 字节，SHA-256 `8fd37c8f745d2200729eaabc87cbb4a1cb89c86cfa5bb3eb9182b011f1c9894c`
- 构建日志：`.toolchain/logs/24-build-windows-sentry-fix.log`（MSBuild 0 警告/0 错误，256.1s）
- **完整性标签**：Release 目录及全部文件已递归设置 Medium（`icacls ... /setintegritylevel (OI)(CI)M /T /C /Q`）；Explorer 启动实测进程 IntegrityRID=`0x2000`。

### Android

- 路径：`build/app/outputs/flutter-apk/app-release.apk`（同内容副本 `build/app/outputs/apk/release/app-release.apk`）
- 大小：**165,077,221 字节**（Flutter 显示 157.4 MB；包含 Android 文件选择与 release 弹窗修复）
- SHA-256：`181b06bfc1a1918ded25af76111d577e869c331c7352ef055acbdb2e194f455b`
- 签名：`apksigner verify` → `Verifies`，APK Signature Scheme v2 通过；证书 SHA-256 `0e0e2d7e6c5dba044b8daae8b22f4e7de19aaff7baeb78dfec73cb9b913d00e7`
- ABI：`arm64-v8a`、`armeabi-v7a`、`x86_64`（`jar tf` 确认各有 `libapp.so`/`libflutter.so`）
- 构建日志：`.toolchain/logs/24-build-apk-sentry-fix.log`（`BUILD SUCCESSFUL in 6m 24s`，21 executed / 1147 up-to-date；Sentry 弹窗修复后最终构建）
- 打包时临时切换本地 Gradle 与 Microsoft JDK 21；**构建后 `android/gradle/wrapper/gradle-wrapper.properties` 与 `android/gradle/gradle-daemon-jvm.properties` 已恢复上游值**，当前 `git status` 不再显示这两个文件改动。`android/fallback-key.jks` 被 gitignore 但必须保留。

### 测试日志

- `.toolchain/logs/15-study-core-tests-final.log`：`study_core` 57 项通过
- `.toolchain/logs/21-all-study-tests.log`：学习库 Flutter 66 项通过（`.toolchain/logs/21-android-picker-tests.log` 为 9 项文件服务专项；`.toolchain/logs/19-full-flow-test.log` 为全流程专项；`.toolchain/logs/18-storage-resolver-tests.log` 为 9 项存储解析专项）
- `.toolchain/logs/21-analyze.log`：无 error/warning，163 info
- `.toolchain/logs/17-final-root-representative-tests.log`：原有代表测试 17 通过/1 golden 失败（`simplifiedHomeLayout golden`）
- 历史阶段 0 只读核查见 `STAGE2-HANDOFF.md` 与 `.toolchain/logs/` 早期日志

## 5. 如何使用

### 在线/本地 AI 配置

1. 设置页顶部“学习库” → 首页“AI 设置”（或首页 `study-open-ai-settings`）。
2. 填 **Base URL**（如 `https://api.openai.com/v1`、`http://localhost:11434/v1`）、**模型名称**、**API Key**（本地服务可留空或填占位值）。仅允许 HTTPS 或本机/局域网 HTTP；公网 HTTP 会被拒绝并提示改用 HTTPS，本地 HTTP 会显示未加密提示。
3. 点“测试连接”验证服务可响应（默认 20s 超时）；点“保存配置”写入系统安全存储；点“清除配置”二次确认后清空。Key 默认掩码显示，可点眼睛切换。Key 不会写入学习库 SQLite、日志或导出 JSON（自动化测试有导出不含 Key 的断言）。
4. 在题库打开题目，点击 **“AI 分析”**（已有解析时显示“重新生成 AI 解析”）。请求仅包含当前题目、原答案/原解析（如有）和最多 8 个本地候选知识点片段；不会自动请求或上传整库。未配置时会弹窗引导去设置。
5. AI 完成后自动展开答案并标注“AI 生成”；原答案/原解析与 AI 答案/AI 解析分开显示，答案冲突会提示且不覆盖原字段；`insufficient_basis` 显示依据不足警告；无效/候选外建议被丢弃并提示；AI 关联建议需“采纳”才成为已确认关联，可“忽略”；手动/AI 已确认关联可撤销。

### 导入/导出 JSON

- 知识库：首页/知识库页“导入 JSON” → 预览（计数、错误、警告）→ 确认；导出知识库 JSON 调系统保存对话框。
- 题库：首页/题库页“导入 JSON” → 预览试卷/题目/附件/新增/更新/未知引用 → 确认；导出题库 JSON。
- 文件超 32 MiB：`StudyFileService.pickStudyJson` 先 `length()` 检查，超限直接显示“文件过大/超过导入上限”，不先读取字节。预览中错误/警告全部列出；无效文件禁用确认且不写入。
- 格式、字段和外部提示词：`docs/study/formats/README.md`、两份 `*.schema.json`、`docs/study/formats/prompts/`；应用内 AI 提示词是 `lib/study/ai/study_ai_prompts.dart`（版本 `1`）。
- 学习库数据目录：Windows 默认（无旧 `study.db` 时）为 `%USERPROFILE%\AppData\LocalLow\Saber\study`（兼容 Low/Medium/High 完整性进程）；若旧版应用支持目录已存在 `study.db` 则优先沿用。低于预期权限时自动回退到 `%LOCALAPPDATA%\Saber\study`、应用支持目录、`%TEMP%\Saber\study`。Android 等非 Windows 平台仍使用应用支持目录。

### 重新构建

```powershell
cd D:\DSH\STU\Saber-Study-Phase01
flutter pub get
flutter test --no-pub test/study -r expanded
cd packages/study_core; dart pub get; dart test -r expanded; cd ../..
flutter build windows
flutter build apk
```

本机需沿用 `.toolchain/env.sh`、`CL=/utf-8`、本地 Gradle/JDK 适配、PDFium/Sentry 缓存与 fallback keystore；具体见 `ARCHITECTURE.md` 第 2.3 节。标准机器安装 Flutter/Android SDK/NDK/JDK/Rust/VS C++ 工具链后可直接执行以上命令（Gradle wrapper 已恢复官方 URL）。构建期间不要执行 `git reset/checkout` 覆盖既有工作；不要把 `.toolchain`、缓存或密钥加入仓库。

## 6. 未验证项与已知限制（必须随交付阅读）

1. **真机/真实 GUI 未验证**：无 Android 设备/模拟器；Windows Computer Use 访问授权超时未进入界面。最终 APK/Windows bundle 的安装启动、中文字体、LaTeX 屏幕渲染、宽窄布局实际触控/键盘/滚动、系统文件选择/保存对话框、真实安全存储、进程重启持久化均未人工走查。
2. **真实 AI 服务未验证**：没有真实 Key，未向 OpenAI/本地模型服务发请求；HTTP 客户端、超时、非 2xx、错误、协议解析、候选选择、保存/采纳流程由 MockClient/fake 测试覆盖。不同 OpenAI 兼容服务的路径/响应格式/额外参数/模型上下文限制与计费/隐私条款需用实际服务验收。测试连接发送最小对话请求，部分服务可能需要额外参数。
3. **阶段 0 原功能回归与基线未全绿**：16 个 SBN golden 像素差、1 个 SBA Windows 清理文件占用（非导入断言）、12 个 PDF golden 因无 Ghostscript 跳过；代表性重跑 17/18 通过（1 个 golden 失败）。打字/Quill、马克笔多色工具栏、PDF 导入查看、完整笔记导入导出入口、Nextcloud 真网同步仍无通过自动化证据，需人工验收；阶段 0 未签收。
4. **性能/规模**：知识库和题库控制器仍先把分页记录读入内存筛选；题库列表为显示 AI 标记逐题读取 personal（潜在 N+1）。大库建议后续 SQL/FTS 下推与批量查询；明确未做向量检索、OCR、PDF 解析、自动同步/登录。
5. **功能边界**：题目/知识点/试卷不提供删除 UI；导入声明关联不能在 UI 撤销（需更新 JSON 再导入）；附件只按图片显示，PDF/非图片显示错误占位；未做附件垃圾回收；重复 JSON 对象键按 Dart 解码取后值；Schema 1.0 拒绝扩展字段。
6. **环境依赖**：`.toolchain`、`build`、`.dart_tool` hooks 缓存与 pub cache 补丁不提交，`flutter clean`/换机后需按文档重新准备；`android/fallback-key.jks` 虽被忽略但需保留。`flutter analyze` 因 163 条 info 风格提示返回非零，但无 error/warning。

## 7. 建议的下一步（可选，不阻塞当前交付）

1. 安装最终 APK/Windows bundle 做真机冒烟与完整手工验收，并按真实服务完成一次 AI 配置/测试/分析。
2. 处理原有自动化基线：清理 SBN golden 环境差异、SBA 文件占用与 Ghostscript 跳过策略，补足原功能自动化。
3. 视数据规模再评估 SQL/FTS 下推、AI 标记批量读取、字体/包体子集化及更多 OpenAI 兼容服务适配。

## 8. 交付后修复记录：Windows 学习库无法打开

- **用户反馈（2026-12-25）**：打开 Windows 发布版点击“学习库”显示“学习库暂时无法打开”，错误为 `PathAccessException: Creation failed, path = 'C:\Users\zouha\AppData\Roaming\com.adilhanney' (OS Error: 拒绝访问., errno = 5)`。
- **根因**：`path_provider_windows` 的 `getApplicationSupportDirectory()` 需要在 Roaming AppData 下创建 `com.adilhanney\Saber`。本机从资源管理器启动的 `saber.exe` 进程完整性级别实测为 Low（`0x1000`，父 Explorer 为 Medium `0x2000`），Roaming 创建被 Windows 拒绝。不是 ACL 配置错误：同一用户 ACL 正常，低完整性令牌探针实测 Roaming 创建被拒绝，而 `AppData\LocalLow` 创建/写入成功。此问题是**上一版只验证了自动化测试与打包、未验证真实桌面启动**造成的遗漏。
- **修复**：新增 `lib/study/data/study_storage_resolver.dart`，`StudyDataLayer.openDefault()` 改用解析后的可写根目录：
  - Windows 无旧 `study.db`：优先 `%USERPROFILE%\AppData\LocalLow\Saber\study`（Low/Medium/High 均可写、跨启动方式稳定）。
  - 旧版应用支持目录已有 `study.db` 且可写：继续沿用；已有但不可写：停止并显示中文错误，不打开新的空库。
  - 回退：LocalAppData → 应用支持目录 → `%TEMP%`；每处都验证目录创建及探针文件写入/清理。全部失败时显示已尝试路径列表。
  - 非 Windows 继续使用 `getApplicationSupportDirectory()/study`。
- **验证**：新增 `test/study/study_storage_resolver_test.dart` **9 项通过**（含模拟 Roaming `PathAccessException` 恢复、旧库兼容/保护、回退顺序、真实文件系统探针）；`flutter test --no-pub test/study` 在 Android 修复前为 **57 项通过**（另含全流程 1 项，覆盖导入→浏览→AI 分析→采纳→导出）；`flutter analyze` 无 error/warning；Windows/Android 重新构建成功并生成新产物（SHA-256 见第 4 节）。独立低完整性令牌探针确认 LocalLow 可写、Roaming 拒绝（脚本在 `.toolchain/logs/`，不进入仓库）。全流程测试同时发现并修复上一导入 SnackBar 覆盖下一预览确认按钮的问题（`startStudyImport` 在打开预览前收起当前 SnackBar）。
- **实际运行证据**：修复版 Windows 版 09:29 构建完成后，本机 `%USERPROFILE%\AppData\LocalLow\Saber\study\study.db` 于 09:33:45 实际生成（98,304 字节，包含七张业务/迁移表，迁移记录 1 条、业务表为空），证明真实运行已成功初始化到可写的 LocalLow 目录。该数据库不是自动化测试产物；真实 UI 交互仍需用户确认。
- **请用户复测**：关闭旧窗口，重新运行最新 [saber.exe](<D:/DSH/STU/Saber-Study-Phase01/build/windows/x64/runner/Release/saber.exe>)（保留同目录 Release 文件），再进入“学习库”。仍未能由自动化在真实图形界面完成点击确认，若仍有错误请提供新的提示信息。

## 9. 交付后修复记录 2：Android 手机导入 JSON 报 `unknown_path`

- **用户反馈（2026-12-25）**：Android 手机在首页点“导入 JSON”，选择 `math-g7-up-knowledge-base.json` 后弹窗“无法读取文件：PlatformException(unknown_path, Failed to retrieve path., null, null)”。
- **用户文件核对**：`D:\Download\math-g7-up-knowledge-base.json` 88,221 字节，`knowledge_base` 1.0，苏科版（2024版）七年级上册，六章 60 个知识点；用真实 `study_core`（同一 Schema 与导入器）校验：`valid=true canImport=true errors=[] warnings=[]`，临时库成功插入 60 条并可导出后再校验；无重复 ID、未知字段、空必填、重复关键词、未解析引用。**文件格式没有问题**。
- **根因**：file_picker 13.6.3 Android 侧先把 SAF `content://` 文档复制到应用缓存再返回路径；在“下载/最近/第三方文档提供方”等入口选择时复制失败，Dart 收到 `unknown_path / Failed to retrieve path.`。旧界面未做 Android 专用读取，直接显示原始 PlatformException。
- **修复**：
  - Android 不再通过 file_picker 的缓存路径读取 JSON。`StudyFileService` 在 Android 调用 `MethodChannelStudyAndroidFilePicker`（通道 `saber/study/file_picker`，方法 `pickJson`）。
  - `MainActivity.kt` 打开 `ACTION_OPEN_DOCUMENT`（`*/*`，避免厂商把 `.json` 报成非 application/json 而看不到），在 `onActivityResult` 后台线程通过 `ContentResolver.openInputStream(uri)` 直接读字节，不解析文件系统路径、不复制缓存；流式读取超过 32 MiB 返回 `too_large`；显示名/权限/无数据流等均有中文错误。Activity 销毁时结束挂起的请求。
  - Dart 侧对返回字节再次校验 32 MiB，将 `too_large` 转为统一“文件过大”提示；其他错误显示中文并建议改用“文件管理/设备存储”找到 JSON 后重新选择（不再直接显示 `unknown_path` 英文栈信息）。Windows/其他平台仍走 file_picker 原实现，同时用 `lengthSync() ?? length()` 做前置大小检查。
- **测试/构建**：`flutter test --no-pub test/study` 最终 **66 项通过**（新增 `study_file_service_test.dart` 9 项：Android 分支、通道返回、取消、超限、too_large、权限/读取失败、非法载荷）；`flutter analyze` 无 error/warning（163 条 info）；`compileReleaseKotlin` 通过。Android APK 新产物 **165,077,221 字节**，SHA-256 `181b06bfc1a1918ded25af76111d577e869c331c7352ef055acbdb2e194f455b`（[app-release.apk](<D:/DSH/STU/Saber-Study-Phase01/build/app/outputs/flutter-apk/app-release.apk>)，v2 签名通过，三 ABI；该哈希为之后又包含 release Sentry 弹窗修复的最终产物）。
- **限制/请用户复测**：本环境没有 Android 真机/模拟器，新 APK 的安装、实际文件选择器交互与导入仍需用户在手机上验证。请**安装最新 APK 覆盖旧版**（同一签名，数据保留），进入学习库 → 导入 JSON → 选择 `math-g7-up-knowledge-base.json`。若仍失败，请提供新的中文提示或手机品牌/文件来源（如文件管理、微信、下载）；若提示权限/读取失败，可先改用系统“文件管理/设备存储”找到该 JSON 再选。

## 10. 交付后修复记录 3：Windows PDF 笔记保存无反应/无返回 + 启动“帮我们改善程序”弹窗

- **用户反馈（2026-12-25）**：Windows 版点“导入笔记”选 PDF 后，点左上角保存图标没反应，也没有返回主标题界面的地方；每次打开 EXE 都弹“帮我们改善程序”提示。
- **根因（PDF 保存与返回）**：本机 `D:\DSH\STU` 及其下构建产物的 NTFS 完整性标签为 **Low Mandatory Level**，`build\windows\x64\runner\Release\saber.exe` 继承 Low 标签；从资源管理器启动时 Saber 进程实测为 Low Integrity（`0x1000`）。原 Saber 把笔记保存到 `%USERPROFILE%\Documents\Saber`（普通 Medium 标签目录），Low 进程没有写入权限。编辑器 `saveToFile()` 的 `try/catch` 在 release 下不弹错误、只把状态退回 `waitingToSave`，所以左上角 `SaveIndicator` 一直显示“保存”图标（不会变成保存成功后的返回箭头），也没有其他回主页入口。PDF 导入代码本身未改。
- **根因（启动弹窗）**：这是上游的 Sentry 错误上报同意框（"Help improve Saber?"）。默认状态 `unknown` 会在首页自动弹出；在 Low 进程下共享偏好也无法可靠持久化，导致每次启动重新弹。
- **修复**：
  - 对 Release 目录递归设置 **Medium** 完整性标签：`icacls "<repo>\build\windows\x64\runner\Release" /setintegritylevel (OI)(CI)M /T /C /Q`。目录带继承标签，同目录重建后仍保持（`flutter clean` 删除重建后需重做）。设置后 Explorer 启动的 Saber 实测为 Medium（`0x2000`），恢复写入 Documents\Saber 的正常权限。
  - `lib/pages/home/home.dart` + `lib/components/home/sentry_consent_dialog.dart`：自动 Sentry 同意弹窗仅 `kDebugMode` 下显示（保留上游对话框 golden 测试）；release 不再自动弹，设置页仍提供手动开启入口。
  - `lib/data/prefs.dart`：新安装 `sentryConsent` 默认值从 `unknown` 改为 `denied`（错误上报默认关闭）。
  - 未修改原 Saber 编辑器保存引擎、PDF 模块、笔记格式或同步。
- **验证**：`browse_navigation_test`、`undo_disables_autosave_test`、`sentry_filter_test`、`home_subpage_transition_test` 共 **26 项通过**；新增 `test/sentry_consent_policy_test.dart` **2 项通过**；改动文件 `flutter analyze` 无问题；Windows 重建成功，Explorer 启动新 EXE 后进程完整性实测 Medium `0x2000`。**本环境无法用 CUA 点击真实 GUI**，所以导入 PDF→保存→返回、启动无弹窗的最终界面行为仍需用户手动确认。
- **请用户复测**：先关闭旧窗口，直接运行本次最新 [saber.exe](<D:/DSH/STU/Saber-Study-Phase01/build/windows/x64/runner/Release/saber.exe>)（必须保留同目录 Release 整套文件）。启动后应不再出现“帮助我们改善程序”提示；导入 PDF 后，左上角保存成功后应切换成返回箭头，点击可回主页。若把 Release 复制到别处，请复制到桌面等普通目录；复制回 `D:\DSH\STU` 这样的 Low 标签目录可能再次出现权限问题。

## 11. v1.4 学习库笔记关联（2026-12-25 用户确认）

### 11.1 使用入口

- **从学习库生成新笔记**：进入“学习库”→ 首页“学习笔记”卡片 →“选择内容生成笔记”，或知识库/题库列表右上角的多选生成按钮（笔记样式图标）。统一选择器可搜索、切换“知识点/题目”Tab、全选当前可见、清空，按首次勾选顺序写入同一份笔记；可填标题（留空为“学习笔记”，重名自动加序号）；题目默认包含原答案与原解析，生成前可取消“题目包含答案与原解析（有则写）”。生成后自动打开标准 Saber 编辑器，可直接修改文字；公式为嵌入图片、不可编辑；最后有一个空白页。
- **在已有笔记中插入引用**：打开任意 Saber 笔记 → 右上角“更多”→ 底部面板顶部“学习库笔记”→“插入学习库引用”→ 选择知识点/题目与是否含答案解析 → 内容追加到**末尾的新文字页**（不改变原有手写/文字/PDF 页），随后自动保存；只读笔记不可插入。原笔记内容为快照，知识点/题目变化不会自动改写；关联只记录来源。
- **双向查看**：知识点/题目详情新增“关联笔记（N）”卡片，点击存在的笔记打开编辑；缺失文件会提示“笔记文件已不存在”，可点击“清理关联”。笔记编辑器“更多”→“学习库关联”列出当前笔记记录的知识点/题目，点击打开对应详情。
- **联动**：在学习库/笔记文件管理中重命名、移动（单笔记或目录）、删除笔记，会自动更新或清理 `study_note_links`；外部直接改文件系统不会自动同步。

### 11.2 自动化与限制

- `packages/study_core`：`dart test -r expanded` **77 项通过**，`dart analyze` 无问题；覆盖 v1→v2 迁移保留旧数据、note_links 幂等/排序/反查/重命名/目录前缀移动/删除与冲突合并。
- Flutter：`flutter test --no-pub test/study` **86 项通过**（新增 9 项 builder、9 项 integration、1 项真实公式 PNG 渲染、1 项编辑器菜单）；`flutter analyze` 对改动文件无 error/warning（项目 info 级 lint 仍存在）。核心生成路径在临时目录用真实 `EditorCoreInfo` 序列化与读回验证；公式使用真实 `val_latex_flutter` 渲染并校验 PNG 头；单元/Widget 测试使用临时 SQLite/临时目录，不碰真实用户数据。
- 未人工验证：真实 GUI 中公式图片视觉大小/行内对齐/深色模式、删除/编辑图片、滚动、保存后重开、大资料多页排版；Android 真机触控/文件选择、Windows 真实图形界面完整交互、真实 AI 服务；原 Saber 手写/PDF/同步人工回归仍待用户执行。相关验收缺口不因自动化通过而关闭。
- 已知边界：不修改 `.sbn2` 格式版本；图片公式不可编辑；不支持自动更新已引用快照；无批量删除知识点/题目功能；关联表不设外键；缺失笔记需手动清理；应用内改名/移动依赖 FileManager 钩子；长内容分页为启发式（按行数/字符估算），实际页高样式可能需手动调整。
- v1.4 构建值（已被 v1.5 首页入口重建覆盖；最新值见顶部 v1.5 验证/重建与 `lastRealease/SHA256SUMS.txt`）：Windows/Android 产物与哈希当时记录为 `saber.exe` `4db7cb…c7021`、`data/app.so` `9a0709…af45`、ZIP `ced2a2…94e9`，APK **166,552,053 字节** `96bb0a…63e7`；Windows 日志 `.toolchain/logs/25-note-build-windows.log`，Android `.toolchain/logs/25-note-build-android.log`。本机 Android 构建使用了既有 Gradle 本地包/MICROSOFT JDK 临时覆盖（已恢复上游属性），并恢复被 `flutter pub get` 带入开发依赖 `integration_test` 的忽略生成文件 `GeneratedPluginRegistrant.java` 后成功；详见 `ARCHITECTURE.md` 第 11.4 节。旧版 APK 哈希（181b06…）仅代表历史版本。

## 12. v1.6 学习库管理增强：删除、难度筛选、重点标记（2026-12-26 用户确认）

### 12.1 使用方式

- **删除单条**：打开知识点详情或题目详情 → 右上角删除图标 → 阅读确认框 → “删除”。成功后返回列表并刷新数量，显示“已删除知识点/题目”。取消不删除。
- **批量删除**：知识库/题库列表右上角多选图标进入选择模式 → 勾选知识点/题目 → 底部“删除选中” → 确认框“删除 N 个知识点/题目？”→“删除”。成功退出多选并刷新；失败保留当前选择并提示。底部原有“生成笔记”仍可使用。
- **删除的影响**：只从本机学习库彻底删除；知识点会清理题目↔知识点关联、题目导入声明、其他知识点的先修/相关引用、该知识点的笔记关联记录与重点标记；题目会清理关联、AI 生成记录和题目笔记关联记录。**不会修改已有笔记正文/公式快照**；不删除附件文件；不删除整张试卷（删完题目的试卷仍保留，可能显示为 0 题试卷）。重新导入原 JSON 会重新生成条目/关联，但不会恢复已删除的重点标记。没有回收站/撤销。
- **难度筛选**：知识库筛选栏“难度：…”→ 弹窗可多选 1–5 级与“未标记难度”→ 完成。多个难度为“或”，未标记匹配没有难度的知识点；和年级、学科、章节、搜索、“只看重点”取交集。“清除难度”或筛选栏“清除筛选”重置。题库本次未加难度筛选。
- **重点标记**：知识点详情右上角星标，或知识库列表卡片星标按钮，点击即时保存；实心金色星=重点，空心=未重点。筛选栏“只看重点”只显示已标重点的知识点；取消重点后如果开启只看重点，该卡片会从列表消失。读取重点标记失败时列表仍可用，显示错误条和重试按钮；不把未加载误当重点。重点只保存在本机学习库数据库，**不写入/导出 JSON、不参与换设备同步、不进入 AI 内容**；更新/重新导入同 ID 知识点会保留重点，删除知识点后会清除。本次不支持批量标记重点。

### 12.2 自动化/构建与边界

- `study_core`：`dart test -r expanded` **93 项通过**，`dart analyze` 无问题；新增重点 6 项、删除 9 项、数据库 v3/升级适配。覆盖 v1/v2→v3 保留数据、重点幂等/UTC 时间/不导出/重新导入保留/删除清理、删除知识点全部引用清理（JSON 精确匹配）、删除题目级联清理/保留试卷、批量重复/不存在 ID、非法引用 JSON 回滚等。
- Flutter：`flutter test --no-pub test/study` **89 项通过**（新增控制器多条件筛选 1 项、`library_manage_test.dart` 2 项 UI 流程，原 86 项不回归）；覆盖难度多选/未标记/只看重点/清除、卡片星标不打开详情、详情星标写入并返回刷新、单条取消/确认、批量取消/确认、题目批量/单条删除、试卷保留、失败/空态等。改动文件 `flutter analyze` 无 error/warning（仅既有 info 风格提示）。
- 本机环境：运行 Flutter 测试/构建时 native asset 钩子重新编译 PDFium gate 如使用默认 `TEMP/TMP` 可能报 cl D8018；设 `TEMP/TMP` 到工作区可写临时目录 `.tmp_flutter_tests` 后正常。Android 构建沿用本地 Gradle/MICROSOFT JDK 临时覆盖并恢复；恢复不含开发依赖 `integration_test` 的忽略 `GeneratedPluginRegistrant.java` 后构建（详见 `ARCHITECTURE.md` 第 11.4 节环境备注）。这些是本机环境操作，不进入仓库。
- 构建/产物：Windows 与 Android 重建日志 `.toolchain/logs/27-manage-build-windows.log`、`.toolchain/logs/27-manage-build-android.log`；最新产物已覆盖 `lastRealease/`，`SHA256SUMS.txt` 以工作区文件为准。以前版本的 APK/Windows 哈希仅代表历史版本。
- 未人工验证：真实 Windows/Android GUI 点击星标/删除弹窗/多选底栏窄屏布局/难度弹窗键盘与深色模式；真机触控、安装与原 Saber 手写/PDF/同步人工回归仍未验收；无撤销/回收站、无附件 GC、题库无难度筛选、重点仅本机不同步。
