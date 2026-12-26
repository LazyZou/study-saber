# 学习库架构与最终交付记录（阶段 0–5）

> 更新日期：2026-12-25。本文记录 Saber 学习库从阶段 0 到阶段 5 的工程实现、架构、验证结果与已知限制。
> **状态**：阶段 0–5 的工程实现已完成，`study_core` 57 项测试与学习库 Flutter **66 项**测试全部通过，Windows 与 Android 最终重新构建成功。
> **未完成/未验证**：Windows/Android 真机与真实图形界面手工验收、系统文件选择/保存对话框人工点击、真实 AI 服务/真实系统安全存储的端到端验证、阶段 0 原有功能的完整人工回归仍未完成；根项目已有自动化基线中仍有 golden 像素差异、SBA Windows 清理文件占用与缺 Ghostscript 跳过项（详见第 9 节）。不能把“构建/自动化通过”表述为“真机验收通过”。最新交接与使用说明见 [FINAL-HANDOFF.md](FINAL-HANDOFF.md)。

> **交付后修复（2026-12-25）**：用户实测 Windows 版点击“学习库”出现 `PathAccessException ... C:\Users\zouha\AppData\Roaming\com.adilhanney (errno = 5)`。已定位为本机从资源管理器启动的发布进程处于 Low Integrity（`0x1000`），无法在 Roaming AppData 创建目录；已新增 `StudyStorageResolver`，Windows 默认改用 Low/Medium/High 均可写的 `%USERPROFILE%\AppData\LocalLow\Saber\study`，保留已有 `study.db` 的旧目录兜底并支持 LocalAppData/临时目录回退。详见第 5.2、6.4 节。
>
> **交付后修复 2（2026-12-25）**：用户 Android 手机导入 `math-g7-up-knowledge-base.json` 弹窗 `PlatformException(unknown_path, Failed to retrieve path., null, null)`。已确认用户文件格式完全有效（`study_core` 校验 0 错误/0 警告，60 个知识点可导入并导出再校验）；失败来自 `file_picker` Android 侧把 SAF 文档复制为缓存路径时返回 `unknown_path`。已增加 MainActivity 原生 MethodChannel，直接通过 `ContentResolver` 读取所选文档字节（带 32 MiB 流式上限与中文错误），Android 不再走 file_picker 的路径获取；新增 9 项文件服务测试。详见第 6.5 节。
>
> **交付后修复 3（2026-12-25）**：用户 Windows 版导入 PDF 笔记后点左上角保存图标无反应、也找不到返回主界面入口，且每次启动弹出“帮我们改善程序”提示。已定位：`D:\DSH\STU`（包括构建产物 Release 目录与 `saber.exe`）继承了 **Low Mandatory Label**，资源管理器启动的 Saber 进程实测为 Low Integrity（`0x1000`），无法写入正常的 `Documents\Saber` 笔记目录和 Roaming 偏好文件；原 Saber 编辑器保存失败时在 release 下静默返回，SaveIndicator 保持“保存”图标而不会变成返回箭头。已把 Windows Release bundle 递归设为 **Medium** 完整性标签（实测 Explorer 启动进程为 `0x2000`）；并在 release 构建关闭自动 Sentry 同意弹窗、让新安装默认拒绝错误上报（设置页仍可手动开启）。详见第 6.6 节。

> **v1.4 学习库笔记关联（2026-12-25 用户确认）**：新增“学习库 → 可编辑 Saber 笔记”的关联能力：首页统一混合选择器/知识库与题库列表多选生成标准 `.sbn2` 笔记、已有笔记菜单“插入学习库引用”、知识点与题目详情“关联笔记”、编辑器“学习库关联”来源列表、FileManager 重命名/移动/删除联动。关联存于学习库 SQLite v2 的 `study_note_links` 表；公式转 PNG 内嵌于 Quill 图片 embed，其余为可编辑富文本；**不改 `.sbn2` 格式版本、手写/PDF/同步引擎或 JSON schema 1.0，不写 AI 解析**。详见第 11 节。

> **v1.5 首页入口调整（2026-12-25 用户要求）**：学习库不再只在设置页里，而是作为首页主导航的一级标签“学习库”（与“白板”同级，手机底部导航、桌面左侧导航、Linux 顶栏均出现），点击直接进入学习库（`/home/study`，`HomePage.studySubpage = 'study'`）。原设置页“学习库”快捷入口与 `/study` 路由保留。修改 `lib/pages/home/home.dart`（新增 subpage 与 `StudyHomePage` body 分支）、`lib/data/routes.dart`（`HomeRoutes.routes` 在“白板”后、“设置”前新增“学习库” destination，5 个 destination 与 `HomePage.subpages` 索引严格一致；浏览入口仍索引 1、白板退出保存检查不受影响）；新增 `test/home_study_tab_test.dart`（route 映射一致性、phone/tablet 点击图标进入等）。

> **v1.5 验证与重建**：`test/home_study_tab_test.dart`、`test/home_subpage_transition_test.dart`、`test/routes_test.dart` 共 **6 项通过**；改动文件 `flutter analyze` 无 error/warning（仅项目既有 info 风格提示）。Windows `flutter build windows --release --no-pub` 退出码 0（`Building Windows application... 299.6s`），重建后 `saber.exe` 82,944 字节（SHA-256 `4db7cb…c7021` 未变）、`data/app.so` 29,049,816 字节（SHA-256 `ba8158f561f708e29e6075f0216fd574eaa34a8200d4cb6655353ebdd247dcaa`）、`Saber-Study-Windows-x64.zip` 27,645,261 字节（SHA-256 `0db86a7a6fda1bc4e44db0fb5fc904065eca8c2dbeb1a51f0f4761ae59570b9a`）。Android 最终退出码 0（`assembleRelease` 410.5s，`Built ... app-release.apk (158.8MB)`），APK **166,552,245 字节**，SHA-256 `0fb8b9c34d53c688dadc606df62a2a5a770509285ecd3b34ea0ed91391575e5d`，v2 签名验证通过；Gradle/daemon 临时属性已恢复上游值，忽略的 `GeneratedPluginRegistrant.java` 保持不含开发插件版本。产物已同步 `lastRealease/`、设 Medium 标签并重生成 `SHA256SUMS.txt`。真机/真实 GUI 点击验收仍未进行。

> **v1.6 学习库管理增强（2026-12-26 用户确认）**：知识库/题库新增本机彻底删除（详情单条 + 列表多选批量；事务清理关联；不删试卷/附件文件，笔记正文不变）；知识库新增难度多选筛选（1–5 级 + 未标记难度）与“重点”本机标记（详情/列表星标 + 只看重点，只存本机不导出 JSON）；数据库升级 **v3**（`study_key_knowledge_points`）。详见第 12 节。

## 1. 上游基线与个人分支

- 上游仓库：<https://github.com/saber-notes/saber>
- 固定 release tag：`v1.38.0`（不使用 `main`）；上游 tag 提交：`a817561306e4ffefbf025fc521a77ce5c1d1e5b3`
- 本地个人分支：`study-tool`；基线快照提交：`d909fcb73d65c3625a650c99fb23abc8eefbe46c`
- 本地 tag `v1.38.0` 指向上述本地快照；它不是上游 commit SHA（工作区是上游 tag 完整文件快照重新初始化的本地仓库，不含上游完整历史）。上游原始提交仍以上一行 SHA 为准。
- 保留上游 `LICENSE.md` 与全部第三方许可；未修改原 Saber 的手写/打字/PDF/笔记格式/Nextcloud 同步代码。

## 2. 工具链与构建

### 2.1 本机已验证工具链

本机起始没有移动端/桌面构建工具。本次在 `.toolchain/`（不提交）与 Visual Studio Build Tools 中准备：

| 组件 | 版本/说明 |
|---|---|
| Flutter / Dart | 3.50.4 stable（framework `fd84ba6db8`，engine `9cd60c2018`），Dart 3.14.4 |
| Android SDK | platform-tools 37.0.3；platforms 37.0/36/35/34；build-tools 37.0.0/36.0.0；CMake 3.22.1 |
| Android NDK | Flutter 3.50.4 默认 `28.2.13676358`（Gradle/C++ 打包）与上游 CI 指定 `29.0.14206865`（Rust 原生插件）；两者均已安装 |
| JDK / Gradle | Microsoft Build of OpenJDK 21.0.13.1 LTS；Gradle 9.5.0 wrapper（本地归档 SHA-256 `a3c4ba4aca8f0075688b9c5b18939fd28e8cb4357c227da5c1d9f38343791439`） |
| Visual Studio | Build Tools 2022 17.14.47（MSVC 14.44、Windows SDK 10.0.26100.0、VCTools + ATL） |
| Rust | 1.97.1；targets `x86_64-pc-windows-msvc`、`aarch64-linux-android`、`armv7-linux-androideabi`、`x86_64-linux-android` |
| 测试 SQLite DLL | SQLite 3.55.0 官方 64 位 `sqlite3.dll`，仅 `dart test` 使用，不进入仓库 |

`CL=/utf-8`、`JAVA_HOME`、`ANDROID_HOME`、`PUB_CACHE`、`RUSTUP_HOME/CARGO_HOME` 等由 `.toolchain/env.sh` 导出。Flutter Doctor 对 Flutter、Android toolchain、Visual Studio 全绿；Chrome 缺失与 `maven.google.com` 检查超时是已知环境提示，不影响 Windows/Android 构建。

### 2.2 标准构建命令

```powershell
cd <repo>
flutter pub get
flutter build windows
flutter build apk
cd packages/study_core
dart pub get
dart test -r expanded
```

Windows 需要 VS 2022 C++ 桌面开发与 ATL；Android 需要 Android SDK/NDK、JDK 21 与 Rust Android targets（上游 CI 设置 `ANDROID_NDK=29.0.14206865`）。

### 2.3 本机环境工作区（不进入仓库）

