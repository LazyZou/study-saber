# 学习库阶段 2 暂停交接说明

> 后续更新：阶段 2 完成后用户已确认继续开发；阶段 3 题库界面、阶段 4 AI 功能、阶段 5 集成与最终验证结果见同目录 `FINAL-HANDOFF.md`。本文保留阶段 2 暂停时的原始交接记录。

> 日期：2026-12-25  
> 状态：**阶段 2 知识库界面已实现并通过控制器/Widget 测试与 Windows/Android Release 构建；已按要求暂停，不进入阶段 3（题库界面）、阶段 4（AI）或阶段 5（最终交付）。**  
> 本文与 `ARCHITECTURE.md` 配套；后者保留阶段 0/1 全部历史记录与工具链/构建环境细节。

## 1. 阶段 2 完成内容

- **学习库首页**
  - 知识库卡片：显示本地知识点数量，提供“进入知识库”“导入 JSON”“导出 JSON”。
  - 题库卡片显示“阶段 3”，AI 设置卡片显示“阶段 4”，均为不可点击占位，没有提前实现后续功能。
  - 明确本地优先/不自动上传说明；空库、错误与加载状态有中文提示。
- **知识库列表**
  - 按年级、学科筛选（下拉）；全文搜索（标题、摘要、正文、关键词、章节，250ms 防抖）。
  - 章节树：宽屏（≥900px）左侧面板，窄屏章节按钮打开底部抽屉；“全部章节 / 未分章节”，展开/折叠与数量统计。
  - `ListView.builder` 懒构建；卡片显示标题、年级/学科/教材版本/册次、章节路径、摘要、关键词、难度。
  - 空库引导导入与“无匹配结果”清除筛选状态。
- **知识点详情**
  - 展示章节、标题、年级/学科、教材版本/册次、难度（1–5 星）、关键词、摘要、来源、知识点编号。
  - 正文用 `gpt_markdown 1.4.2` + `val_latex_flutter` 渲染 Markdown、行内 `$...$` 与块级 `$$...$$` LaTeX；`SelectionArea` 支持选中文本；非法/不支持公式由库渲染为原始 TeX fallback，不阻塞其余内容。
  - 先修/相关知识按 ID 解析显示标题，可继续点入详情；未知引用显示“未找到（尚未导入）”。
  - 关联题目：通过 `StudyRepository.listQuestionsForKnowledgePoint` 反查 `status='confirmed'` 的 imported/manual/AI 关联（suggested/ignored 排除），显示题型、题目 ID、题干摘要；明确提示题目详情在阶段 3 接入。
- **知识库导入**
  - `file_picker` v13 选择 JSON → `StudyImportExportService.prepare` 只读校验/规划 → 预览页。
  - 预览显示文件类型、文件名、状态、知识点总数、新增/更新、附件总数/新增/更新、未知引用数。
  - 错误列表含图标、JSON 路径、字段错误说明和稳定 code；警告列表完整显示；未知引用不阻断导入。
  - 确认后调用 `formats.apply(plan)` 单事务写入；成功返回列表并刷新数量；重复导入显示更新计数。
  - 题库 JSON：校验通过的题库只显示只读预览并明确“题库 JSON 暂不在本阶段导入”，确认按钮禁用，不写入任何题目；无效 JSON 也禁用确认并保留完整错误路径。
- **知识库导出**
  - `formats.exportKnowledgeBaseBytes()` → `file_picker.saveFile` 平台保存对话框；成功/取消/失败/导出异常均有 SnackBar 提示；文件名 `saber-knowledge-base-<时间>.json`。
- **可注入文件服务与导航**
  - `StudyFileService` 隔离 `file_picker`，方便 Widget 测试注入假实现。
  - 主路由仍为 `/study`；首页通过本地 `Navigator.push` 进入列表/详情/预览，不改变 Saber 的 GoRouter 主结构。

## 2. 新增/修改文件

**Flutter UI/适配层（新增）**

- `lib/study/files/study_file_service.dart`
- `lib/study/widgets/study_markdown.dart`
- `lib/study/knowledge/knowledge_list_controller.dart`
- `lib/study/knowledge/knowledge_list_page.dart`
- `lib/study/knowledge/knowledge_chapter_tree.dart`
- `lib/study/knowledge/knowledge_detail_page.dart`
- `lib/study/knowledge/knowledge_import_preview_page.dart`
- `lib/study/knowledge/knowledge_actions.dart`