为完成本机构建使用了以下本地缓存/适配；仓库内 Gradle 两个配置文件最终已恢复上游值：

- `pubspec.lock` 使用官方 `pub.dev` URL；本机 `PUB_HOSTED_URL` 镜像仅用于下载缓存，不写入锁文件。
- `pdfium_dart 0.4.3` 钩子下载 `chromium/8125` 的 URL 编码错误 → 已从官方 release 正确路径下载四个平台归档、按包内固定 SHA-256 校验并预置到 `.dart_tool/hooks_runner/shared/pdfium_dart/build/chromium_8125/`。
- `printing` 在 Windows 下载 PDFium 106.0.5200.0 因 schannel 失败 → 将已解压 PDFium 放到 `build/windows/x64/pdfium-src`，并在 pub cache 的 `printing-5.14.3/windows/DownloadProject.cmake` 加“已有 PDFiumConfig.cmake 则复用”的本地补丁（`flutter pub get` 可能重写该插件文件）。
- `sentry_flutter` 的 sentry-native 0.17.8 下载失败 → 使用官方 release zip 解压到 `build/windows/x64/_deps/sn-src` 并写入 `.sentry-native-stamp`。
- Gradle 使用本地校验发行包、`.toolchain/gradle-home/init.d/aliyun-mirrors.gradle` 只重写既有 Maven 仓库 URL，并安装 NDK 28.2.13676358；构建 APK 时临时将 `android/gradle/wrapper/gradle-wrapper.properties` 指向本地 Gradle、将 `android/gradle/gradle-daemon-jvm.properties` 的 `toolchainVendor` 设为 `MICROSOFT`，**构建后已恢复上游值**（`https://services.gradle.org/.../gradle-9.5.0-all.zip`、`JETBRAINS`）。
- `android/fallback-key.jks` 被上游 `.gitignore` 忽略，但工作树保留；其 Git blob SHA-1 为 `f991a9c0e35cb7b41ea9f3cb205d29849b0d4f6f`，重新打 APK 时不可删除。
- `flutter clean` 或换机后上述缓存/补丁需要重新准备；未修改 Saber 的 PDF/笔记模块、依赖范围或笔记格式。

## 3. 入口与对原 Saber 的改动

### 3.1 入口

- 路由：`RoutePaths.study = '/study'`（`lib/data/routes.dart`），在 `lib/main.dart` 注册。
- 设置页顶部入口按钮 `SettingsButton(title: '学习库')` → `context.push(RoutePaths.study)`（`lib/pages/home/settings.dart`）；未增加第五个主导航 destination。
- `StudyHomePage`（`lib/study/study_home.dart`）是学习库首页，卡片全部可用：
  - **知识库**：显示本地知识点数；进入、导入 JSON、导出知识库 JSON。
  - **题库**：显示本地题目数；进入、导入 JSON、导出题库 JSON。
  - **AI 设置**：进入 OpenAI 兼容接口配置页（密钥安全存储、测试连接、保存/清除）。
- 页面间使用 `Navigator.push`（`/study` 内部）；知识库 → 知识点详情，题库 → 题目详情 → 知识点详情；导入预览确认后回到来源页并刷新。

### 3.2 仓库改动文件

- 新增 Flutter 代码：`lib/study/**`。
- 新增纯 Dart 包：`packages/study_core/**`（SQLite/格式/仓库/测试）。
- 新增测试：`test/study/**`。
- 新增文档/格式：`docs/study/**`、`HANDOFF.md`。
- 修改：`lib/main.dart`、`lib/data/routes.dart`、`lib/pages/home/settings.dart`、`pubspec.yaml`、`pubspec.lock`，以及 Flutter 自动生成的插件注册文件（`windows/`、`linux/`、`macos/`）。
- `pubspec.yaml` 学习库相关依赖：`sqflite`、`sqflite_common_ffi`、`sqlite3_flutter_libs`、`gpt_markdown: ^1.4.2`（传递依赖 `val_latex_flutter`/`val_latex`/`val_highlight`/`val_highlight_flutter` 1.0.0）、本地 `study_core`、两份 Schema assets。阶段 3/4 复用已有的 `file_picker`、`http`、`flutter_secure_storage`，**阶段 3–5 未新增第三方依赖**；`pubspec.lock` 无镜像 URL。
- 未修改：`lib/pages/editor/**`、`lib/components/canvas/**`、`packages/sbn/**`、PDF 渲染/资产代码、Nextcloud 同步代码、`android/app/**` 业务代码、任何 `.sbn2` 读写逻辑、`LICENSE.md`。

## 4. 阶段完成情况

| 阶段 | 范围 | 工程状态 |
|---|---|---|
| 0 | 上游 v1.38.0 基线、`/study` 入口、工具链、Windows/Android 首次构建、既有自动化只读回归 | 工程与打包完成；自动化基线有已知失败/跳过；**真机与人工回归未完成** |
| 1 | 两份 JSON Schema、格式 README/样例/提示词、SQLite 表与迁移、模型、校验器、导入预览、原子写入、附件去重、按 ID 合并/保留个人数据、导出 | 完成，由 `study_core` 测试验证 |
| 2 | 学习库首页、知识库列表/筛选/搜索/章节、详情 Markdown+LaTeX/关联、导入预览、导出、文件服务与 18 项测试 | 完成，自动化与打包通过；真机手工未完成 |
| 3 | 首页题库卡片、题库列表/筛选搜索、题目详情（题干/选项/附件图/答案显隐/原解析与 AI 解析分区/关联状态/手动关联添加与撤销）、题库导入确认与导出、17 项仓库写入测试及题库相关 UI/控制器测试 | 完成，自动化与打包通过；真机手工未完成 |
| 4 | AI 设置、平台安全存储、OpenAI 兼容客户端、中文提示词（版本 1）、本地候选知识点选择、严格 JSON 校验、生成保存/重新生成/采纳与忽略、AI 标识/冲突/依据不足提示、错误与超时处理及测试 | 完成；真实模型服务端到端请求未在本环境验证 |
| 5 | 首页/导入预览/路由整合、三端自适应 UI 与中文文案、文件大小前置校验、全量学习库测试、最终 Windows/Android 构建、文档与交付说明 | 工程集成、自动化、构建与文档完成；**真机/人工验收仍未完成** |

## 5. 代码结构与数据设计

### 5.1 代码结构

```text
lib/study/
  study_home.dart                       # 学习库首页：知识库/题库/AI 设置卡片，数量刷新，导入/导出
  data/study_data_layer.dart            # Flutter 组合根：应用支持目录、平台 sqflite 工厂、Schema assets、asset store
  data/study_storage_resolver.dart      # Windows 可写数据目录解析：LocalLow 优先、旧支持目录兼容、写探针与中文错误
  files/study_file_service.dart         # Windows 用 file_picker + 长度前置检查；Android 用 MainActivity 原生通道直接读 SAF 字节（32 MiB 流式上限、中文错误）
  formats/study_schema_assets.dart      # 从 Flutter assets 加载两份 Schema
  widgets/study_markdown.dart           # Markdown + 行内/块级 LaTeX（gpt_markdown，禁用流式）
  knowledge/
    knowledge_list_controller.dart      # 分页读取、筛选/搜索/章节树、统计
    knowledge_list_page.dart            # 列表、搜索、年级/学科/章节筛选、导入/导出
    knowledge_chapter_tree.dart         # 章节目录/未分章节
    knowledge_detail_page.dart          # 元数据、Markdown/LaTeX、关联知识点/关联题目
    knowledge_import_preview_page.dart  # 共享导入预览：知识库与题库均可确认；计数、错误/警告、禁用/回滚
    knowledge_actions.dart              # startStudyImport/exportStudyDocument/importResultMessage
  questions/
    question_list_controller.dart       # 分页读取全部试卷/题目（含 personal 以显示 AI 标记）、年级/学科/试卷/题型/搜索筛选
    question_list_page.dart             # 题库列表、筛选条、AI 标记、导入/导出、空态/错误态
    question_detail_page.dart           # 题干/选项/附件图、答案显隐、原解析/AI 解析、冲突/依据不足、手动关联/AI 建议采纳忽略、AI 分析
  ai/
    study_ai_config.dart                # Base URL/模型/API Key 模型与校验、endpointUri、SecureStudyAiConfigStore（flutter_secure_storage）
    study_ai_prompts.dart               # 中文系统提示词、用户上下文拼接、studyAiPromptVersion = '1'
    study_ai_candidates.dart            # 已确认关联优先 + 同年级同学科学科文本匹配，最多 8 个候选片段
    study_ai_service.dart               # OpenAI 兼容 HTTP 客户端、解析/校验/丢弃非法建议、TestConnection、生成结果模型、AI 依赖容器
    study_ai_settings_page.dart         # 设置 UI、隐私提示、本地 HTTP 提示、显示/隐藏 Key、保存/测试/清除
packages/study_core/
  lib/study_core.dart                   # 公开导出
  lib/src/data/study_models.dart        # KnowledgePoint/Question/PersonalLink/AiGeneration 等
  lib/src/data/study_database.dart      # StudyStoragePaths、打开数据库/迁移
  lib/src/data/study_migrations.dart    # user_version 2（v1 建表 + v2 note_links）与表/索引
  lib/src/data/study_repository.dart    # 读取、反查、手动/AI 关联写入、AI 生成保存与采纳
  lib/src/data/study_asset_store.dart   # 附件内容寻址、哈希校验
  lib/src/formats/*                     # Schema/语义校验、导入预览、原子导入/导出
  test/*                                # 57 项纯 Dart 测试
test/study/                             # 66 项知识库/题库/AI/存储解析/全流程/文件服务测试及测试夹具
docs/study/
  ARCHITECTURE.md                       # 本文
  FINAL-HANDOFF.md                      # 最终交接、使用、验收与限制
  DEVELOPMENT-DESIGN.md                 # 开发设计基线（与工作区根同名文件同步，v1.1）
  STAGE2-HANDOFF.md                     # 阶段 2 暂停时的历史交接（顶部注明已被最终交接取代）
  formats/                              # Schema、格式 README、样例、外部 AI 提示词文档
```