**Flutter UI/配置（修改）**

- `lib/study/study_home.dart`：占位页替换为阶段 2 首页。
- `pubspec.yaml`：新增 `gpt_markdown: ^1.4.2`。
- `pubspec.lock`：仅新增 `gpt_markdown`、`val_latex`、`val_latex_flutter`、`val_highlight`、`val_highlight_flutter` 5 个锁条目，全部为官方 `pub.dev` URL，未升级既有依赖。

**纯 Dart 核心（修改/新增）**

- `packages/study_core/lib/src/data/study_repository.dart`：新增 `listQuestionsForKnowledgePoint(id, {limit=50, offset=0})`，JOIN `questions/question_papers/knowledge_points/question_kp_links`，同 `listQuestions` 排序，limit clamp 1..500，不使用 JSON1 扩展。
- `packages/study_core/test/study_repository_kp_questions_test.dart`（新增 4 项）。

**测试（新增 `test/study/`）**

- `study_test_harness.dart`：临时 SQLite、Schema assets、样例读取、假文件服务、测试 App 启动。
- `knowledge_list_controller_test.dart`（3）
- `study_home_page_test.dart`（4）
- `knowledge_list_page_test.dart`（3）
- `knowledge_import_preview_page_test.dart`（5）
- `knowledge_detail_page_test.dart`（3）

**文档**

- `docs/study/ARCHITECTURE.md`：同步更新阶段 2 代码结构、依赖、验证记录、已知限制与下一步。
- `docs/study/STAGE2-HANDOFF.md`：本文。

未修改手写/PDF/笔记格式/同步/题库业务逻辑；仓库中的临时 Gradle 配置覆盖已在构建后恢复。

## 3. 验证结果

| 验证 | 命令 | 结果 |
|---|---|---|
| 核心单测 | `cd packages/study_core && dart test -r expanded` | **41 passed**（阶段 1 的 37 项 + 反查 4 项），退出码 0 |
| 反查静态分析 | `dart analyze lib/src/data/study_repository.dart test/study_repository_kp_questions_test.dart` | `No issues found!` |
| 阶段 2 UI/控制器测试 | `flutter test --no-pub test/study -r expanded` | **18 passed**，退出码 0；覆盖 390/800/1200 宽度无布局异常 |
| 阶段 2 静态分析 | `flutter analyze --no-pub lib/study test/study` | 无 error/warning；59 条 Saber/Flutter 新版 lint info（风格类） |
| Windows Release | `flutter build windows -v`（`CL=/utf-8`） | 退出码 0；MSBuild 0 警告/0 错误；bundle 约 62 MB |
| Android Release APK | `flutter build apk -v` | 退出码 0；`BUILD SUCCESSFUL in 6m 17s`；156.8 MB |

### 3.1 最新产物

- **Windows bundle**：`D:\DSH\STU\Saber-Study-Phase01\build\windows\x64\runner\Release\`
  - `saber.exe`：82,944 字节，SHA-256 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`
  - `data\app.so`：28,263,384 字节，SHA-256 `3f1f643099e4ea7f37a2502856982b535664f27c343bac4a72679477fd828db7`
  - 已包含 `data\flutter_assets\packages\gpt_markdown` 与 `val_latex_flutter` 字体资源。
- **Android APK**：`D:\DSH\STU\Saber-Study-Phase01\build\app\outputs\flutter-apk\app-release.apk`
  - 164,468,969 字节（Flutter 显示 156.8 MB）
  - SHA-256 `6cfafe64dd4c8ab085e5aa43dbd617a6696d67bcff5c56c12c6b9f3ed791e4f9`
  - `apksigner verify` 返回 `Verifies`，v2 签名通过；三 ABI `arm64-v8a`/`armeabi-v7a`/`x86_64` 保持。

### 3.2 阶段 0 原有功能自动化回归（只读核查结论）