核心包 `study_core` 不依赖 Flutter/Saber editor/PDF/sync；可用 `dart test` 独立测试。Flutter 壳层通过 `StudyDataLayer.openDefault()` 使用 `StudySchemaAssets.load(rootBundle)`；Android/iOS 走 `sqflite` 平台工厂，Windows/桌面/测试走 `sqflite_common_ffi`。测试用 no-isolate FFI 工厂与 `tester.runAsync` 准备真实文件/事务，不接触用户数据库。

### 5.2 SQLite 与存储

- `PRAGMA user_version = 3`，每次连接 `PRAGMA foreign_keys = ON`；`StudyMigrations` 按顺序执行 `_createVersion1`、`_createVersion2`（`study_note_links`）与 `_createVersion3`（`study_key_knowledge_points`），未知版本/降级抛 `StateError`；`study_schema_migrations` 记录版本与时间。
- 数据目录（数据库 `study.db`，附件目录 `assets/`，独立于 Saber 笔记与笔记资产）：
  - 非 Windows 平台：`getApplicationSupportDirectory()/study`。
  - Windows：由 `StudyStorageResolver` 先调用应用支持目录（`%APPDATA%\com.adilhanney\Saber\study`）检查是否已有 `study.db`；**已有则继续使用该旧目录**（若旧目录不可写则停止初始化并提示，避免悄悄打开空白书库）。没有旧库时优先使用 `%USERPROFILE%\AppData\LocalLow\Saber\study`（Low/Medium/High 完整性进程都可写，且稳定不随启动权限切换）；随后依次尝试 `%LOCALAPPDATA%\Saber\study`、应用支持目录、`%TEMP%\Saber\study`；每个候选都先创建目录并写入/删除探针文件验证可写性。全部失败时抛出含中文说明与已尝试路径的 `StudyStorageException`。Windows 默认改用 LocalLow 是为了兼容本机发布进程以 Low Integrity 启动、无法写 Roaming AppData 的问题；原版路径只作为已有数据兼容。
- 表：`knowledge_points`（年级/学科索引，引用 ID 列表为 JSON 文本）、`question_papers`、`questions`（`question_order`、`knowledge_point_ids_json`、`paper_id` 外键）、`question_kp_links`（`(question_id, knowledge_point_id)` 主键；`source` imported/manual/ai；`status` suggested/confirmed/ignored；reason/confidence/时间；CHECK imported/manual 必须 confirmed；知识点 ID 不设外键以保留未知引用）、`study_assets`（SHA-256、MIME、字节数、相对路径）、`ai_generations`（题目、模型、提示词版本、生成时间、原始/解析结果、建议 JSON、`insufficient_basis`、`adopted`；部分唯一索引每题最多一条 adopted；**不存 API Key**）、`study_note_links`（`note_path`、`item_type` knowledge_point/question、`item_id`、`created_at`；复合主键；`idx_study_note_links_item`；无外键以允许保留缺失来源）、`study_key_knowledge_points`（`knowledge_point_id` 主键、`created_at`、索引 `idx_study_key_kps_created`；本机重点标记，无外键，不参与 JSON 导入导出）。

### 5.3 导入/导出与个人数据语义

- 校验：文件大小上限 32 MiB（`StudyFileService` 先在 picker 返回的文件上做 `length()` 预检查并给出中文提示，再由 `StudyValidator` 校验）、UTF-8、JSON 语法、`schema_version`/`type`、Draft-07 Schema、语义（重复 ID、引用、选择题选项、Base64/MIME/大小、日期等）；错误含 JSONPath 与稳定 code，预览列出完整错误/警告；无效文件不写入。
- 写入：附件先写临时文件后原子改名到内容寻址路径；SQLite 多表写入单事务；失败回滚并清理本次新建未引用附件；按 ID 合并，内容未变不重写；文件缺失的本地记录不删除；已有题目的 `personal` 导入时忽略、新题目才恢复 personal；题目导入声明变化仅增删导入行，manual/AI 行不因声明变化删除。
- 导出：内存中生成格式化 UTF-8 JSON（2 空格缩进 + 换行），数组/引用排序稳定，附件从本地读回并校验 SHA-256/大小（缺失或损坏抛 `StudyExportException`）。知识库/题库导出均通过 `StudyFileService.saveStudyJson` 调系统保存对话框，支持取消。
- 共享 `KnowledgeImportPreviewPage`：知识库显示知识点/附件/新增/更新/未知引用；题库显示试卷、题目、附件、新增、更新、未知引用。两者有效时均可确认写入，导入后来源列表刷新；题库 JSON 不再被禁用。
- 模型/导入导出不覆盖原答案/原解析；AI 记录独立保存并在 `exportQuestionBankBytes()` 中随 personal 导出，但其中不含 API Key。

### 5.4 关联与 AI 写入语义（阶段 3/4 新增）

- `StudyRepository.addManualLink`：事务内校验题目和知识点存在；`imported confirmed` 保持不降级；其他已有行升级为 `manual confirmed`；否则插入。
- `removePersonalLink`：只删 `source != 'imported'` 的行（manual 或 AI；AI 已确认也可撤销），永不删除导入声明行，返回是否删除。
- `updateAiLinkStatus`：只更新 `source='ai'` 的该对关联状态（采纳→confirmed、忽略→ignored，也允许恢复 suggested），不改 source/reason/confidence。
- `saveAdoptedAiGeneration`：事务内把该题旧 adopted 置 0、插入新生成记录（adopted=1）、删除旧 AI `suggested/ignored` 行、保留 AI confirmed/manual/imported；仅对“知识点存在且该对无任何行”的新建议插入 `ai/suggested`，非法/不存在/已有确认的跳过；失败整体回滚。`getAdoptedAiGeneration` 返回最新已采纳记录。
- 当前 UI 中：导入声明显示的关联来自题库 JSON，不能在本机 UI 撤销（需更新 JSON 后重新导入）；手动的确认关联与 AI 已采纳关联可撤销；AI 建议可采纳/忽略；未知知识点显示“未找到”与 ID。

## 6. 功能与安全设计

### 6.1 知识库与题库

- **知识库**：首页卡片/知识库页标题年级、学科、章节树（≥900 宽侧栏，窄屏底部抽屉）、全文搜索（标题/摘要/正文/关键词/ID/章节）、筛选与清除、空态/错误重试；详情显示元数据、Markdown/LaTeX、关键词、摘要、来源、先修/相关知识（缺失显示未找到）、反查关联题目，Markdown 静态渲染并支持选择文本。
- **题库列表**：标题区搜索（题干/选项/解析/答案/ID/试卷标题）、年级/学科/试卷/题型下拉、清除筛选；显示第 N 题/题型/题干摘要/试卷·年级·学科/题目 ID/“已有 AI 解析”标记；列表用 `ListView.builder`。
- **题目详情**：显示试卷、题型/年级/学科/难度/分值、题干 Markdown/LaTeX、选项（A/B/…）、附件图（`Image.memory`，附件经 SHA/大小校验读入；第一版不解析 PDF，非图片或损坏附件显示明确错误占位）。**答案与解析默认隐藏**；点击“显示答案”才显示原题答案/原题解析、AI 答案/AI 解析正文、模型/提示词版本/生成时间、AI 生成标识、依据不足提示、AI/原答案冲突提示与丢弃建议提示；“隐藏答案”可再次收起。原答案/原解析字段不会被 AI 覆盖。
- **关联管理**：分区显示已确认关联（导入/手动/AI 已采纳）与 AI 建议；AI 建议显示置信度/理由，并提供“采纳/忽略”；手动和 AI 已确认关联提供“撤销关联”；“添加关联”打开可搜索知识点选择底部面板（排除已确认），写入后立即刷新；导入声明标注“来自题库 JSON 的导入声明”；已解析知识点可点“查看知识点”进入知识库详情。
- **题库导入/导出**：首页与题库页均可选 JSON → 预览（错误/警告/计数）→ 确认写入 → 列表刷新；导出题库 JSON。

### 6.2 AI 配置、请求与解析

- **设置页**：Base URL（默认空；兼容 `/v1` 基地址，自动追加 `/chat/completions`，已以 `/chat/completions` 结尾不重复追加）、模型名、API Key（默认掩码、可切换显示/隐藏）；保存、测试连接（短超时 20s）、清除（二次确认）。首次/保存页均有隐私说明：仅手动触发时发送当前题目、原答案/原解析（如有）与必要候选知识点片段；不上传整本教材/整个知识库；Key 只进系统安全存储，不进数据库/日志/导出。
- **URL 安全策略**：仅允许 `https` 或本机/局域网 `http`（`localhost`、`127.0.0.1`、`::1`、`0.0.0.0`、`10.*`、`192.168.*`、`172.16–31.*`、`*.local`）；公网 HTTP 被阻止并提示改用 HTTPS；本地 HTTP 设置页显示“流量未加密”提示。本地服务可留空 Key 或填占位值；远程服务需真实 Key。
- **安全存储**：生产使用 `SecureStudyAiConfigStore`（`flutter_secure_storage` 的 Windows 凭据管理器/Android Keystore 支持存储），以单个 JSON 保存 Base URL/模型/Key；测试用内存 fake 或插件 mock，不写真实凭据；`StudyAiConfig.toString()` 隐去 Key；HTTP 错误不返回请求头或 Key；客户端不记录 Key。
- **触发**：只有设置页“测试连接”和题目详情“AI 分析/重新生成 AI 解析”会发网络请求；无自动请求、自动上传或后台轮询；无配置/无网/失败时学习库本地功能仍可用；未配置时题目详情弹窗引导去设置。
- **上下文**：`selectStudyAiCandidates` 先放已有已确认关联知识点（含手动/导入/AI 采纳，即使超出 8 个也保留），再按同年级同学科用题干/选项与知识点标题、关键词、末级章节的简单文本匹配排序，最多补至 8 个候选；候选仅发送 ID/标题/年级学科/章节/关键词/摘要或 420 字内容片段，不发送整库。这不是向量检索，不做自动全库上传。
- **提示词**：`study_ai_prompts.dart` 中中文系统提示词与用户上下文拼接；`studyAiPromptVersion = '1'`；要求只输出一个 JSON 对象、字段 `answer`/`explanation_markdown`/`suggested_links`（`knowledge_point_id`、`reason`、`confidence`）/`insufficient_basis`；只允许候选 ID、不编造引用、依据不足标记 true、保留原答案由界面处理冲突。
- **HTTP**：`HttpStudyAiClient` 调用 OpenAI 兼容 `POST {base}/chat/completions`，请求体含 `model`、`stream:false`、`temperature:0.2`、system/user messages；仅在有 Key 时加 `Authorization: Bearer`；超时默认分析 60s/测试 20s；非 2xx、无 `choices`、无 `message.content`、不可解析 JSON、超时、Socket/握手/Client 失败均有中文可读错误；错误截断响应摘要不包含 Key/请求头。
- **结果校验**：本地解析 JSON（容错剥离 Markdown 代码围栏），字段缺失/类型错误整条拒绝并不写库；`suggested_links` 逐项检查类型/confidence 0–1/去重/ID 必须在本次候选集内，不在候选集或不存在于本地的 ID 丢弃并在结果中报告 `droppedSuggestions`（UI 显示“已忽略 N 条无效关联建议”）；AI 服务返回合法但 `insufficient_basis=true` 时 UI 显示依据不足警告。
- **持久化与展示**：成功解析后 `toGeneration(id:)` 写 `adopted=1`；重新生成把旧 adopted 置 0 并保留历史（`ai_generations` 多条，界面可显示记录数提示）；生成的 `suggested_links` 经仓储按存在/无冲突规则写为 AI 建议，采纳后才变 confirmed；用户忽略变 ignored；AI 答案/解析/建议均有“AI 生成/建议”标签；原答案与 AI 答案不同时显示冲突提示，不覆盖原字段；失败/超时/非法输出不会写入 adopted 记录或半成品关联。

### 6.3 导入大小前置优化与共享流程

- `StudyFileService.pickStudyJson` 在读取字节前先 `file.length()` 检查 `StudyLimits.maxImportBytes`（32 MiB），超限立即抛 `StudyFileTooLargeException` 并显示中文“文件过大/超过导入上限 X MiB”对话框，避免先读完大文件。
- `pickStudyJson`/`saveStudyJson` 统一服务知识库与题库 JSON；`startStudyImport`、`exportStudyDocument`、共享预览页与结果消息同时覆盖两种文档类型。
- 保留知识库列表/题库控制器现有内存筛选（见限制）；已优化的选项是减少重复 UI 流程与前置内存峰值，而非改写 SQLite 查询。

### 6.4 Windows 可写数据目录修复（交付后实测问题）

- **现象**：最终 Windows 发布版从资源管理器启动后，点击“学习库”显示“学习库暂时无法打开”，错误为 `PathAccessException: Creation failed, path = 'C:\Users\zouha\AppData\Roaming\com.adilhanney' (OS Error: 拒绝访问., errno = 5)`。
- **定位**：`path_provider_windows` 的 `getApplicationSupportDirectory()` 会在 Roaming AppData 下创建 `com.adilhanney\Saber`，本机从资源管理器启动的 `saber.exe` 进程令牌完整性级别实测为 **0x1000（Low Integrity）**（父 Explorer 为 Medium `0x2000`），创建 Roaming 目录被 Windows 以 errno 5 拒绝。`%APPDATA%\com.adilhanney` 在用户进程中并未创建；同一进程的用户 AppData ACL 正常，问题不是目录 ACL 配置。用低完整性令牌探针复验：Roaming 创建被拒绝、`%USERPROFILE%\AppData\LocalLow` 创建与写入均成功。
- **修复**：新增 `StudyStorageResolver` 并在 `StudyDataLayer.openDefault()` 使用：
  - Windows 无旧 `study.db` 时优先 `%USERPROFILE%\AppData\LocalLow\Saber\study`（低完整性进程的标准可写位置，也可由 Elevated/Medium 进程写入，避免不同启动方式造成数据割裂）。
  - 兼容旧版：若平台应用支持目录的 `study` 子目录已有 `study.db` 且可写，继续使用；已存在但不可写则抛 `StudyStorageException`（明确提示旧目录、停止初始化、不创建新空库）。
  - 回退顺序：LocalLow → `%LOCALAPPDATA%\Saber\study` → 应用支持目录 → `%TEMP%\Saber\study`；每处用创建目录 + 写入/删除探针文件验证，失败原因汇总进中文错误。`StudyHomePage` 的错误详情可用鼠标选择复制。
  - 非 Windows 保持 `getApplicationSupportDirectory()/study`。
- **测试**：新增 `test/study/study_storage_resolver_test.dart` 9 项：无旧库优先 LocalLow、模拟用户 Roaming `PathAccessException` 后恢复、逐级回退、旧库可写时沿用、旧库不可写时停止且不建空库、全部失败中文错误、USERPROFILE 推导、非 Windows 支持目录、真实文件系统探针（含探针文件清理）。低完整性令牌探针为独立环境复核（脚本位于 `.toolchain/logs/`，不进入仓库）。
- **实际运行证据**：修复版 Windows 发布版于 09:29 完成构建后，本机 `%USERPROFILE%\AppData\LocalLow\Saber\study\study.db` 于 **09:33:45** 被实际创建（98,304 字节，含 `knowledge_points`/`question_papers`/`questions`/`question_kp_links`/`study_assets`/`ai_generations`/`study_schema_migrations` 七张表，迁移记录 1 条、业务表均为空），`assets` 目录也同时创建；同一时段没有其他命令会创建该业务库。这说明修复版真实运行时已成功初始化学习库目录，绕过了 Roaming 拒绝。自动化仍未直接点击真实 `StudyHomePage` 界面（无 CUA 访问授权），UI 交互与后续导入/导出仍需用户人工确认。

### 6.5 Android 文件选择/导入修复（交付后实测问题 2）

- **现象**：Android 手机在首页点“导入 JSON”后弹窗“无法读取文件”，内容为 `PlatformException(unknown_path, Failed to retrieve path., null, null)`。
- **排除数据问题**：对用户提供的 `D:\Download\math-g7-up-knowledge-base.json`（88,221 字节，苏科版（2024版）七年级上册）用真实 `study_core` 校验：根字段/版本/类型正确，6 章共 60 个知识点，无重复 ID、未知字段、重复关键词或未解析引用；`prepare` 返回 `valid=true canImport=true errors=[] warnings=[]`，临时库成功插入 60 条，导出后再校验有效。因此导入失败是 Android 文件读取链路问题，不是 JSON 格式问题。
- **根因**：`file_picker 13.6.3`（`android_file_picker 2.4.1`）在 `openFileStream` 中把 SAF `content://` 文档复制到应用缓存后再返回路径；在部分“下载/最近/第三方文档提供方”选择时不返回文件，Dart 收到 `unknown_path / Failed to retrieve path.`（实际异常只写入 logcat，界面只看到原始 PlatformException）。旧界面直接把平台异常字符串展示给用户，且没有从快捷入口重新选择的引导。
- **修复**：
  - `lib/study/files/study_file_service.dart`：Android 分支改用可注入的 `StudyAndroidFilePicker`（默认 `MethodChannelStudyAndroidFilePicker`，通道 `saber/study/file_picker` 的 `pickJson`），收到原生返回的名称与 `Uint8List` 字节；再次校验 32 MiB 上限；把 `too_large` 映射为 `StudyFileTooLargeException`，其余原生错误映射为可读中文 `StudyAndroidFilePickException`。Windows/其他平台继续走 `file_picker`，并用 `lengthSync() ?? length()` 做大小前置检查后 `readAsBytes()`。
  - `android/app/src/main/kotlin/com/adilhanney/saber/MainActivity.kt`：只在 `pickJson` 时打开 `ACTION_OPEN_DOCUMENT`（`CATEGORY_OPENABLE`、`type="*/*"`、`FLAG_GRANT_READ_URI_PERMISSION`），不按 MIME 过滤 .json（不同厂商/提供方把 .json 报成 `text/plain`/`application/octet-stream` 会被过滤），由导入预览校验内容；在 `onActivityResult` 后台线程通过 `ContentResolver.openInputStream(uri)` 直接读字节（不解析文件系统路径、不复制缓存），流式累计超过 32 MiB 立即 `too_large`；显示名从 `OpenableColumns.DISPLAY_NAME` 获取，失败时回退 URI 段/`study-import.json`；权限失败、无数据流、异常等分别返回中文错误；Activity 销毁时结束未完成请求避免 Dart Future 悬挂。
  - 缺陷提示：若文档提供方本身拒绝 `openInputStream`，错误信息会明确建议改用“文件管理/设备存储”找到 JSON 文件后重新选择，而不再显示原始英文异常。
- **测试**：新增 `test/study/study_file_service_test.dart` **9 项**：注入 Android picker 传递 32 MiB 上限并返回字节、取消返回 null、超限拒绝、错误传播；MethodChannel 接收名称/字节、null 取消、`too_large` 映射、`permission_denied`/`read_failed` 中文错误、非法字节载荷。全量学习库测试 66 项通过。
- **构建/限制**：Android 发布版重新构建成功（Kotlin `compileReleaseKotlin` 通过）；但本环境没有 Android 真机/模拟器，**新 APK 的实际安装、系统文件选择器交互和导入用户文件仍需用户在手机上验证**。原生通道未实现 `file_picker` 的 LostData 恢复（Activity 被系统回收时返回错误并提示重新选择）。