- 8 条代表命令中 6 条全绿：`fm_test`（10）、`stylus_test`（6）、`editor_undo_redo_test`（1）、`editor_history_test`（1）、笔画/橡皮/选择/激光/圆形/矩形/页面/缩放等测试（21+62）。累计 **125 项通过**。
- `test/sbn_test.dart` 未全绿：**24 通过、17 失败、12 跳过**（另对 SBA 失败单独复跑 1 次，仍失败）。
  - 16 项 golden 像素差：`v18_pencil.sbn2`（4）、`v19_pens.sbn2`（3）、`v19_quill_languages.sbn2`（3）、`v6_stress_test_179.sbn`（3）、`v9_quill.sbn`（3）；属于 Windows 当前渲染/字体基线差异候选，尚未判定是否产品回归。
  - 1 项 `SBA export and import`：导入断言之后在 Windows `tearDown` 删除生成的 `.sba` 时出现文件占用 `PathAccessException errno=32`，非导入断言失败。
  - 12 项 PDF 导出 golden 因 `gs`（Ghostscript）不在 PATH 跳过；它们不是 PDF 导入/查看测试。
- **无自动化通过证据、仍需手工验证**：打字/Quill 输入与 IME；马克笔多色工具栏切换/透明度/叠色；PDF 导入与查看；完整 `.sbn/.sbn2/.sba` 入口与附件往返；Nextcloud 真网同步。
- **真机/桌面实测未完成**：`adb devices` 无设备/模拟器；Computer Use 打开 Windows release 应用时应用访问授权请求超时（`APP_ACCESS_TIMED_OUT`），未进入界面。遵循 Computer Use 规则未重试、未用脚本替代。

## 4. 验收对照

| 范围 | 状态 | 说明 |
|---|---|---|
| 阶段 0 基线/构建 | 工程完成 | 工具链、Windows/Android Release 构建通过；原有功能自动化部分绿，部分失败/跳过 |
| 阶段 0 真机与手工回归 | **未完成** | 无 Android 设备/模拟器；Windows GUI 访问授权超时；需用户或后续会话在可操作桌面完成 |
| 阶段 1 数据层/格式 | **自动化与静态分析通过** | `study_core` 41 项通过；阶段 1 原有 37 项保持通过 |
| 阶段 2 知识库 UI 功能 | **实现完成** | 首页/列表/筛选/搜索/章节/详情 Markdown+LaTeX/导入预览/导出保存均已实现 |
| 阶段 2 自动化验证 | **通过** | 18 项控制器/Widget 测试，覆盖空态、宽窄布局、导入/导出、错误处理、反查与 LaTeX fallback |
| 阶段 2 Windows/Android 打包 | **通过** | Windows 62 MB bundle、Android 156.8 MB APK，v2 签名通过 |
| 阶段 2 真机/实际桌面手工验收 | **未完成** | 未在真实 Windows/Android 设备进行系统文件选择/保存、实际渲染与持久化点击验证 |
| 阶段 3 / 4 / 5 | **未开始** | 首页仅保留不可点击的“阶段 3”“阶段 4”占位；题库 JSON 预览确认禁用 |

## 5. 已知问题与可能风险

1. **阶段 0 回归基线不稳**：16 项 golden 像素差需要确认是 Windows 字体/渲染基线造成还是本次改动回归；SBA 清理失败是测试/Windows 文件句柄问题；缺 Ghostscript 导致 12 项跳过。不能把“构建成功 + 部分自动化绿”当作阶段 0 全部验收。
2. **手工验证缺口**：无 Android 设备/模拟器；Windows GUI 应用访问授权超时。阶段 2 的系统文件选择器、保存对话框、真实键盘输入/滚动、中文字体/LaTeX 屏幕渲染、桌面窗口缩放与 Android 窄屏都还未真人操作验证。
3. **大数据性能**：知识库筛选/搜索/章节树目前在分页加载全部快照后内存处理，`ListView.builder` 只解决渲染懒加载；数万条知识点或超大正文时搜索/筛选会变慢并占内存。
4. **大文件导入内存**：`readAsBytes()` 在 32 MiB 校验之前读取整文件，超大 JSON 可能先造成内存峰值；应前置 `length()` 检查或流式限长读取。
5. **包体增长**：新增 `gpt_markdown`/`val_latex_flutter` 后 APK +18.6 MB、Windows bundle +8 MB，主要来自 LaTeX 字体与资源；需要确认可接受，或后续做字体子集化/按需加载评估。
6. **构建环境脆弱点**：PDFium/Sentry/打印插件依赖本地预置缓存、pub 缓存补丁与镜像 init 脚本；每次 `flutter pub get` 可能覆盖 pub 缓存补丁，Windows 重建需确认 `DownloadProject.cmake` 复用补丁仍在（本次阶段 2 已被 pub get 重置一次，重新应用后通过）。`flutter clean`/换机需重建这些缓存。
7. **Gradle/JDK 环境适配**：构建 APK 仍需临时把 Gradle wrapper 指向本地归档、daemon JVM 供应商改为 `MICROSOFT` 以使用 JDK 21（仓库内已恢复上游值）；换机或从干净缓存重建需准备 JBR 21 并允许正常 Gradle 下载，或重新应用同样的本地适配。
8. **小范围信息提示**：`flutter analyze` 59 条 info 属风格 lint，不影响构建；若项目要求零 info，可统一用 Saber 的 `new` 构造简写/省略显式类型。
9. **状态恢复语义**：列表导入成功后会重新加载并保留当前筛选条件（若筛选仍有效）；未做知识点编辑/删除 UI，这符合阶段 2 范围，后续若要删除需补数据层方法与确认流程。