### 6.6 Windows PDF 笔记无法保存/无返回入口 + 启动弹窗（交付后实测问题 3）

- **用户反馈**：Windows 版点“导入笔记”选 PDF 后，点左上角保存图标没反应，也没有返回主标题界面的入口；每次打开 EXE 都弹“帮我们改善程序”。
- **根因（PDF 保存/返回）**：本机工作区 `D:\DSH\STU` 及其下构建产物的 NTFS 完整性标签为 **Low Mandatory Level**，`build\windows\...\Release\saber.exe` 继承该标签；由资源管理器启动时 Saber 进程实测为 Low Integrity（`0x1000`）。原 Saber 把笔记写入 `%USERPROFILE%\Documents\Saber`（普通 Medium 完整性目录），Low 进程无法写入；编辑器 `saveToFile()` 的 `try/catch` 在 release 分支静默返回、只把 `savingState` 留在 `waitingToSave`，所以左上角 `SaveIndicator` 始终显示“保存”图标，而不是保存成功后的返回箭头，用户也没有其他回主页的入口。PDF 导入本身（`importPdfFromFilePath`）没有修改。
- **根因（启动弹窗）**：弹窗是 Saber 上游的 Sentry 错误上报同意框（"Help improve Saber?"）。本 fork 默认同意状态为 `unknown` 且自动弹出；在 Low 进程下共享偏好文件也无法可靠持久化，所以每次启动都重新弹。
- **修复（部署 + 源码）**：
  - 对 Windows Release 目录递归设置 Medium 完整性标签：`icacls "<repo>\build\windows\x64\runner\Release" /setintegritylevel (OI)(CI)M /T /C /Q`；该目录有继承标签，后续在同一目录重建仍保持 Medium（若 `flutter clean`/重建目录被替换需重做）。设置前实测 Explorer 启动的 Saber 为 `0x1000`；设置后实测为 Medium `0x2000`，具备写入 Documents\Saber 的权限。
  - `lib/pages/home/home.dart`：自动调用 Sentry 同意对话框改为仅在 `kDebugMode` 下执行；`lib/components/home/sentry_consent_dialog.dart` 新增 `shouldAutoShow({required bool debugMode})` 纯函数便于测试。release 不再自动弹同意框；设置页的手动上报设置仍保留。
  - `lib/data/prefs.dart`：新安装的 `sentryConsent` 默认从 `unknown` 改为 `denied`（错误上报默认关闭）；旧偏好中已存在的 `granted` 仍可按用户先前选择工作。
  - **未修改**原 Saber 编辑器保存引擎、PDF 模块、笔记格式或同步；修复通过让进程以正常 Medium 完整性运行，使原保存逻辑获得应有的目录权限。
- **验证**：`flutter test --no-pub test/browse_navigation_test.dart test/undo_disables_autosave_test.dart test/sentry_filter_test.dart test/home_subpage_transition_test.dart` → **26 项通过**；新增 `test/sentry_consent_policy_test.dart` 2 项（release 不自动弹、debug 保留），全部通过；对改动文件 `flutter analyze` → 无问题。Windows 重建成功，Release 标签已重新设置，Explorer 启动的 Saber 进程实测 `IntegrityRID=0x2000`。**本环境无法用 CUA 点击真实 GUI**，因此“导入 PDF→保存→返回”和“启动无弹窗”的最终界面行为仍需用户实测确认。
- **使用限制**：请直接运行本次 `build\windows\x64\runner\Release\saber.exe`（或把整个 Release 文件夹复制到桌面等正常 Medium 标签目录后再运行）；若复制回 `D:\DSH\STU` 这类 Low 标签目录仍可能复现，需要重新对目标文件夹设置 Medium 标签或运行 `icacls` 修复。该标签问题是本机工作区环境属性，不属于仓库源码改动，换到普通目录的机器不需要此步骤。

## 7. 测试与验证记录

### 7.1 学习库自动化测试（最终）

```powershell
cd packages/study_core
dart test -r expanded
# 结果：All tests passed!  +57（2026-12-25 最终运行）

cd ../..
flutter test --no-pub test/study -r expanded
# 结果：All tests passed!  +66（2026-12-25 Android 文件选择修复后最终运行）
```

- `study_core` 57 项 = 阶段 1 原有 37 项 + 阶段 2 按知识点反查 4 项 + 阶段 3/4 仓储写入 16 项（`study_repository_ai_links_test.dart`）。覆盖手动/AI 关联增删改、导入不降级、AI 生成保存/替换 adopted/事务回滚/旧建议清理/保留已确认与导入关联/字段往返等。日志：`.toolchain/logs/15-study-core-tests-final.log`。
- 学习库 Flutter 66 项（阶段 2 的 18 项在阶段 3/4 扩展后计，另加交付后存储解析 9 项、全流程 1 项与 Android 文件服务 9 项）：
  - `knowledge_list_controller_test.dart`（3）、`knowledge_list_page_test.dart`（3）、`knowledge_detail_page_test.dart`（3）、`knowledge_import_preview_page_test.dart`（5，其中题库预览现可确认写入）；`study_home_page_test.dart`（6：三卡片入口、空列表、知识库导入导出刷新、选择器错误/取消、题库/AI 设置与题库导入导出、超大文件前置拒绝）。
  - `question_list_controller_test.dart`（3）：分页读取/学科试卷题型 facets/AI 标记、全部筛选项与搜索、重载失效筛选重置。
  - `question_list_page_test.dart`（2）：宽屏筛选/搜索/AI 标记/打开详情，窄屏导入预览→确认→刷新→导出题库 JSON（校验输出）。
  - `question_detail_page_test.dart`（5）：答案默认隐藏/显示隐藏、原解析/AI 解析分区、未知/导入/手动/AI 建议关联、知识点跳转；采纳/忽略/撤销/手动添加和重开后的持久化；AI 分析保存 adopted/冲突/无效建议丢弃/原字段保留/导出不含 Key；未配置与失败请求不写 adopted；样例题目附件图显示。
  - `study_ai_service_test.dart`（13）：配置校验/本地 HTTP/endpoint/Key 脱敏、安全存储 mock 往返、候选选择/上下文提示、结果解析/警告/依据不足/非法 JSON/类型拒绝/答案冲突、service 超时与错误、HTTP 请求/非 2xx/超时/Socket 错误。
  - `study_ai_settings_page_test.dart`（4）：加载/掩码/显示切换/本地 HTTP 提示、拒绝公网 HTTP/保存、测试连接成功与失败可读错误、清除二次确认与字段/存储清空。
  - `study_storage_resolver_test.dart`（9）：Windows LocalLow 优先、Roaming `PathAccessException` 恢复、回退顺序、旧库兼容/不可写保护、全失败中文错误、USERPROFILE、非 Windows、真实探针文件清理。
  - `study_file_service_test.dart`（9）：Android 注入 picker 传递 32 MiB 上限/返回字节、取消、超限拒绝、错误传播；MethodChannel 名称/字节、null 取消、`too_large` 映射、权限/读取失败中文错误、非法载荷。
  - `full_flow_test.dart`（1）：首页导入知识库→导入题库→进入题库→题目详情→AI 分析→显示原/AI 解析→采纳 AI 关联→返回首页导出题库 JSON，验证导出保留 AI confirmed 关联、AI 记录、adopted 与正确模型，且导出不含占位 API Key。
  - 测试使用临时 `study.db`、`sqflite_common_ffi` no-isolate 工厂、`tester.runAsync` 准备写入；AI 使用 `FakeStudyAiClient`/`FakeStudyAiConfigStore`，HTTP 使用 `MockClient`，测试中只出现非密钥形态的 `test-placeholder-*` 占位值；不触碰真实用户数据/真实 Key。日志：`.toolchain/logs/21-all-study-tests.log`（以及中间日志 `14-*`、`15-*`、`18-*`、`19-*`）。

### 7.2 静态分析/格式（最终）

- `cd packages/study_core && dart analyze` → **No issues found!**（最终运行）。
- `flutter analyze --no-pub lib/study test/study` → **无 error/warning**；有 **163 条 info 级风格提示**（项目既有 lint 风格：`unnecessary_type_name_in_constructor`、`omit_obvious_property_types` 等，analyze 因 info 返回退出码 1）；日志 `.toolchain/logs/21-analyze.log`。
- `dart format --output none --set-exit-if-changed lib/study test/study` → 通过（最终 `19-format-after-flow.log` 记录 `dart format` 0 changed；此前 `17-final-format-check.log` 亦通过）。

### 7.3 既有 Saber 自动化基线

- 阶段 0 只读核查（在阶段 2 完成后、UI 大改前）：8 条命令中 6 条全绿，累计 **125 通过、17 个唯一失败、12 跳过**。17 个唯一失败：`test/sbn_test.dart` 16 项 golden 像素差异（Light/Dark/LOD 等）；1 项 `SBA export and import` 在 Windows tearDown 删除 `.sba` 时文件占用 `PathAccessException errno=32`（不是导入断言失败）。12 项 PDF 导出 golden 因无 Ghostscript 跳过。详细见 `STAGE2-HANDOFF.md`。
- 阶段 3–5 完成后额外重跑代表性原有测试：`test/fm_test.dart`、`test/stylus_test.dart`、`test/editor_undo_redo_test.dart`、`test/home_simplified_layout_test.dart` → **17 通过、1 失败**；唯一失败是 `home_simplified_layout_test.dart: simplifiedHomeLayout golden`（已知 golden 像素差，非新增学习库代码断言失败）。日志 `.toolchain/logs/17-final-root-representative-tests.log`。
- 未重跑完整 8 条原有功能命令与真机；打字/Quill、马克笔多色工具栏切换、PDF 导入查看、完整笔记导入导出入口、Nextcloud 真网同步仍无通过自动化证据，需人工验收。根项目 `flutter test` 未全绿。