## 6. 优化思路（待确认优先级）

**P1 — 进入阶段 3 前值得处理**

- 补 Windows/Android 手工冒烟（或可用的 Android 模拟器），至少覆盖知识库导入、筛选、详情阅读、导出保存与重启持久化，并回归原笔记/PDF 关键路径。
- 处理阶段 0 自动化基线：确认/更新 golden 基准或记录 Windows 差异；修复 SBA 测试文件句柄释放；在 CI/本机加入 Ghostscript 或明确跳过策略。

**P2 — 阶段 2 体验/性能优化**

- 导入前置大小检查：`FilePicker.pickFile` 后先用 `length()` 检查 32 MiB 上限，避免超大文件先整块读入；对应增加服务层/流程错误测试。
- 知识库大库查询下推：增加 SQL 查询/分面/计数接口（年级/学科/关键词），章节路径增加规范化辅助表/索引；在需要时引入 SQLite FTS5（中文短词需评估 trigram/自定义分词）。
- 主题一致性：让详情 Markdown 的标题/代码/表格/公式颜色跟随 Saber 的亮/暗主题与自定义配色，检查桌面与移动端字体缩放。
- 资源体积优化：分析 `val_latex_flutter` 字体打包与 `gpt_markdown` 高亮依赖，考虑字体子集/按需资源；移除未使用功能带来的包体增长。

**P3 — 后续阶段架构复用（阶段 3+）**

- 复用 `StudyFileService`、导入预览组件、`StudyMarkdownView` 与 `KnowledgeListController` 的响应式模式构建题库列表/详情/筛选。
- 阶段 3 才启用题库 JSON 的确认入库与题库导出 UI；届时对现有 `KnowledgeImportPreviewPage` 的“题库 JSON 暂不在本阶段导入”分支做替换，并补题库预览/确认/往返测试。
- 阶段 4 再引入安全存储 API Key、AI 配置测试、解析/关联建议与假 Provider 测试，不在本阶段提前实现。

## 7. 复现与日志

- 工作目录：`D:\DSH\STU\Saber-Study-Phase01`
- 环境：`source D:/DSH/STU/.toolchain/env.sh`（Git Bash）或新开 PowerShell 使用已写入的用户环境变量（`JAVA_HOME`、`ANDROID_HOME`、`ANDROID_NDK*`、`RUSTUP_HOME`、`CARGO_HOME`、`PUB_CACHE`、`GRADLE_USER_HOME`、`CL=/utf-8` 等）。
- 阶段 2 测试日志：`.toolchain/logs/11-stage2-study-core-test.log`、`.toolchain/logs/09-stage2-test-all-final.log`
- 阶段 2 构建日志：`.toolchain/logs/10-stage2-build-windows-4.log`、`.toolchain/logs/12-stage2-build-apk.log`
- 静态分析：`.toolchain/logs/08-stage2-analyze-final.log`
- 阶段 0 自动化回归：由只读子任务执行，原始命令结果见本文件第 3.2 节及 `ARCHITECTURE.md` 第 6.3 节；根项目测试缓存/生成物已清理，仅保留 `test/study/` 新增测试文件。

**当前暂停点：等待用户确认阶段 2 实现与后续优先级；未自行开始阶段 3/4/5。**