### 7.4 最终构建与产物（2026-12-25）

- **Windows**：`flutter build windows -v` 退出码 0；MSBuild 0 警告/0 错误；`Building Windows application... (completed in 256.1s)`（Sentry 弹窗修复后最终构建）；日志 `.toolchain/logs/24-build-windows-sentry-fix.log`。**Release 目录及全部文件已递归设置 Medium Integrity Label**（`icacls ... /setintegritylevel (OI)(CI)M /T`），实测资源管理器启动的 `saber.exe` 为 Medium（`0x2000`）。
  - bundle：`build/windows/x64/runner/Release/`，约 62 MB。
  - `saber.exe`：82,944 字节，SHA-256 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`（入口未变）。
  - `data/app.so`：28,459,992 字节，SHA-256 `8fd37c8f745d2200729eaabc87cbb4a1cb89c86cfa5bb3eb9182b011f1c9894c`。
- **Android**：临时 Gradle 适配后 `flutter build apk -v` 退出码 0；Gradle `BUILD SUCCESSFUL in 6m 24s`（1168 actionable tasks: 21 executed, 1147 up-to-date；Sentry 弹窗修复后最终构建，复用已编译原生通道）；Flutter 报告 `✓ Built build\app\outputs\flutter-apk\app-release.apk (157.4MB)`；日志 `.toolchain/logs/24-build-apk-sentry-fix.log`。构建后 Gradle 两个配置文件已恢复上游值。
  - APK：`build/app/outputs/flutter-apk/app-release.apk`（与 `build/app/outputs/apk/release/app-release.apk` 同内容），**165,077,221 字节**，SHA-256 `181b06bfc1a1918ded25af76111d577e869c331c7352ef055acbdb2e194f455b`。
  - `apksigner verify --verbose --print-certs`：`Verifies`；v2 scheme true；证书 SHA-256 `0e0e2d7e6c5dba044b8daae8b22f4e7de19aaff7baeb78dfec73cb9b913d00e7`；按包内既有版本信息 `com.adilhanney.saber`、versionName `1.38.0`。
  - `jar tf` 确认 `lib/arm64-v8a|armeabi-v7a|x86_64/libapp.so` 与 `libflutter.so` 三套 ABI 均存在。未在本环境安装/运行到 Android 设备或模拟器（`adb devices` 为空）。
- 与阶段 2 最终产物对比：APK 156.8 MB→157.4 MB（+约 0.6 MB），`data/app.so` 28,263,384→28,459,992 字节（+约 196 KB）；新增阶段 3/4 代码未新增第三方包。`pubspec.lock` 仍只有阶段 2 已记录的依赖变更（gpt_markdown 及其传递包），无镜像/本地路径 URL。

## 8. 使用方式

### 8.1 导入/导出 JSON

1. 从设置页进入“学习库”。
2. **知识库**：点“导入 JSON”，选择 `docs/study/formats/examples/valid-knowledge-base.json` 样式文件，预览计数/错误/警告后确认；或“导出知识库 JSON”保存本地文件。
3. **题库**：题库卡片“导入 JSON”（或进入题库后右上角上传图标），预览试卷/题目/附件/新增/更新后确认；在题库页右上角下载图标或首页“导出题库 JSON”保存。示例：`docs/study/formats/examples/valid-question-bank.json`。文件超 32 MiB 会先提示“文件过大”，不读取内容。未知知识点引用是警告不阻断导入，导入后详情中显示“未找到”。
4. 格式、字段与外部提示词见 `docs/study/formats/README.md` 与两份 Schema；外部生成题库/知识库的 AI 提示词在 `docs/study/formats/prompts/`，与本应用内 `study_ai_prompts.dart` 是分开的资源。

### 8.2 配置并手动使用 AI

1. 首页“AI 设置” → 填 Base URL（如 `https://api.openai.com/v1`；本地 Ollama 如 `http://localhost:11434/v1`）、模型名、API Key（本地服务可留空/填占位值）→ 点“测试连接”或“保存配置”。公网 HTTP 被拒绝；本地 HTTP 有未加密提示。Key 保存到系统安全存储，清除配置会二次确认。
2. 进入题库 → 打开一道题 → 点“AI 分析”（已有解析时按钮为“重新生成 AI 解析”）。发送前可先在设置页查看隐私说明；未配置会引导去设置。
3. AI 完成后自动展开答案区并显示 AI 生成标识；原题答案/原解析与 AI 答案/AI 解析分区显示；答案不一致时显示冲突提示，不覆盖原字段；依据不足、无效/候选外建议被丢弃时显示提示；AI 关联建议需点“采纳”才成为已确认关联，可“忽略”或撤销已采纳的 AI/手动关联。每次成功生成写一条历史记录，最新记录为 adopted。

## 9. 已知限制、未验证项与风险

1. **真机/手工验收未完成**：没有 Android 设备/模拟器（`adb devices` 为空）；Windows Computer Use 打开构建产物曾报 `APP_ACCESS_TIMED_OUT`，未获应用访问同意，未进入真实 GUI；因此 Windows/Android 上的实际启动、字体/中文字体、LaTeX 屏幕渲染、滚动/键盘/触控、不同设备尺寸、系统文件选择/保存对话框、真机安全存储（Windows 凭据管理器/Android Keystore）均没有人工验证。Widget 测试覆盖 390/500/800/1200 宽度和 800×1500 等尺寸，但不等于真机。
2. **真实 AI 服务未端到端验证**：本环境没有真实模型 Key，未向真实 OpenAI/本地模型服务发请求；已验证 HTTP 请求格式、MockClient 响应、非 2xx、超时/网络错误、JSON 协议校验、保存/采纳流程与测试连接 UI。不同 OpenAI 兼容服务的路径（如 Azure 部署 URL/额外参数）、模型上下文长度、响应格式差异、限流/计费与隐私条款需用户用实际服务验收。`testConnection` 发送最小对话请求，部分服务可能要求额外参数。
3. **根项目原有自动化基线未全绿**：16 项 SBN golden 像素差、1 项 SBA Windows 清理文件占用、12 项缺 Ghostscript 跳过；阶段 3–5 后重跑代表性原测试 17 通过/1 golden 失败。原有功能（手写/打字/Quill、马克笔多色、PDF 导入查看、完整笔记导入导出、Nextcloud 真网同步）未做完整人工回归；阶段 0 未签收。
4. **AI 安全存储的实现边界**：生产代码使用 `flutter_secure_storage` 存储 config JSON（含 Key），但真实 Windows/Android 系统安全存储未被人工验证；自动化测试使用插件 mock/内存 fake。Key 不在学习库数据库、导出 JSON、AI 生成记录或本实现日志中；若第三方系统日志/系统备份策略另行记录，未纳入本实现控制。UI 设置页为可用性会把已保存 Key 填回掩码输入框（不显示明文，可切换显示），这是本机持有者可见的设计。
5. **题库/知识库大库性能**：`KnowledgeListController` 与 `QuestionListController` 都先按分页读取全部记录到内存，再做筛选/搜索/章节或试卷关联；`listQuestions(includePersonal: true)` 对每题获取 personal（存在 N+1 查询）。列表使用 `ListView.builder`，测试样例规模小；若达到数万题/知识点，建议下推 SQL/辅助索引/FTS5（注意老 Android SQLite 对 JSON1/FTS5 支持）并批量读取 AI 标记。当前未实现 FTS/向量检索（明确不做向量检索）。
6. **附件**：只按图片显示（`Image.memory`），读取时做 SHA/大小校验；第一版不解析 PDF、不做 OCR；非图片/损坏附件显示占位错误，不会删除数据。未做附件垃圾回收（删除引用后内容寻址文件可能残留）。
7. **导入/关联边界**：题库/知识库更新按 ID，缺少 ID 不删除本地；题目导入声明来自 JSON，UI 不提供撤销导入声明的操作（需更新 JSON 再导入）；UI 不提供题目/知识点删除。重复 JSON 对象键由 Dart 解码器取后值（数组重复 ID 会被拒）。扩展字段在 Schema 1.0 中被拒绝，格式扩展需升版本。导入内容需先完整在读内存（前置大小检查只避免明显超限文件先读入；32 MiB 以内仍会整体解码）。
8. **环境可复现性**：`.toolchain/`、`build/`、`.dart_tool` hooks 缓存和 pub cache 补丁不进入 Git；`flutter clean`/换机后需按第 2.3 节重新准备 PDFium/Sentry/Gradle/NDK 缓存。`android/fallback-key.jks` 被 `.gitignore` 忽略但必须保留。Gradle 临时覆盖已在最终构建后恢复；`pubspec.lock` 无本地路径/镜像 URL。未创建 Git commit（用户未要求）。
9. **UI 文案/风格**：本实现使用中文 Material 卡片风格，未全面重做 Saber 全应用主题；`flutter analyze` 仍有 137 条项目风格的 info 级 lint，无 error/warning。Markdown 已禁用流式并用 `SelectionArea`，未另行禁用原始 HTML；如输入来源不可信，建议后续评估收紧渲染安全范围。

## 10. 最终验收矩阵与下一步

| 项目 | 自动化/构建证据 | 人工/真机状态 |
|---|---|---|
| 阶段 0 基线/入口/构建 | Windows/Android 最终构建成功；原测试基线 125 通过/17 唯一失败/12 跳过；代表性重跑 17/18 | **未签收**：真机/原有功能手工回归未完成 |
| 阶段 1 数据层/格式 | `study_core` 57 项通过，`dart analyze` 干净 | 数据层无独立 GUI；通过阶段 2–4 集成测试使用 |
| 阶段 2 知识库 UI | 控制器/Widget 测试通过，最终打包含功能 | 真机、系统文件对话框、LaTeX/字体屏幕渲染未人工验证 |
| 阶段 3 题库 UI | 列表/详情/附件/关联/导入导出相关测试通过；最终打包 | 真机/真实触控/文件对话框未人工验证 |
| 阶段 4 AI | 配置/存储/客户端/提示词/解析/保存/采纳/错误与安全测试通过 | 真实模型 Key/真实网络/真实系统安全存储未验证 |
| 阶段 5 集成/交付 | 66 项学习库测试 + 57 项核心测试全过；Windows/Android 最终成功；文档更新 | 三端真机兼容/手工验收未完成，按限制如实交付 |

**下一步（不阻塞当前工程交付）**：

1. 在 Windows 桌面与 Android 手机/平板实际安装最终产物，按第 8 节走查知识库/题库/导入导出/答案显隐/关联/AI 设置与真实模型请求，并回归原 Saber 手写、Quill、马克笔多色、PDF 导入查看、笔记导入导出、同步。
2. 清理或记录阶段 0 自动化基线（SBN golden 环境、SBA Windows 清理、Ghostscript），把根项目测试全绿作为后续质量门槛。
3. 评估可选性能优化（SQL/FTS 下推、AI 标记批量查询、字体子集/包体优化）与真实服务适配（Azure/不同 OpenAI 兼容服务的额外参数）。

---

## 11. 学习库笔记关联（v1.4，2026-12-25 用户确认）

### 11.1 范围与边界

在用户两轮确认后新增“学习库与笔记关联”：学习库首页统一混合选择器（可按选择顺序同时勾选多个知识点/题目）与知识库/题库列表多选生成**标准可编辑 Saber 笔记**；已有 Saber 笔记的“更多”底部菜单新增“插入学习库引用”和“学习库关联”。笔记中写入的是文字/公式图片快照；关联记录仅在独立 `study.db` 的 `study_note_links` 表中，不写入 `.sbn2` 内容、JSON 导出或同步。**未改变 `.sbn2` 格式版本（仍 19）、手写/PDF/Nextcloud 引擎、学习库 JSON schema 1.0 字段语义**。不自动调用 AI；笔记不写入 AI 生成内容。

### 11.2 新增/修改的主要文件

- `lib/study/notes/study_formula_renderer.dart`：用已捆绑的 `val_latex_flutter`（`Math.tex`）在应用内把行内/独立 LaTeX 渲染为 PNG（`RepaintBoundary.toImage`），带阻塞加载层和逐条进度；渲染失败项以可编辑的转义 `<code>$tex$</code>` 回退。
- `lib/study/notes/study_image_embed_builder.dart` + `lib/components/canvas/inner_canvas.dart`：`StudyImageEmbedBuilder` 渲染生成笔记的 Quill image embed（PNG data URI）；仅注册此 embed builder，不改变原 Quill/手写/PDF 逻辑。
- `lib/study/notes/study_note_builder.dart`：`StudyNoteMarkdownBuilder`（标题合法化、长短分页、知识点/题目 Markdown 组装）、`StudyNotePageBuilder`（Markdown→HTML→Quill Delta，公式占位后替换为真实图片 embed）；`lib/study/notes/study_note_generator.dart` 提供可注入 `StudyNotePageBuilder`/`StudyNoteWriter` 的 `StudyNoteGenerator`，生产 writer 通过 `EditorCoreInfo.createEmpty`→`saveToBinary` 写出标准 `.sbn2`，使用 `FileManager.suffixFilePathToMakeItUnique('/标题')` 根目录唯一命名并追加空白页；关联写入失败时删除新笔记。
- `lib/study/notes/study_note_picker_controller.dart`、`study_note_picker_page.dart`、`study_note_generate_dialog.dart`：混合选择器（搜索、Tab、计数、全选/清空、保留选择顺序）、标题输入、题目答案/解析开关（默认包含）；首页与列表页共用。
- `lib/study/notes/study_note_link_service.dart`：懒加载共享仓储，供编辑器插入/查看及 FileManager 钩子使用；`testInstance` 可供测试注入。
- `lib/study/notes/study_note_insertion.dart`、`study_note_links_page.dart`、`study_related_notes_card.dart`：仅追加新页、不修改旧页的插入辅助；笔记侧关联来源页；知识点/题目详情侧关联笔记卡片（打开或清理缺失笔记）。
- `lib/pages/editor/editor.dart`、`lib/components/toolbar/editor_bottom_sheet.dart`：编辑器菜单两项与插入动作（追加页、记录 `HistoricMultiplePageInsert`、自动保存、写关联、滚动到新页）。
- `lib/study/study_home.dart`、`lib/study/knowledge/knowledge_list_page.dart`、`lib/study/questions/question_list_page.dart`：首页“学习笔记”卡片、列表页多选生成（按选择顺序）、生成后打开 `/edit?path=...`。
- `lib/study/knowledge/knowledge_detail_page.dart`、`lib/study/questions/question_detail_page.dart`：嵌入 `StudyRelatedNotesCard`。
- `lib/data/file_manager/file_manager.dart`：`moveFile` 重命名 `.sbn2/.sbn` 笔记时更新关联路径，`deleteFile` 清理关联，`renameDirectory` 按路径前缀更新关联；资产/预览文件不触发；钩子异常仅警告不阻断文件操作。
- `lib/data/editor/editor_core_info.dart`：新增生产工厂 `createEmpty` 包装原 `@visibleForTesting` 构造器。
- `packages/study_core`：`StudyDatabase.currentVersion=2`；`study_note_links` 表/索引（复合主键、CHECK item_type、无外键）；模型 `StudyNoteItemType`/`StudyNoteReference`/`StudyNoteLink`；仓储 `addNoteLinks`/`getNoteLinks`/`getLinksForItem`/`renameNotePath`/`renameNotePathPrefix`/`deleteNoteLinks`/`deleteNoteLinksPrefix`；v1→v2 迁移保留旧数据。
- `pubspec.yaml`/`pubspec.lock`：仅将锁文件中已有的 `markdown 7.4.0`、`flutter_quill_delta_from_html 1.5.3`、`val_latex_flutter 1.0.0` 从传递依赖提升为直接依赖；官方 pub.dev 来源，无新下载的外部仓库/本地路径。
- 新增测试：`packages/study_core/test/study_note_links_test.dart`、修改 `study_database_test.dart`；`test/study/study_note_builder_test.dart`（9）、`study_note_integration_test.dart`（9）、`study_note_formula_renderer_test.dart`（1）、`study_note_editor_menu_test.dart`（1）、`study_note_test_support.dart`（辅助）。

### 11.3 数据与交互细节

- `study_note_links(note_path,item_type,item_id,created_at)`：主键 `(note_path,item_type,item_id)`；`item_type` 仅 `knowledge_point`/`question`；`note_path` 不带扩展名（如 `/标题`）；记录可指向已不存在的条目/笔记（便于清理并展示缺失）；`addNoteLinks` 幂等且输入去重；`getNoteLinks` 按创建时间/类型/ID 稳定排序，`getLinksForItem` 按笔记路径排序；重命名/前缀移动/删除语义及边界由 core 测试覆盖。笔记内容更新不会自动刷新快照。
- 首页选择器与列表多选生成的题目解析开关：知识点始终写标题、摘要、正文；题目写题干、选项，开关默认打开时追加 `**原答案：**` 与 `**原解析：**`（有则写）；不读 `personal` 中的 AI 生成/建议。标题留空默认“学习笔记”；分页每页约 20 行/1200 字符，每项首行新起页，续页加 `（续）` 引用行；生成新笔记后自动加一个空白文字页。公式图片用 PNG data URI 存入 Quill Delta；公式数量多时生成会显示逐条渲染进度，单个失败不静默丢失源内容。
- 已有笔记插入：菜单在 `EditorBottomSheet` 顶部“学习库笔记”区；选完后 `buildPagesForReferences` 取当前 DB 内容 → 通过 `appendStudyNotePages` 在原页后追加内容页与空白页 → 写入 `HistoricMultiplePageInsert` 和历史、自动保存、记录 `study_note_links`。只读笔记禁用“插入学习库引用”。在笔记编辑器中“学习库关联”打开 `StudyNoteLinksPage`（自建数据层，关闭时释放），可跳转知识点/题目详情。
- 详情联动：`StudyRelatedNotesCard` 读 `getLinksForItem`；文件存在（`.sbn2` 或旧 `.sbn`）则 `context.push('/edit?path=...')` 打开，返回后刷新；文件缺失提示并可“清理关联”（删除该缺失路径全部关联）。FileManager 的应用内重命名/移动/删除调用 `StudyNoteLinkService` 更新/删除关联；外部直接操作文件系统可能留缺失项，可通过卡片清理。

### 11.4 验证记录（2026-12-25）

- `study_core`：`dart format` 无变化；`dart analyze` → **No issues found!**；`dart test -r expanded` → **77 项通过**（原 57 + 数据库新增 3 + note_links 17）。
- Flutter 学习库：`flutter test --no-pub test/study` → **86 项通过**；新增文件测试覆盖：混合选择顺序/搜索/清空、Picker 返回值/开关、首页生成并打开、知识库/题库列表多选生成、题目答案解析开关、AI 字段不进笔记、空选择报错、公式真实 PNG 渲染（校验 PNG 魔数）与失败回退、Quill image embed 实际渲染无异常、生成 `.sbn2` 被 `EditorCoreInfo` 读回、关联落库/反查、追加页不改旧页、详情关联笔记/缺失清理、编辑器“学习库关联”页跳转详情、FileManager 重命名/移动/删除同步关联、编辑器菜单回调。新增测试代码保留 `FileManager.documentsDirectory` 临时目录、测试仓储注入，不触碰用户真实数据。
- 改动文件 `flutter analyze --no-pub ...` 无 error/warning（132 条既有风格 info 等，返回码 1）；`dart format` 通过。根项目代表性原有测试 30 项：29 通过，1 项 `test/fm_write_stream_test.dart: FileManager file write stream system directory watch` 失败（预期 `/test` 实际为绝对临时路径），与本次变更无关，属既有环境/基线问题；完整根项目测试未重跑至全绿。
- 构建/产物（2026-12-25 v1.4 笔记关联版，已被 v1.5 首页入口重建覆盖；最新值见本文件顶部 v1.5 验证与 `lastRealease/SHA256SUMS.txt`）：Windows `flutter build windows --release --no-pub` 退出码 0（`Building Windows application... 227.2s`），`build/windows/x64/runner/Release` 经 robocopy 镜像到 `lastRealease/Saber-Study-Windows-x64` 并重新压缩为 `Saber-Study-Windows-x64.zip`（27,645,283 字节，SHA-256 `ced2a256710ede54fb2654d18fd28b5eacf9cf8e6d41731b0a04945b31ee94e9`）；`saber.exe` 82,944 字节（SHA-256 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`），`data/app.so` 29,049,816 字节（SHA-256 `9a070972821cad917fcb0bdc34dfe9556ccfaf87854032b129f4801a8001af45`）。`lastRealease` 目录/EXE/ZIP 已递归设置 Medium Integrity Label。Android `flutter build apk --release --no-pub` 最终退出码 0（`Running Gradle task 'assembleRelease'... 278.7s`，`✓ Built ... app-release.apk (158.8MB)`），APK **166,552,053 字节**，SHA-256 `96bb0a2cbb71bc3242b52468782a2b9cae98d0d09160d2f4e0a1377758cc63e7`，`apksigner verify --verbose` 通过（v2 true）；已复制到 `lastRealease/Saber-Study-Android.apk` 并更新 `SHA256SUMS.txt`。完整最新校验值以 `lastRealease/SHA256SUMS.txt` 为准。
- Android 本机构建环境备注：Gradle 官方 wrapper 下载在本机报 PKIX 证书错误，遵循既有做法临时把 `android/gradle/wrapper/gradle-wrapper.properties` 指向本地 `.toolchain/downloads/gradle-9.5.0-all.zip`、`toolchainVendor` 设为 `MICROSOFT`，构建退出时已恢复上游值（`https://services.gradle.org/.../gradle-9.5.0-all.zip`、`JETBRAINS`）；首次构建因 `flutter pub get --offline` 重新生成的、被 `.gitignore` 忽略的 `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java` 带入了开发依赖 `integration_test` 的 `IntegrationTestPlugin` 而 `compileReleaseJavaWithJavac` 报包不存在；恢复不含开发插件的生成注册文件后用 `--no-pub` 构建成功。此为环境/生成物问题，不涉及源码逻辑，生成注册文件不入版本库（`flutter pub get` 后再构建可能需要再次处理）。
- **未人工验证**：真实 Windows/Android 界面中公式图片的视觉尺寸/对齐（行内公式高度、独立公式换行）、点击删除图片、键盘编辑、滚动保存重开、大资料多页实际外观；真实设备文件选择/安全存储/真实 AI 服务；原 Saber 手写/PDF/同步完整回归。自动化只能证明结构、DOM/Widget 与渲染无异常，不能替代上述人工验收。

---

## 12. 学习库管理增强：删除、难度筛选、重点标记（v1.6，2026-12-26 用户确认）

### 12.1 范围与行为

- **删除**：知识库知识点、题库题目均支持详情页单条删除和列表多选批量删除（底部“删除选中”）；须二次确认。不直接删除试卷，不删除附件文件；删除题目后试卷元数据保留（可能 0 题）。本机彻底删除：删除知识点会清理题目↔知识点所有链接行、题目 `knowledge_point_ids_json` 声明、其他知识点 `prerequisite_ids_json`/`related_ids_json` 引用、该 KP 的 `study_note_links` 与重点标记；删除题目会清理其 `question_kp_links`、`ai_generations`、题目 `study_note_links`。不改笔记正文/公式快照；导出 JSON 不再含已删条目；重新导入原 JSON 可恢复条目/关联但重点需重设。事务失败回滚；不存在 ID 删除 no-op（显式传入 ID 的遗留关联仍会清理）。
- **难度筛选**：知识库筛选栏“难度”按钮弹窗可多选 1–5 级与“未标记难度”（OR），与年级/学科/章节/搜索/重点条件取交集；不选任何项为全部难度；清除筛选一并重置。题库不新增难度筛选。
- **重点标记**：仅本机 SQLite 保存（不写/不导出 JSON、不进 AI 提示词、不同步）；详情 AppBar 星标与列表卡片星标可切换，失败提示并回滚；筛选栏“只看重点”FilterChip；导入/更新同 ID 保留状态，删除知识点则清除。

### 12.2 代码变更

- `packages/study_core`：v3 迁移创建 `study_key_knowledge_points(knowledge_point_id PRIMARY KEY, created_at)` + `idx_study_key_kps_created`（无外键），v1/v2 旧库顺序升级保留旧数据；仓储新增 `setKnowledgePointKey`、`isKnowledgePointKey`、`getKeyKnowledgePointIds`、`deleteKnowledgePoint`、`deleteKnowledgePoints`、`deleteQuestion`、`deleteQuestions`。删除用事务；批量按 400 个 ID 分块绑定，但整个调用仍在一个事务；重复 ID 去重、空 id 抛 `ArgumentError`；JSON 引用精确字符串过滤（`KP-1` 不误伤 `KP-10`），非法引用 JSON 抛错回滚。删除题目的清理显式删除关联/`ai_generations`/`study_note_links` 后再删题（外键关闭也一致）。导入/导出代码未改，new 表不被导入 upsert 触碰。
- `lib/study/knowledge/knowledge_list_controller.dart`：新增 `onlyKey`、`selectedDifficulties`、`includeUnmarkedDifficulty`、`difficultyLabel`、`keyError`/`hasKeyError`、`isKey`、`setOnlyKey`、`toggleDifficulty`、`setIncludeUnmarkedDifficulty`、`clearDifficultyFilter`、`toggleKey`；`load` 读取重点 ID，失败时暴露 `keyError` 保留列表；过滤组合条件；`hasActiveFilters`/`clearFilters` 包含新条件。
- `lib/study/knowledge/knowledge_list_page.dart`：难度弹窗、只看重点 chip、错误条+重试、卡片星标、多选底栏“删除选中”；`_openDetail` 返回后重新加载。`lib/study/knowledge/knowledge_detail_page.dart`：详情星标（加载/保存中禁用，失败回滚/提示，错误可重试）、删除按钮、成功 SnackBar 后返回。`lib/study/questions/question_list_page.dart`、`question_detail_page.dart`：批量删除与详情删除。共享确认弹窗 `lib/study/widgets/study_delete_dialog.dart`（`study-delete-cancel`/`study-delete-confirm`）。
- 新增测试：`packages/study_core/test/study_key_marker_test.dart`（6）、`study_delete_test.dart`（9）；修改 `study_database_test.dart`、`study_note_links_test.dart` 以适配 v3；Flutter 新增 `test/study/library_manage_test.dart`（2 项 UI 流程）并扩展 `knowledge_list_controller_test.dart`（1 项多条件筛选测试）。

### 12.3 验证与环境

- `study_core`：`dart format` 无变化；`dart analyze` → No issues found!；`dart test -r expanded` → **93 项通过**（原 77 + v3/升级 1 + 重点 6 + 删除 9）。
- Flutter 学习库：`flutter test --no-pub test/study` → **89 项通过**（原 86 + 控制器 1 + UI 2）。本机运行测试时 native asset 钩子重新编译 PDFium gate 使用默认 `TEMP/TMP` 可能报 cl D8018（响应文件无法创建）；设置 `TEMP/TMP` 到工作区可写临时目录 `.tmp_flutter_tests` 后通过。主智能体运行命令与日志：`.toolchain/logs/27-manage-*.log`。
- 改动文件 `flutter analyze --no-pub ...` 无 error/warning（仅既有 info 风格提示，返回码 1）；`dart format` 通过。
- 构建/产物（2026-12-26 v1.6）：Windows 最新 Dart AOT/编译完成，`app.so` 29,115,352 字节 SHA-256 `6a59a765fee98898293b546ba8f2fb8aff54a973629beed1c3c5db772aff33f4`、`saber.exe` 不变 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`、ZIP 27,680,972 字节 SHA-256 `5f410a0e3b0896f7b364d4a71f7761470f984d71c49a41ea2967a3af8f8429c4`；`flutter build windows` 的最后 MSBuild INSTALL 因本机既有目录 ACL 报 Permission denied（非编译错误），改用同一构建树 `cmake --build build/windows/x64 --config Release --target INSTALL` 退出码 0 完成安装并核对产物。ZIP 用 `jar cfM` 在可写临时目录生成后复制。Android 最终退出码 0（`assembleRelease` 382.9s，`Built ... app-release.apk (159.0MB)`），APK **166,765,269 字节**，SHA-256 `4041adc751c63cd3f829dfd870b38cd7d911f88020e2dae88c01160afba606b2`，v2 签名通过；Gradle/daemon 临时属性恢复上游，忽略的 `GeneratedPluginRegistrant.java` 保持不含开发插件。产物已覆盖 `lastRealease/`、设 Medium 标签并重生成/校验 `SHA256SUMS.txt`。日志：`.toolchain/logs/27-manage-build-windows.log`、`27-manage-build-windows-verbose.log`、`27-manage-windows-install-final.log`、`27-manage-build-android.log`。
- 未人工验证：真实 Windows/Android GUI 的星标点击/删除确认/底部多选布局/筛选弹窗/软键盘/深色模式；真机触控与原 Saber 手写/PDF/同步回归仍待用户确认。不提供撤销/回收站；附件文件不 GC；题库无难度筛选；重点只存本机。
