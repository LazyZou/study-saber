# Saber 学习库开发设计文档

> **文档版本**：1.6  
> **日期**：2026-12-25  
> **状态**：阶段 0–5 工程实现已完成（用户已明确要求继续开发）；自动化与 Windows/Android 打包通过；真机/真实 GUI/真实 AI 接口/阶段 0 人工回归未完成，**各阶段正式验收仍未全部通过**  
> **适用对象**：后续接手开发的 AI 与开发者  
> **上位依据**：《AI 辅助学习工具 · 开发任务书》（`AI-DEVELOPMENT-BRIEF.md`，v1.0，2026-12-24）

本文档把用户需求与本项目已经确定的实现设计放在一起，作为后续开发的**实时对照基线**。它不能降低或替代上位任务书的要求，也不是阶段验收通过的证明。当前真实进度以本文第 13 节和 `ARCHITECTURE.md` 为准。

> **v1.1 更新说明**：用户先后明确要求“优化并继续按方案阶段开发”和“对照 DEVELOPMENT-DESIGN.md 进行开发与测试”，交付后反馈 Windows 版打开“学习库”报 `PathAccessException ... Roaming\com.adilhanney errno=5`。据此推进了阶段 2–5 工程实现、修复 Windows 数据目录兼容性并更新本文状态/验证记录；**未降低任何验收标准，真机/真实接口/人工验收缺口仍如实标记为未通过或未验证**。

> **v1.4 更新说明（学习库笔记关联，用户明确确认）**：用户要求导入知识库/题库后能与 Saber 笔记关联：可按多个知识点/题目（混合选择）生成一份可编辑笔记，也可在已有笔记中插入学习库引用；经两轮确认，采用**不修改 `.sbn2` 格式**的方案——引用文字/公式图片快照写入普通 Saber 笔记，关联记录保存在学习库独立 SQLite（数据库升级到 **v2**，新增 `study_note_links`），支持知识点/题目与笔记双向查看/跳转、题目生成时可选含原答案与原解析、公式转图片嵌入而其余文字可编辑。下文第一版“不进行笔记关联/不改笔记格式”的历史边界按用户此次明确授权调整；`.sbn2` 格式版本/结构、手写/PDF 引擎与 JSON schema 1.0 仍不改。详见新增第 15 节与 `ARCHITECTURE.md`。

> **v1.5 入口调整（2026-12-25 用户要求）**：学习库从设置页入口提升为首页主导航一级标签“学习库”（与“白板”同级，手机底部/桌面左侧/Linux 顶栏；`/home/study`），点击直接进入；原设置页快捷入口和 `/study` 路由保留。对应 `HomePage.studySubpage`、`HomeRoutes.routes` 与 `test/home_study_tab_test.dart`，不改学习库内部功能。

> **v1.6 学习库管理增强（2026-12-26 用户确认）**：知识库/题库新增本机彻底删除（单条+列表多选批量，事务清理关联，笔记正文不变）；知识库新增难度多选筛选（1–5 级 + 未标记难度）和“重点”本机标记（详情/列表星标 + 只看重点筛选）。数据库升级 **v3**（新增 `study_key_knowledge_points`，仅本机、不写入/导出 JSON）；不改 JSON Schema 1.0 与 `.sbn2`。详见新增第 16 节。

---

## 0. 先读：防止需求偏移的硬规则

### 0.1 优先级与变更规则

发生冲突时按以下顺序处理：

1. 用户最新明确指示；涉及范围、数据结构或验收的变更必须写入本文件后再实施。
2. 上位任务书的硬约束、明确不做清单和阶段验收标准。
3. 本文档的规范性设计。
4. `docs/study/ARCHITECTURE.md` 与 `docs/study/formats/README.md` 等实现记录。
5. 现有代码、测试与样例（它们是事实，但不能凌驾于需求和设计之上）。

后续 AI 开始一次开发前，至少阅读：本文第 0、3、4、5、8、11、12 节，以及当前阶段对应的章节和相关源码。不要仅凭历史对话或记忆下结论。

**禁止静默改需求。** 若发现实现与任务书、本文档或 Schema 不一致，应修正实现或明确报告冲突，不能悄悄修改验收标准来迁就现状。

### 0.2 不可逾越的红线

- **笔记能力沿用 Saber**：不新写手写引擎、笔记编辑器、PDF 阅读器或 PDF 标注器；不修改 `.sbn2` 等笔记格式、手写墨迹引擎、PDF 模块或原同步代码。
- **教材 PDF 只走 Saber**：仅使用 Saber 已有导入、查看、标注能力；不做 PDF 文字抽取、版式解析、OCR、PDF+JSON 配套包、教材全文搜索、教材与知识点自动绑定。
- **知识库/题库只接受 AI 生成的 JSON**：不增加“上传知识点 PDF/试卷 PDF 并解析”的入口，不解析 PDF。
- **不混用格式**：JSON 只用于知识点库、题库和应用内 AI 的结构化返回；手写笔记继续使用 Saber 自己的导入导出格式。不要把笔记数据并入学习库 JSON。
- **学习库使用独立 SQLite**：数据库与附件不写进 Saber 笔记文件；第一版没有学习库自动同步，设备间迁移只用 JSON 导入导出。原 Saber 同步不受影响。
- **AI 完全可选且由用户配置**：支持 OpenAI 兼容聊天接口；必须先由用户手动触发。没有配置、没有网络时，知识库/题库、JSON 导入导出必须照常工作；不得内置厂商密钥。
- **密钥安全**：API Key 只能放系统安全存储；不得进入 SQLite 明文、日志、导出 JSON、代码仓库或测试夹具。
- **个人使用**：不做账号、登录、付费、协作、权限、评论、分享链接、云端后台、云同步服务。
- **不做任务书明确不做的功能**：不引入向量数据库/嵌入模型、聊天问答、自动批量出题、学习计划、错题本、掌握度曲线、间隔重复、智能推荐；不擅自做笔记与知识点深度双向集成。
- **保留 GPL-3.0/第三方许可和版权声明**，不删除或替换 `LICENSE.md` 等文件。
- **不降低验收标准**：不得只写代码不跑测试就宣称通过；构建、真机或真实接口未验证时必须明确写“未验证”。

### 0.3 必须停下来询问用户的变更

只有以下会影响**产品范围、数据结构或验收标准**的阻塞问题才询问用户：

- 需要扩大或缩小第一版功能范围、改变“明确不做”的边界。
- 需要改变 JSON 字段语义、ID 规则、个人数据合并规则、数据库模型或导出格式兼容性。
- 需要改变阶段顺序、验收条件、目标平台，或发现 Saber 既有能力无法满足硬性要求，必须替换/重写原有模块。
- 用户最新要求与上位任务书冲突，需要决定优先级。

询问前先读完实际代码和本文档，不重复询问已确定的偏好，不把纯实现问题包装成需求问题。

### 0.4 AI 可以自行决定、但必须记录/测试的事项

- 不改变语义的代码组织、函数命名和内部结构。
- 错误文案措辞、内部测试辅助代码、索引优化等纯实现细节。
- 常规依赖小版本选择，但不得引入与硬约束冲突、破坏现有构建或使依赖漂移失控。

所有此类决定写进 `ARCHITECTURE.md`、本文档或提交说明；涉及行为变化时必须有测试。实现细节的自主权**不包括**修改 Schema 语义或放宽验收。

---

## 1. 产品目标与目标平台

在 Saber 的 Flutter 个人 Fork 中增加独立的本地优先“学习库”模块，用于管理教材、笔记、学科知识点和试卷题目。第一版最终形态：

1. 导入 AI 生成的知识库 JSON，在本地浏览、筛选、搜索。
2. 导入 AI 生成的试卷/题库 JSON，查看题目、答案、解析与关联。
3. 用户手动触发的应用内 AI：为单道题生成解析、建议知识点关联。
4. 导入/导出知识库 JSON 与题库 JSON。
5. 提供 JSON Schema、样例和外部 AI 提示词，便于把资料整理成可导入 JSON。

目标平台：**Windows、Android 平板、Android 手机共用同一 Flutter 工程**。第一版单人使用、本地优先；没有云服务或账号。

当前只获授权实施**阶段 0 和阶段 1**；阶段 2～5 是后续计划，必须得到用户确认后才开始。

---

## 2. 第一版范围

### 2.1 必须做（最终第一版）

- Saber 中容易发现的“学习库”入口。
- 知识点库：导入预览/错误报告/重新导入；SQLite 本地持久化；按年级、学科、章节浏览；标题、关键词、内容搜索；详情展示 Markdown 与 LaTeX；导出知识库 JSON。
- 题库：导入与错误报告；按年级、学科、试卷、题型筛选；检索；题目详情（题干、选项、图、答案可显隐、原解析、AI 解析、关联知识点）；手动添加/撤销关联；按 ID 更新；导出 JSON。
- 应用内 AI：OpenAI 兼容接口的 Base URL、模型名、API Key 配置与“测试连接”；单题生成/重新生成解析；基于本地知识库建议关联；AI 内容来源清晰，不覆盖原卷答案与原解析。
- 格式资料：两份 JSON Schema、字段说明、合法/非法样例、给外部 AI 的整理提示词、自动校验测试。
- 目标平台适配、中文界面、文件选择/保存与 Android 权限检查、完整回归和打包。

### 2.2 明确不做

- 不新写手写引擎、笔记编辑器、PDF 阅读器或 PDF 标注器。
- 不解析知识点/试卷 PDF，不做 OCR，不做 PDF 上传规范或 PDF+JSON 配套包。
- 不做向量数据库、嵌入模型服务、聊天问答、自动批量出题、学习计划生成。
- 不做账号、登录、云同步服务器、学习库自动同步、协作、付费。
- 第一版不做错题本、掌握度曲线、间隔重复、智能推荐。
- ~~不做笔记与知识点的双向深度集成、笔记格式修改。最多预留一个不改变笔记格式的跳转入口。~~ **v1.4 已由用户明确确认新增“笔记关联”**：在不修改 `.sbn2` 格式的前提下实现生成笔记、插入引用、外部 SQLite 关联与双向查看；仍不改笔记格式/手写/PDF 引擎，详见第 15 节。
- 不改变 Saber 现有同步、加密、文件格式和笔记导入导出行为。

若实现中发现 Saber 现有能力不满足硬性要求，**停止并报告实际缺口**，不在未确认时替换整个笔记或 PDF 模块。

---

## 3. 阶段门禁与当前进度

`[x]` 仅表示“已按验收标准验证”，不是“代码已写”。每个阶段结束必须运行测试并汇报：改动文件、实际命令及结果、未验证项、风险、未决问题。上一阶段没有通过验收并得到用户确认，不进入下一阶段。

| 阶段 | 工作 | 通过标准（摘要） | 当前状态（2026-12-25） |
|---|---|---|---|
| 0. 基线核查 | 固定 Saber 稳定 tag；Windows/Android 构建；核对既有能力与入口；占位页 | 原始构建可运行；可进入学习库占位页；原笔记/PDF 不回归；`ARCHITECTURE.md` 完成 | **工程/打包完成，验收未通过**：本机 Windows 与 Android 最终构建成功；真机启动、三端尺寸、原手写/PDF/导入导出/同步人工回归未完成；原自动化基线仍有 16 golden 像素差、1 个 SBA 清理失败、12 个跳过 |
| 1. 格式与数据层 | Schema/说明/样例/提示词；SQLite、校验、附件、预览、原子写入、导出、合并、迁移、单测 | 合法样例可导入；错误带路径；非法不写入；幂等；保留个人数据；导出往返一致；附件往返可用 | **实现与自动测试完成，正式验收未完成**：`study_core` 57 项通过、`dart analyze` 无问题；阶段 0 真机/人工缺口仍在 |
| 2. 知识库界面 | 知识库导入导出 UI、筛选、搜索、章节浏览、详情、Markdown/LaTeX | Windows/Android 平板/手机可用；跨设备 JSON 恢复；错误完整提示 | **工程实现与打包完成（用户已明确要求继续开发）；真机/手工未验证**：控制器/Widget 测试通过；三端实际运行与系统文件对话框未人工验收 |
| 3. 题库界面 | 题库 UI、筛选、详情、答案显隐、手动关联/取消、未解决引用、跳转 | 题型显示完整；未知关联警告；手动关联重启保留；导出往返一致 | **工程实现与打包完成；真机/手工未验证**：题库列表/详情/关联/附件/导入导出/全流程测试通过；实际触控与文件对话框未人工验收 |
| 4. AI 功能 | 安全存储、配置、测试连接、生成/重新生成、建议采纳/忽略、错误、版本 | 真实兼容接口可生成；只接受本地合法 ID；原/AI 分开；无 Key 不影响其他功能；假 Provider 测试 | **工程实现完成；真实接口/真实系统安全存储未验证**：假 Provider/HTTP Mock 测试覆盖解析、候选、错误、保存/采纳、不泄露 Key；未用真实 Key 请求模型 |
| 5. 集成交付 | 三端适配、中文、文件选择保存、权限、性能、完整回归、打包说明、定稿 | 三端安装运行；全流程通过；原功能无回归；交付物齐全 | **工程集成/自动化/文档/双端打包完成；正式验收未通过**：66 项学习库测试通过、Windows/Android 构建成功；三端真机运行、完整原功能回归与真实 AI 全流程未验证 |

用户已明确要求“优化并继续按方案阶段开发”，因此阶段 2–5 的工程实现已推进并交付测试与构建产物；这与“正式阶段验收通过”不同。真机/真实接口/人工验收门槛未满足处仍标记为未通过或未验证，**不能宣布第一版正式验收完成**。

### 3.1 阶段完成报告模板

每次宣称完成某阶段时，必须包含：

1. 对照该阶段完成标准逐项给出“通过/未通过/未验证”。
2. 实际运行的命令与原始结果摘要（测试数、失败/跳过）。
3. 改动/新增文件清单（含必要的生成文件）。
4. 未验证的平台、真实接口或人工场景。
5. 已知风险、已知限制、未决问题；如有阻塞，写明具体阻塞与需要谁处理。

禁止把“代码完成”“单测通过”“构建通过”“真机运行通过”混为一谈。

---

## 4. Saber 基线与集成边界

### 4.1 固定基线

- 上游：`https://github.com/saber-notes/saber`；稳定 tag **`v1.38.0`**，上游 commit **`a817561306e4ffefbf025fc521a77ce5c1d1e5b3`**。
- 不使用 `main`。保留上游 LICENSE、版权与第三方许可。
- 本地个人分支：`study-tool`；基线快照 commit：`d909fcb73d65c3625a650c99fb23abc8eefbe46c`（完整源码快照重新初始化 Git 后的本地 commit，**不是**上游 commit）。
- 上游构建方式：标准 Flutter 工程，`windows/` 为标准 Windows runner，`android/` 为标准 Gradle 工程；构建命令 `flutter build windows`、`flutter build apk`，没有额外自定义构建系统。

### 4.2 Saber v1.38.0 既有能力（已核对源码）

| 能力 | 实际实现位置 | 边界 |
|---|---|---|
| 手写 | `lib/pages/editor/editor.dart`、`lib/components/canvas/canvas.dart`、`packages/sbn/`；`perfect_freehand`、`onyxsdk_pen`；`test/sbn_test.dart`、`test/stylus_test.dart` 等 | 保留原引擎与 `.sbn2`；本项目不改 |
| 文本 | `editor.dart` 中 `flutter_quill.QuillController` / `QuillStruct`；依赖覆盖使用 `adil192/flutter-quill` 的 `migrate-to-standalone-material_ui` 分支 | 保留原富文本；不改编辑器 |
| 马克笔/多色 | `lib/data/tools/highlighter.dart`；`lib/components/toolbar/toolbar.dart`；`editor.dart` 的 `setColor` 给 Highlighter 设色；`_canvas_painter.dart` 合成高亮 | 不重写绘制或高亮引擎 |
| 教材 PDF | `Editor.importPdf` / `importPdfFromFilePath`；`App.openFile` 的 `.pdf` 分支；`PdfEditorImage`、`pdfrx` | PDF 导入/查看/标注沿用 Saber；不做 OCR、自动绑定或新阅读器 |
| 笔记导入导出 | `lib/data/file_manager/file_manager.dart` 的 `importFile` / `exportFile`，支持 `.sbn`、`.sbn2`、`.sba` 及编号附件；`export_note_button.dart` | `.sbn2` 等格式不改，和学习库 JSON 分离 |
| 原同步 | `lib/data/nextcloud/saber_syncer.dart`、`main.dart` 启动逻辑 | 未修改，不接管，不扩展到学习库 |
| 响应式导航 | `responsive_navbar.dart` 按宽度≥600 或用户 `layoutSize` 选左栏/底栏 | 新页面必须适配窄/宽屏 |

### 4.3 入口与允许改动范围

阶段 0 已确定的最小入口：

- 路由常量 `RoutePaths.study = '/study'`（`lib/data/routes.dart`）。
- `/study` 注册到 `lib/main.dart` 的 `GoRouter.routes`。
- 设置页顶部 `SettingsButton(title: '学习库', ...)` → `context.push(RoutePaths.study)`（`lib/pages/home/settings.dart`）。
- 页面 `lib/study/study_home.dart`：当前只显示占位说明，不提供导入、编辑、答题或 AI 交互。
- 不加第 5 个主导航，不重排首页。后续若提升入口显著性，须记录且不破坏原导航。

允许的 Saber 核心改动：新增 `lib/study/`、独立纯 Dart 包 `packages/study_core/`、文档与测试；必要的入口、路由、共享依赖引用、`pubspec.yaml` 与 Flutter 生成注册文件。

**禁止**的改动：手写/画布引擎、PDF 模块与 PDF 资源、`packages/sbn/` 文件格式、Nextcloud 同步、笔记导入导出行为、`LICENSE.md`、原有业务测试与 fixtures。

---

## 5. 架构设计

### 5.1 目录与职责

```text
lib/study/
  study_home.dart                    # 阶段 0 占位页；阶段 2+ 替换/扩展为首页
  data/study_data_layer.dart         # Flutter 组合根：数据目录、sqflite/ffi 选择、加载 Schema
  formats/study_schema_assets.dart   # 从 Flutter assets 读取 docs/study/formats/*.schema.json
packages/study_core/                 # 纯 Dart、无 Flutter 依赖，可直接 dart test
  lib/study_core.dart                # 公开导出
  lib/src/data/study_models.dart     # 领域模型与序列化
  lib/src/data/study_database.dart   # 打开数据库、路径、版本配置
  lib/src/data/study_migrations.dart # 版本 1 建表与迁移入口
  lib/src/data/study_repository.dart # 查询、分页、有效关联
  lib/src/data/study_asset_store.dart# 内容寻址附件文件
  lib/src/formats/study_asset_codec.dart
  lib/src/formats/study_validator.dart
  lib/src/formats/study_import_export.dart
  test/...
docs/study/
  ARCHITECTURE.md
  DEVELOPMENT-DESIGN.md              # 本文档
  formats/...
```

分层原则：

- 业务规则、SQL、JSON 校验、合并与附件处理都在 `study_core`，不写进 Widget。
- `StudyDataLayer` 是唯一 Flutter 组合根；后续 UI 共用它，避免每个页面各开数据库或复制导入逻辑。
- 核心包不依赖 Saber 的 editor/PDF/sync 代码，也不依赖 Flutter；因此核心测试不需要编译 Flutter 原生资源。
- Android/iOS 的 `StudyDatabase` 由 Flutter 壳传入 `sqflite` 平台工厂；Windows 桌面与测试传 FFI 工厂（`sqflite_common_ffi`）。不要反过来在纯 Dart 核心里引入 Flutter。

### 5.2 已确定的依赖与原因

根 `pubspec.yaml`：

- `sqflite: 2.4.8`：Android 端 SQLite。
- `sqflite_common_ffi: 2.3.7+1`：Windows 桌面/测试的 SQLite FFI 桥接。
- `sqlite3_flutter_libs: 0.5.42`：为应用打包 SQLite 原生库。
- 本地包 `study_core`（`path: packages/study_core`）。
- `packages/study_core/pubspec.yaml` 直接依赖：`sqflite_common: 2.5.19`、`sqflite_common_ffi: 2.3.7+1`、`sqlite3: 2.9.4`、`json_schema: 5.2.3`、`crypto`、`path`。`sqflite_common_ffi`/`sqlite3` 固定在仍使用预编译库的兼容线；升级前必须重新验证测试环境与打包。
- `json_schema: 5.2.3`：在纯 Dart 核心包中用于校验两份 Draft-07 Schema。
- 保留上游三个 `dependency_overrides`（`native_toolchain_rust` commit `6113026d...`、`flutter_quill` 分支 `ref!/migrate-to-standalone-material_ui`、`flutter_web_auth_2_desktop_webview` commit `ecee5824...`）；不得提交指向本机 `.toolchain` 的临时覆盖。
- 两份 Schema 通过 `flutter.assets` 进入应用，路径为 `docs/study/formats/*.schema.json`；正式文件与运行时校验共用同一份，不在代码里另存“近似规则”。

### 5.3 数据目录

- 非 Windows 平台：由 `getApplicationSupportDirectory()` + `/study` 确定学习库根目录；不是 Saber 笔记目录。
- Windows（2026-12-25 交付后实测修复）：原直接使用应用支持目录在本机 Explorer 启动的低完整性（Low Integrity）`saber.exe` 进程中触发 `PathAccessException ... Roaming\com.adilhanney errno=5`。现由 `StudyStorageResolver` 解析：若应用支持目录的 `study` 子目录已有 `study.db` 且可写则沿用；否则优先 `%USERPROFILE%\AppData\LocalLow\Saber\study`（Low/Medium/High 完整性进程均可写，启动权限变化不会切换目录）；再依次回退 `%LOCALAPPDATA%\Saber\study`、应用支持目录、`%TEMP%\Saber\study`。每个候选目录写入/删除探针文件验证可写，全部失败给出中文错误与已尝试路径。旧库存在但不可写时停止初始化并提示，不打开新的空库。
- 数据库：`study.db`；独立附件目录：`assets/`。
- 测试与演示使用临时目录；纯 Dart 核心不调用 `path_provider`。
- 不向笔记目录写入，不修改或复用 Notes 的 `.sbn2`、资产编号、加密和同步数据。

---

## 6. 数据模型与持久化设计

### 6.1 SQLite 版本与迁移

- `PRAGMA user_version = 3`；每次连接执行 `PRAGMA foreign_keys = ON`。
- `StudyMigrations.migrate(db, from:, to:)`：依次注册 v1 建表、v2 增补（`study_note_links`）与 v3 增补（`study_key_knowledge_points`）；未知版本、降级直接抛 `StateError`，不得静默继续。旧 v1/v2 数据库打开时保留原数据并顺序升级到 v3。
- `study_schema_migrations` 记录已应用版本与时间。
- 新版本必须在 `StudyMigrations` 追加迁移步骤并更新数据库版本；不可直接改旧迁移来伪造升级路径。

### 6.2 表与约束（版本 1）

| 表 | 主要内容 | 关键约束/索引 |
|---|---|---|
| `knowledge_points` | `id` 主键；grade、subject、textbook_version、volume、title、summary、content、difficulty、source；`chapter_path_json`、`keywords_json`、`prerequisite_ids_json`、`related_ids_json`、`asset_ids_json`；created_at/updated_at | grade+subject 索引；difficulty 1–5 |
| `question_papers` | `id` 主键；title、grade、subject、term、year、exam_type、total_score、duration_minutes；时间戳 | grade+subject 索引 |
| `questions` | `id` 主键；`paper_id`；type、section、`question_order`、stem、`options_json`、answer、explanation、`knowledge_point_ids_json`（导入声明）、difficulty、score、`asset_ids_json`；时间戳 | `paper_id → question_papers(id) ON DELETE RESTRICT`；question_order 避开 SQL 保留字；type/paper 索引 |
| `question_kp_links` | `(question_id, knowledge_point_id)` 复合主键；source、status、reason、confidence、created_at/updated_at | source∈{imported,manual,ai}；status∈{suggested,confirmed,ignored}；imported/manual 必须 confirmed；同题+知识点只有一行；KP 不设外键，允许未导入引用 |
| `study_assets` | id 主键；sha256、mime、byte_size、local_path（相对路径）、时间戳 | sha256 索引；同一哈希共用本地文件；不保存任意 URL/外部路径 |
| `ai_generations` | id 主键；question_id；model、prompt_version、generated_at、raw_response、answer、explanation_markdown、suggested_links_json、insufficient_basis、adopted、created_at | question_id → questions ON DELETE CASCADE；部分唯一索引保证每题至多一条 `adopted=1`；**无 API Key 字段** |

字段语义：

- 题目内容中的原答案、原解析与 AI 生成记录分表/分字段保存。不得用 AI 结果覆盖 `questions.answer` / `questions.explanation`。
- 难度/年级/学科等筛选以记录字段为准；题目按所属试卷的 grade/subject 筛选，不能出现没有年级/学科的可见题目。
- 列表接口必须有边界：默认 `limit=50`，单页最大 500；界面不得一次渲染全部数据。

### 6.3 关联的合并语义（关键，不可简化）

`knowledge_point_ids` 是**题目内容**中的导入声明；`personal.links` 是**个人数据**（manual/AI）。DB 中同题同知识点只有一行。必须满足以下不变量：

1. **新题**：先写 `personal.links` 行，再补充不与 personal 重叠的 `source=imported,status=confirmed` 行。若个人链接与导入声明重叠，保留个人行的 source/status/reason/confidence，同时声明仍保存在题目内容 `knowledge_point_ids_json`；不能再插入第二行。
2. **已有题**：完全忽略文件中的 `personal`（不覆盖本机 AI 解析、建议、手动/忽略状态）；保留本机所有 manual/AI 行。`knowledge_point_ids` 仍按文件更新：
   - 新声明 ID 没有关联行 → 插入 `imported/confirmed`；
   - 已有关联行（任意来源）→ 不重复插入、不覆盖来源；
   - 旧声明中移除的 ID → 仅当该行仍为 `source=imported` 时，在同一事务内删除；manual/AI 行永远不因为声明变化被删除。
3. **导出**：`knowledge_point_ids` 输出题目内容声明；`personal.links` 输出所有 `source != imported` 的行。声明与 personal 可以重叠（同一行个人来源仍保留），导出的 JSON 必须能被同一导入器再次接受，不能自相矛盾。
4. **有效关联视图**：导入声明按 confirmed 生效；与个人行重叠时，有效关联按声明/confirmed 呈现，同时不得丢失数据库中的 personal 行及其来源。`getPersonalLinks` 与 `getEffectiveLinks` 的语义不可混用给 UI。
5. **预览计数**：新题的 `newLinks` 为“导入声明 ID 集合 ∪ personal.links 知识点 ID 集合”的数量；不得把重叠当两条重复计数。
6. **其他记录不删除**：文件缺少某知识点、试卷、题目、附件或个人记录 ID，不删除本地记录。唯一例外是第 2 点中属于该题内容的“不再声明的旧导入行”。

禁止改成按标题匹配关联，禁止把 personal 改成仅建议/全部自动确认，也不能用 `INSERT OR IGNORE` 把两个来源的关系简单丢弃而不维护导出不变量。

### 6.4 附件存储与原子性

- 附件以解码后的字节为准；文件名为 `<sha256><扩展名>`，存储于学习库 `assets/`；DB 只存相对文件名、MIME、字节数、SHA-256。
- 多个资源 ID 指向相同字节时共用同一本地文件；不重复存储。
- 支持的 MIME 只有 PNG/JPEG/WebP/GIF/BMP；必须校验真实 Base64（标准字母表、带填充、无空白）和文件头与 MIME 一致；解码后单个 ≤ 8 MiB，单文件 ≤ 200 个附件。
- 导入 `apply` 先完整写临时文件再原子改名到内容寻址路径，**然后才进入 SQLite 单事务**。事务中只写数据库，不在事务内做不可回滚的文件操作。
- 事务任何异常回滚全部 DB 写入，并清理本次新建且未被引用的附件文件；已有旧数据不能被半份导入破坏。
- 导出从本地文件读回并校验大小与 SHA-256；缺失或被篡改必须抛 `StudyExportException`，不得静默丢图。
- 第一版不做附件 GC、不做删除功能；去引用/换资源可能留下孤儿文件，文档需如实记录。

### 6.5 个人/AI 数据模型

- `PersonalQuestionData { links, aiGenerations }`；只有新题接受文件中的 personal，已有题忽略。
- `personal.links`：source 只能 manual/ai；manual 必须 confirmed；AI 可以是 suggested/confirmed/ignored；同题 personal.links 中知识点 ID 不可重复并可声明重叠；`created_at` 合法 RFC 3339 带时区，省略时导入赋当前 UTC 时间，导出会包含；`confidence` 0–1。
- `personal.ai_generations`：必填 id、model、prompt_version、generated_at、raw_response、answer、explanation_markdown、suggested_links、insufficient_basis、adopted；同一题至多一条 adopted；AI 建议可以引用不存在的知识点，但**采纳前**必须由阶段 4 的应用逻辑对照本地合法候选 ID，不得直接写入关联。
- 不存储、日志化、导出任何 API Key；Schema 无密钥字段，未知字段拒绝。

---

## 7. JSON 格式 1.0（规范性摘要）

正式约束以同目录 Schema 为准：

- [knowledge_base.schema.json](formats/knowledge_base.schema.json)
- [question_bank.schema.json](formats/question_bank.schema.json)
- 详细中文说明：[formats/README.md](formats/README.md)
- 合法/非法样例：[formats/examples/](formats/examples/)
- 外部 AI 提示词：[formats/prompts/](formats/prompts/)

后续 AI 不得只改 README 而不改 Schema/样例/测试，反之亦然；四者必须一致。

### 7.1 通用硬规则

- UTF-8 JSON（可带 BOM），原始字节上限 32 MiB；超限不解析。
- 根对象必有 `schema_version: "1.0"` 和 `type`；只支持知识库 `knowledge_base`、题库 `question_bank`；未知版本/类型明确拒绝。
- 正文 Markdown；公式 LaTeX：行内 `$...$`，独立 `$$...$$`。
- ID 字符串：1–128 字符，匹配 `^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`；同一类对象内唯一，跨导入稳定；建议方案 `SUBJECT-GRADE-CHAPTER-nnn`。ID 可含数字开头；错误路径仍要区分数组下标与对象键。
- **严格模式**：根对象及所有核心/选项/资源/personal 子对象 `additionalProperties: false`；未知字段是错误，不提供“忽略扩展”的后门。扩展格式必须提升 `schema_version` 并显式支持。
- 必填字段缺失、类型错误、非法枚举、重复 ID（语义检查）、重复选项标签、引用错误、非法附件均为导入错误；错误必须含 JSONPath、稳定 code、中文消息。语法错误至少定位到 `$` 并给行列。
- 必填/声明为非空字符串的字段必须含非空白字符；可省略字段不写 null。

### 7.2 知识库

- 根：必填 `schema_version`、`type`、`knowledge_points`；可选 `assets`（省略等同 `{}`）。
- 每个知识点必填：`id`、`grade`、`subject`、`title`、`content`。
- 可选：`textbook_version`、`volume`、`chapter_path`（有序非空字符串数组）、`summary`、`keywords`（唯一）、`difficulty`（1–5 整数）、`prerequisite_ids` / `related_ids`（唯一 ID 数组，可暂未导入 → 警告）、`asset_ids`（唯一、必须在本文件 assets 中存在 → 否则错误）、`source`。
- 知识库没有 `personal` 字段。

### 7.3 题库

- 根：必填 `schema_version`、`type`、`papers`、`questions`；可选 `assets`。空题库导出时 `papers=[]` 且 `questions=[]` 合法；只要 `questions` 非空，`papers` 至少一项，且每题 `paper_id` 必须引用本文件试卷（否则错误）。
- 试卷必填 `id`、`title`、`grade`、`subject`；可选 `term`、`year`（整数≥1）、`exam_type`、`total_score`（≥0）、`duration_minutes`（≥0 整数）。
- 题目必填 `id`、`paper_id`、`type`、`stem`。
- `type` 固定枚举：`single_choice`、`multiple_choice`、`true_false`、`fill_blank`、`short_answer`、`calculation`、`proof`、`application`、`other`。
- 可选 `section`、`order`（≥0 整数）、`options`、`answer`、`explanation`、`knowledge_point_ids`、`difficulty`（1–5）、`score`（≥0）、`asset_ids`、`personal`。
- `options`：存在时至少 2 项，每项只含非空 `label`、`text`；标签同题不可重复；单选/多选必须提供；其他题型可省略，也可提供（如判断正确/错误）。
- `answer`、`explanation` 可省略或空字符串，不得伪造；不强制 AI 输出错误关联。

### 7.4 `personal`、附件与排序

- `personal` 只出现在题目；具体字段与合并规则见 6.5 和 6.3。
- 附件顶层 `assets` 映射资源 ID → `{mime, data_base64}`；MIME 仅 `image/png`、`image/jpeg`、`image/webp`、`image/gif`、`image/bmp`；原始 PNG/JPEG/WebP/GIF/BMP 文件头需匹配；Base64 最长 11,184,812 字符（解码 8 MiB 上限）。
- 外部 AI 提示词必须继续要求：只输出 JSON、不输出解释或 Markdown 代码块；完整字段规范与两个简短示例；保留旧 ID；不伪造答案/解析/来源/图片；知识点关联不确定时留空或只引用已给 ID；说明 Markdown/LaTeX。它们不是应用内 AI 提示词。
- 导出格式：UTF-8、2 空格缩进、末尾换行；数组与引用集合稳定排序：
  - 知识点、试卷按 id；题目按 paper_id → order（缺失最后）→ id；assets 键按 id；
  - personal.links 按知识点 ID；ai_generations 按 generated_at → id；suggested_links 按知识点 ID → reason；
  - ID 引用集合去重排序；**chapter_path、keywords、options 保持原顺序**，题目的 order 是语义顺序。
- 可选标量 null/缺失省略；空的可选数组省略；`assets` 始终输出（可为 `{}`）；导出保持知识库、题库、个人链接、AI 记录和附件的完整语义。

---

## 8. 校验、预览、导入与导出规则

### 8.1 先解析后写入

1. 原始字节大小检查 → UTF-8 解码（允许 BOM）→ JSON 语法解析。
2. 根对象与版本/类型判定；按类型选择对应 Draft-07 Schema 校验（`json_schema`，启用 formats）。
3. Schema 错误转为带 JSONPath 的 `StudyIssue`；缺必填字段定位到字段路径；对象数字 ID 必须保持 `["123"]` 形式，不能误当数组下标；Schema 的 `allOf` 错误要映射为具体字段（如单选/多选缺 `options` → `$.questions[i].options`，非空题缺试卷 → `$.papers`）。
4. 语义校验：对象数组重复 ID、试卷/附件引用、重复选项标签、重复 personal 链接/AI 建议、AI 记录 ID（文件内/与本机冲突）、至多一条 adopted、日期格式、Base64/MIME/限制。通过 Schema 的整数值小数（如 `2.0`、`2025.0`）规范化为 int；无法构造模型时返回 `invalid_document` 错误，不得崩溃。
5. `StudyValidator` 的警告（如重复附件内容共用存储）不阻塞；错误阻塞。
6. `prepare/previewBytes` 只读取数据库进行对比，生成**预览**，绝不写库/写附件。`apply(plan)` 前再次确认 `canImport`。

### 8.2 预览必须提供

- 文件类型、来源名、是否可导入；
- `knowledge_points/papers/questions/assets` 总数；
- 按实体种类的新增/更新数，以及总新增/更新数；新增 personal 链接（并集）与 AI 记录数；未知引用数；
- `errors`（致命，含 path/code/message）、`warnings`（未知知识点引用、已有题 personal 被忽略、重复附件内容等）；
- 未知知识点引用（prerequisite/related/knowledge_point_ids，以及新题 personal.links）只是警告，不阻止；未知试卷、未知附件是错误。

错误码（不得随意改名/降低严重度）：

`json_syntax_error`、`invalid_utf8`、`empty_file`、`file_too_large`、`unsupported_schema_version`、`unsupported_document_type`、`root_not_object`、`missing_required_field`、`unknown_field`、`schema_violation`、`duplicate_id`、`unknown_paper`、`unknown_asset`、`duplicate_option_label`、`invalid_base64`、`asset_too_large`、`asset_mime_mismatch`、`duplicate_personal_link`、`duplicate_ai_generation_id`、`duplicate_ai_suggested_link`、`multiple_adopted_ai_generations`、`invalid_datetime`、`invalid_document`；警告 `unresolved_knowledge_point`、`existing_personal_preserved`、`duplicate_asset_content`。

### 8.3 写入事务顺序

1. `prepare` 阶段不写任何东西。
2. `apply` 先把所有附件写临时文件并改名到内容寻址路径；任何文件错误在此阶段失败并清理本次新建文件，不触碰 DB。
3. 单个 SQLite 事务：附件行 → 知识点（KB）或试卷/题目（QB）→ 关联行 → 新题 personal/AI 记录；已有题只做 6.3 的声明更新和 personal 保留。
4. 事务提交后才算导入完成；失败则回滚并清理本次新建且未被引用的附件。任何致命错误都不能留下半份数据或半份可见记录。
5. 内容完全相同的实体不重写；`updated_at` 不参与内容比较；重复导入保持幂等，导出字节和已存在的个人数据不变。
6. 按 ID 更新，不按标题；不删除缺失 ID（除 6.3 的旧导入声明行）。`inserted/updated/unchanged` 计数、`linksInserted`、`aiGenerationsInserted` 要语义准确。

### 8.4 导出

- 从数据库读出已知实体与 attachments，生成规范化、格式化 UTF-8 JSON 字符串/字节；只有完整成功后才交给 UI 的平台保存/分享（阶段 1 未实现文件保存 UI）。
- 导出包含可选的 `personal`，供设备间迁移；导出中不能含任何 Key、临时路径或数据目录信息。
- 附件缺失/损坏、DB 读取错误必须失败，不静默产出缺图/半份文件。
- 必须通过“导出 → 清空测试库 → 导入 → 再导出”的语义与字节一致性测试。

---

## 9. 后续界面设计（阶段 2/3/5，工程已实现；真机/手工验收未完成）

后续 UI 必须直接复用阶段 1 服务；不得在页面重新写一套校验/合并逻辑。阶段 2/3/5 已按用户后续明确指示完成工程实现与自动化/打包验证，本节仍作为真机/手工验收基线（当前不能宣布验收通过）：

- 学习库首页：知识库、题库、AI 设置、导入/导出入口；中文文案、沿用 Saber 主题。
- 知识库：列表按年级/学科筛选、章节分组/树、搜索；显示标题、年级/学科、章节、摘要；导入导出；详情展示标题、章节路径、摘要、Markdown+LaTeX 内容、关键词、来源、难度、关联题目反查；不能渲染的内容至少降级保留原文。
- 题库：列表按年级/学科/试卷/题型筛选与搜索；显示题号、题型、题干摘要、试卷、是否有 AI 解析；详情显示题干、选项、附件图、答案显隐、原答案/原解析与 AI 答案/AI 解析分区、关联状态、手动关联/撤销。
- 导入预览必须显示文件类型、统计、新增/更新、未知引用、错误（路径）和警告；只有用户确认才写入；取消不写入。
- 导出调用平台保存/分享能力，清晰反馈成功/失败；不改变 Saber 原有的平台权限整体策略，不改 PDF/笔记模块。
- 列表分页/懒加载；长内容滚动；进度/错误状态可见；手机/平板/Windows 同一业务逻辑，自适应布局，不用横向大表格。
- 删除功能若后续实现，必须用户确认并说明关联处理；第一阶段不做导入即删除。
- 阶段 2 开始前，阶段 0、1 必须验收通过并获得用户确认。

---

## 10. 后续应用内 AI 设计（阶段 4，工程已实现；真实服务/真实安全存储未验证）

> 本节为应用内 AI 的规范设计与验收基线。阶段 4 已按用户后续明确指示完成工程实现（OpenAI 兼容客户端、假 Provider/MockClient 测试、安全存储生产实现与导出不含 Key 断言）；尚无真实模型 Key/真实服务请求与真实系统安全存储人工验证。

### 10.1 设置与安全

- 设置项：OpenAI 兼容 Base URL、模型名、API Key；API Key 存 Windows/Android 系统安全存储，**绝不**写 SQLite、日志、导出 JSON、仓库或测试夹具。
- 支持本地 OpenAI 兼容服务（如 Ollama）时允许无 Key/占位 Key；允许本地 HTTP 但给明确风险提示；错误信息不能打印完整 Key/请求头。
- 首次使用/设置页提示：生成时会发送当前题目和必要知识点内容；只有用户明确点击才发请求，绝不自动上传整本教材或整库。
- 没有配置 AI/断网时，其他功能仍正常；生成按钮给出配置引导。提供“测试连接”。
- 第一版应用内 AI 仅两个从题目详情手动触发的操作：生成/重新生成 AI 解析、建议知识点关联；可以合并成一次“AI 分析”，但结果字段必须分开。

### 10.2 上下文与输出协议

- 优先使用题目已有导入/手动关联；候选知识点按同年级、同学科筛选，再用标题、关键词、章节、摘要的简单文本匹配挑出；不引入向量库/嵌入模型。
- 只发送当前题目、原答案/原解析（如有）和必要知识点片段；不发送整本教材/整库。
- 要求模型返回 JSON（禁止 Markdown 代码块），至少字段：
  `answer`、`explanation_markdown`、`suggested_links[{knowledge_point_id, reason, confidence}]`、`insufficient_basis`。
- 必须严格解析/校验类型；模型返回非 JSON、字段错误、超时、非 2xx 都显示错误并可重试，失败结果不得当作“已采纳”保存。
- `suggested_links` 中 ID 必须真实存在且属于**本次候选集合**；非法/不存在 ID 丢弃并提示，不能写关联。`insufficient_basis: true` 要明确提示依据不足。
- 保留原答案/原解析；AI 答案与原答案冲突要显示冲突，不自动覆盖。
- 所有 AI 答案、解析、建议关联有“AI 生成/建议”标识；关联须用户采纳后才成为 confirmed；忽略要记录；模型不得自动修改知识点正文/题目内容。
- 保存模型名、提示词版本、生成时间、原始/解析结果、是否采纳，支持重新生成；题目可保留历史生成记录但最多一条 adopted。AI 记录不存 Key。
- 系统提示词/输出说明放代码资源并记录版本号，例如 `promptVersion = "1"`；中文要求、不编造 ID、不伪造引用。提示词是应用内专用，不覆盖外部生成提示词文件。
- 自动化测试用假 Provider/本地假 HTTP，至少覆盖：合法解析、带建议关联、非法 JSON、不存在的知识点 ID、超时/网络错误、原答案冲突、非 2xx；失败不写入采纳状态；日志/DB/导出无 Key。

---

## 11. 测试与验收矩阵

### 11.1 阶段 0 通过门槛（必须全部满足，不能以“代码审查已核对”替代）

- [ ] 源码固定稳定 tag；记录上游 tag/commit、构建命令、入口、改动边界（`ARCHITECTURE.md`）。
- [ ] Windows 实际构建成功并可启动。
- [ ] Android 实际构建成功并可安装/启动（平板与手机形态按可用设备验证；若当前环境没有设备，必须标为未验证而不是勾选）。
- [ ] 实际核对原 PDF 导入/查看/标注、手写、打字、多色马克笔、笔记导入导出、原同步；提供结果或明确的未验证项。
- [ ] “学习库”占位页可进入，不引入虚假的业务 UI。
- [ ] 暂无会迫使替换手写/PDF/笔记模块的硬缺口；若有，停止并报告。

当前勾选状态：**未通过/未完成**（见第 13 节）。

### 11.2 阶段 1 通过门槛

- [ ] 两份 Draft-07 Schema 合法样例通过；样例外非法情况（语法、缺必填、类型、枚举、重复 ID、版本、选择题缺 options、未知试卷/资源、重复选项标签、MIME 不符、坏 Base64）× Schema/导入器拒绝并带正确路径；实际导入器使用同一规则。
- [ ] 合法知识库/题库样例可完整导入：知识点、试卷、题目、关联、附件、personal、AI 生成记录。
- [ ] 未知知识点引用只警告；错误文件/编译失败/不合法附件零写入，已有数据不受影响。
- [ ] 事务失败回滚，新建附件被清理；已有数据不被半份导入破坏。
- [ ] 按 ID 更新；文件缺失 ID 不删除；重复导入幂等（导出字节、个人数据、链接、AI 记录、已有时间不因无效更新改变）。
- [ ] 已有题：文件 personal 不覆盖本机 personal；移除旧导入声明只删 imported 行；新题可恢复 personal；声明与 personal 重叠时不丢来源、不重复行、导出可再导入。
- [ ] 导出 → 清空 → 导入 → 再导出字节一致（知识库/题库/个人链接/AI 记录/附件）；附件按哈希去重，缺/坏附件导出失败而非静默丢图。
- [ ] DB 版本/迁移与非法迁移目标拒绝；`user_version=3`（含 v1/v2→v3 保留旧数据）。
- [ ] `dart analyze`（`packages/study_core`）无 error/warning；核心自动测试全部通过；结果诚实记录。
- [ ] 文件大小上限、整数形式小数（`2.0`）与数字开头附件 ID 路径、AI 记录 ID 冲突、分页/筛选/搜索有测试。
- [ ] 文档/提示词与 Schema 一致：附件限制、ID 规则、必填根数组、选项说明、字段路径、样例语义。

当前自动测试结果（2026-12-25 交付后）：核心测试 **57 passed**（阶段 1 的 37 项 + 阶段 2 反查 4 项 + 阶段 3/4 仓储写入 16 项），`dart analyze` 无问题；学习库 Flutter 测试 **66 passed**；Windows/Android 最终构建成功（Android 新增原生文件读取通道后重建）。阶段 0 真机/人工与原功能回归仍未通过，所以阶段 1–5 仍不能标记为正式验收完成。

### 11.3 阶段 2–5 门槛

严格按任务书第 8、9 节：三端真机运行与既有功能回归；中文/Markdown/LaTeX；筛选/搜索/分页；预览/错误/确认/保存；真实 OpenAI 兼容接口和假 Provider；无 Key/断网；Key 不出现在 DB/日志/导出/Git；最终完整流程（导入 JSON → 浏览 → 生成 AI 解析 → 关联 → 导出）与许可证/交付物检查。任何“未验证”项都要在阶段报告中列明，不能勾选。

### 11.4 核心测试执行方式

```powershell
cd packages/study_core
dart pub get
dart test -r expanded
dart analyze
```

- Windows 下纯 Dart 测试需要 PATH 中有 64 位 `sqlite3.dll`（或由同版本构建工具提供）；该 DLL 不提交。
- `packages/study_core/dart_test.yaml` 固定串行（`concurrency: 1`），因为 Windows 上 bundled SQLite FFI 在多测试文件并行 isolate 下发生过原生崩溃；不要随意删除后宣称稳定。
- Flutter 根工程测试与构建需另按阶段 0 环境执行；如果 Saber 原有 `pdfium_dart` 等 native-assets 钩子需要 C 编译器，不能把“学习库核心单测通过”当作“原 PDF/根工程已回归”。

---

## 12. 防偏移检查清单（每次 AI 开发前后对照）

开始前：

- [ ] 已读用户当前指示、上位任务书与本文档相关章节；知道当前阶段和未授权范围。
- [ ] 已读将修改的 Saber 源码与测试，不假设 API/文件格式/导航结构。
- [ ] 已确认本次改动不触碰红线文件；若需要触碰，已先报告等待确认。
- [ ] 已明确要更新/新增的测试与验收项；知道不能为了过测试而放宽规则。

实施中：

- [ ] 没有引入新 PDF/OCR/笔记编辑器/同步/账号/云服务/向量库/聊天等越界能力。
- [ ] 没有改 `.sbn2`、手写、PDF 模块或原同步；没有把学习库数据写进笔记文件。
- [ ] 没有削弱 Schema（`additionalProperties`、枚举、版本检查、ID 规则、附件 MIME/大小）或改动合并语义而不更新文档、Schema、样例和测试。
- [ ] UI/AI 仅在对应阶段被授权时实现；没有以“临时入口”“顺便做”为名提前做后续阶段。
- [ ] API Key 不进任何持久层/日志/输出；AI 请求仅手动触发。
- [ ] 批量操作分页/懒加载；失败不留下半份数据；缺少 ID 不误删。

完成后报告前：

- [ ] 实际运行了相关测试/构建；区分通过、失败、未验证，不夸大。
- [ ] 检查 `git diff`：没有 `.toolchain` 本机路径、镜像 URL、临时 Gradle/JDK 覆盖、生成注册文件误提交、测试临时文件或真实 API Key。
- [ ] 若交接，按 `HANDOFF.md` 或当前迁移说明提供清理配置后的可迁移副本；工作区里保留的临时工具链配置不得进入交付压缩包。
- [ ] 更新 `ARCHITECTURE.md` 的验证结果与本文档变更记录；写明未验证项、风险、阻塞。

常见偏移（一律不得为之）：

“先做 UI 再说” · “为了省事把 PDF 解析也做了” · “改用本地文件代替 SQLite” · “把学习库数据同步到原 Nextcloud” · “把 API Key 放 SQLite 方便调试” · “AI 返回关联就直接采用” · “Schema 太严格，放宽 `additionalProperties`” · “按标题匹配覆盖已有记录” · “重复导入时清空重建” · “导出的 JSON 自己导入失败也没关系” · “构建没跑，但先宣布验收通过”。

---

## 13. 当前实现与验证记录（截至 2026-12-25）

### 13.1 已落盘内容

- 根 `pubspec.yaml`：新增 `sqflite`、`sqflite_common_ffi`、`sqlite3_flutter_libs`、`study_core` 本地包，以及两份 Schema 的 Flutter assets。
- `lib/study/`：`study_home.dart`（学习库首页：知识库/题库/AI 设置三卡片可用）、`data/study_data_layer.dart`、新增 `data/study_storage_resolver.dart`（Windows LocalLow 优先 + 旧库兼容 + 回退）、`formats/study_schema_assets.dart`、`files/study_file_service.dart`、`widgets/study_markdown.dart`、`knowledge/**`、`questions/**`、`ai/**`。
- `lib/main.dart`、`lib/data/routes.dart`、`lib/pages/home/settings.dart`：最小 `/study` 入口。
- Flutter 生成的插件注册文件（Windows/Linux/macOS）因新增插件更新；`pubspec.lock` 增加依赖。这些不是手写重构。
- `packages/study_core/`：纯 Dart 数据/formats 核心、独立 `pubspec.yaml`、`analysis_options.yaml`、`dart_test.yaml`、核心测试；`StudyRepository` 新增手动/AI 关联增删改与 AI 生成保存/采纳方法及 16 项测试。
- `test/study/`：66 项控制器/Widget/服务/全流程测试（含 `study_storage_resolver_test.dart` 9 项、`full_flow_test.dart` 全流程 1 项、`study_file_service_test.dart` Android 文件读取 9 项）。
- `docs/study/ARCHITECTURE.md`、`docs/study/FINAL-HANDOFF.md`、`docs/study/formats/*`；本文档。
- 未修改手写、PDF 业务代码、`packages/sbn`、Nextcloud 同步、`.sbn2` 读写实现、`LICENSE.md`。

### 13.2 自动化验证

- `dart test -r expanded`（`packages/study_core`）：**57 tests passed**（37 项阶段 1 + 4 项按知识点反查 + 16 项 AI/手动关联与生成写入）；`dart analyze`：**No issues found**。
- 覆盖：Schema/样例/错误路径；SQLite 表/索引/外键/迁移；合法导入与附件；未知引用警告；幂等；导出-导入-再导出；按 ID 更新与 personal 保留；重叠声明/personal；移除旧导入行；整数规范化；附件去重；非法零写入；事务回滚/附件清理；附件缺失/篡改导出失败；AI ID 冲突；分页/筛选/搜索；文件大小上限；数字附件 ID 路径；手动/AI 关联；AI 生成保存、替换 adopted、回滚与旧建议清理。
- `flutter test --no-pub test/study -r expanded`：**66 tests passed**（知识库、题库、AI 服务/设置、首页、存储解析 9 项、全流程 1 项与 Android 文件读取 9 项等；分项见 `ARCHITECTURE.md` 第 7.1 节）。
- `flutter analyze --no-pub lib/study test/study`：**无 error/warning**，163 条既有风格 info 级提示（analyze 因 info 返回退出码 1）。
- 原有 Saber 自动化基线（阶段 0 只读核查）：125 通过、17 个唯一失败（16 个 SBN golden 像素差 + 1 个 SBA Windows 清理文件占用）、12 个因缺 Ghostscript 跳过；阶段 3–5 后代表测试重跑 17 通过/1 golden 失败。根项目未全绿。
- 最终 Windows/Android 构建均成功（存储修复与 SnackBar 修复后重新构建）；产物大小/SHA/签名、日志见根仓库 `docs/study/ARCHITECTURE.md` 与 `docs/study/FINAL-HANDOFF.md` 的更新记录。精确命令以实际运行日志（`.toolchain/logs/`）为准。

### 13.3 当前未完成/阻塞（必须原样告知接手者）

- **人工/真机验收未通过**：无 Android 设备/模拟器（`adb devices` 为空）；Windows Computer Use 应用访问授权此前超时，本次未获得真实 GUI 交互授权；最终 APK/Windows bundle 的实际安装启动、中文/LaTeX 屏幕渲染、触摸/键盘/滚动、系统文件对话框、三端尺寸、真实系统安全存储持久化未人工走查。自动化和打包不能替代这些。
- **真实 AI 未验证**：未配置真实 Key，未向真实 OpenAI 兼容服务/本地模型发请求；假 Provider/MockClient 已覆盖协议、合法/非法 JSON、候选外 ID 丢弃、超时/非 2xx/网络错误、冲突/依据不足、保存/采纳与不泄露 Key。真实服务兼容性、限流、计费、隐私需实际配置验收。
- **阶段 0 原功能回归与基线**：16 个 SBN golden 像素差、1 个 SBA Windows 清理文件占用、12 个 PDF golden 跳过；原有手写/打字（Quill）/马克笔多色/PDF 导入查看与标注/完整笔记导入导出/Nextcloud 真网同步未完成人工回归，根项目未全绿。
- **交付后 Windows 启动问题已修复但需用户复测**：根因为从资源管理器启动的 `saber.exe` 进程为 Low Integrity，Roaming AppData 创建被拒；`StudyStorageResolver` 改用 `%USERPROFILE%\AppData\LocalLow\Saber\study`（并兼容旧库/回退）。9 项单测含真实文件系统探针通过，低完整性令牌探针确认 LocalLow 可写/Roaming 拒绝；**仍未能自动点击真实图形界面确认**，需用户重新打开最新发布版确认“学习库”可进入。若旧目录已有不可写 `study.db` 会明确停止而不建空库。
- **导入预览 SnackBar 修复**：全流程测试发现上一导入 SnackBar 可能覆盖下一预览页底部确认按钮；`startStudyImport` 已在推入预览前收起当前 SnackBar，并通过全流程测试。
- **交付后 Android 导入问题已修复但需用户复测**：用户提供的 `math-g7-up-knowledge-base.json`（苏科版 2024 七上，60 个知识点）经真实 `study_core` 校验 0 错误/0 警告、可导入并可导出再校验，格式无问题；失败是 file_picker 13.6.3 Android 侧在下载/最近/第三方文档提供方复制缓存路径时返回 `unknown_path`。已新增 `MainActivity` 原生 MethodChannel，使用 `ACTION_OPEN_DOCUMENT` + `ContentResolver.openInputStream` 直接读字节，不走缓存路径；`StudyFileService` Android 分支改走该通道，流式 32 MiB 上限并映射中文错误（建议改用“文件管理/设备存储”）；其他平台保持 file_picker。新增 9 项文件服务测试，全量学习库测试 66 项通过，Android APK 重建成功（`compileReleaseKotlin` 通过）。**本环境没有 Android 真机，仍需用户在手机上安装最新 APK 验证实际选择器与导入**；原生通道未实现 LostData 恢复，Activity 被系统回收时会提示重新选择。
- **交付后 Windows PDF 笔记保存/启动弹窗问题已修复但需用户复测**：用户导入 PDF 后点保存无反应且无返回主页入口，并每次启动弹“帮我们改善程序”提示。根因是 `D:\DSH\STU` 构建产物继承了 **Low Mandatory Level**，Explorer 启动的 Saber 进程为 Low Integrity（0x1000），无法写入 Medium 标签的 `Documents\Saber` 与原 Saber 偏好；原编辑器保存失败时 release 静默返回，`SaveIndicator` 不会变成返回箭头。已将 `build\windows\x64\runner\Release` 递归设置 Medium 标签，Explorer 启动实测进程为 `0x2000`；同时 release 构建不再自动弹 Sentry 同意框（仅 debug 保留以兼容上游 golden 测试），新安装 `sentryConsent` 默认 `denied`，设置页仍可手动开启。未改编辑器/PDF/笔记引擎。`browse_navigation_test`、`undo_disables_autosave_test`、`sentry_filter_test`、`home_subpage_transition_test` 共 26 项通过，新增 `sentry_consent_policy_test` 2 项通过；改动文件 analyze 无问题。**真实 GUI 的 PDF 保存/返回及无弹窗仍需用户手动确认**；若把 Release 复制回 Low 标签目录需重新设置目标目录 Medium 标签或直接运行修复后的 Release。
- **仍存在的边界/限制**：知识库/题库控制器分页读入后在内存筛选、列表懒构建；题库列表为 AI 标记逐题读取 personal；JSON 重复对象键取后值；无附件 GC、无删除 UI；导入声明关联不可在 UI 撤销；AI 附件仅图片显示、不解析 PDF；不提供 FTS/向量检索/OCR；无学习库自动同步。测试里只出现 `test-placeholder-*` 形式假占位 Key，真实 Key 未进入仓库/数据库/日志/导出。
- **工作区/环境状态**：本机 `.toolchain/` 为工具链和缓存，不在仓库；Gradle 临时覆盖已恢复上游；`android/fallback-key.jks` 被 gitignore 但保留；`pubspec.lock` 官方来源；未创建 Git commit。新环境按 `ARCHITECTURE.md` 第 2.3 节准备 PDFium/Sentry/Gradle/NDK 缓存。

### 13.4 重新开始时的优先顺序

1. 由用户在 Windows 实际重新打开最新发布版，进入“学习库”复测修复；在 Android 手机/平板**安装最新 APK（含 Android 原生文件读取修复）**，先用 `math-g7-up-knowledge-base.json` 验证导入/预览/确认，再验证导出/浏览/题库/AI 设置与真实模型请求，并回归原 Saber 手写/打字/PDF/笔记导入导出/同步。
2. 清理阶段 0 自动化基线（SBN golden 环境、SBA 文件占用、Ghostscript）并把根项目全量测试全绿作为门槛。
3. 视数据规模再做 SQL/FTS 下推、AI 标记批量查询、字体/包体子集化等可选优化。
4. 每阶段更新本节、第 3 节状态与 `ARCHITECTURE.md`；**在人工/真实接口验收完成前不得将阶段标为正式验收通过**。

---

## 15. 学习库笔记关联（v1.4，2026-12-25 用户确认）

> 本节记录用户本次明确确认的功能范围与实现，优先于前文第一版“不做笔记关联”的历史边界；不改变 `.sbn2` 格式、手写/PDF 引擎与 JSON schema 1.0。

### 15.1 用户确认的需求

- 两个入口都要：从学习库多选生成新笔记；在已有 Saber 笔记中插入学习库引用。
- 新笔记为标准可编辑 `.sbn2` 笔记；引用内容是文字/公式图片快照，关联记录保存在独立 SQLite；支持任意输入（不仅高考/数学）。
- 知识点写入标题、摘要、正文；题目写入题干、选项、原答案、原解析（有则写）；生成前可勾选是否包含答案与原解析；**不写 AI 生成内容**。
- 同一份笔记可混合选择知识点和题目；学习库首页提供统一选择器，知识库/题库列表也支持多选生成；保留选择顺序。
- 公式转成 PNG 图片嵌入笔记，其余文字保持可编辑（Quill 富文本）；若个别公式渲染失败，保留可编辑的 LaTeX 源码并提示。
- 已有笔记插入时追加到末尾并新建文字页，不改动已有手写/文字/PDF 页面；自动保存。
- 知识点/题目详情可看到关联笔记并打开；笔记编辑器菜单“学习库关联”可查看来源并跳转到详情；笔记重命名/移动/删除时同步关联。

### 15.2 数据与持久化

- `StudyDatabase.currentVersion = 2`；v1→v2 迁移新增：
  ```sql
  CREATE TABLE study_note_links (
    note_path TEXT NOT NULL,
    item_type TEXT NOT NULL CHECK(item_type IN ('knowledge_point', 'question')),
    item_id TEXT NOT NULL,
    created_at TEXT NOT NULL,
    PRIMARY KEY (note_path, item_type, item_id)
  );
  CREATE INDEX idx_study_note_links_item ON study_note_links(item_type, item_id);
  ```
- `note_path` 是不带 `.sbn2/.sbn` 扩展的 Saber 笔记路径（根目录笔记形如 `/标题`）；不要求文件或目标条目当前存在，方便显示缺失来源并允许清理；没有外键，不改现有表。v1 旧数据库的原有数据保留。
- `StudyRepository` 新增：`addNoteLinks`（幂等、输入去重、UTC 时间）、`getNoteLinks`、`getLinksForItem`、`renameNotePath`、`renameNotePathPrefix`、`deleteNoteLinks`、`deleteNoteLinksPrefix`。前缀匹配以路径分隔符为边界（`/dir` 不匹配 `/directory`），嵌套前缀移动有专门处理。
- 关联仅存在 `study.db`；不写进 `.sbn2`、JSON 导出、Nextcloud 同步或学习库 JSON schema，也不写 API Key。

### 15.3 笔记内容构建与公式

- `lib/study/notes/study_note_builder.dart`：`StudyNoteMarkdownBuilder` 负责标题合法化、知识点/题目内容拼装（不读 AI 字段）、长内容分页（每项另起页；每页约 20 行/1200 字符阈值，显示公式按多行估算）；`StudyNotePageBuilder` 把 Markdown→HTML→Quill Delta，公式先抽取为占位符，再替换为真实渲染出的 PNG data URI；`flutter_quill_delta_from_html` 与 `markdown` 提升为直接依赖（版本已在原锁文件、官方源）。
- `lib/study/notes/study_formula_renderer.dart`：`WidgetStudyFormulaRenderer` 在阻塞式加载层下用应用已捆绑的 `val_latex_flutter`（`Math.tex`）渲染行内/独立公式并由 `RepaintBoundary` 捕获 PNG；在一次生成中批量处理所有公式，显示进度；失败返回空并回退为 HTML 转义的 `<code>$tex$</code>` 可编辑文本。
- `lib/study/notes/study_image_embed_builder.dart`：在 `InnerCanvas` 的 `QuillEditorConfig.embedBuilders` 中提供 `StudyImageEmbedBuilder`，只渲染本文档生成的 Quill image embed（PNG data URI 或 http 图片）；没有此类 embed 的原笔记行为不变，未修改 `.sbn2` 版本号（仍 19）或手写/PDF/同步引擎。
- `lib/study/notes/study_note_generator.dart`：`StudyNoteGenerator` 注入 `StudyNotePageBuilder`/`StudyNoteWriter`。生产 `DefaultStudyNoteWriter` 用 `EditorCoreInfo.createEmpty` + `saveToBinary` 生成标准 `.sbn2`，`FileManager.suffixFilePathToMakeItUnique('/标题')` 确定根目录唯一路径，追加一个空白文字页，然后写入关联；写关联失败时删除刚生成的笔记。标题去掉 `\\/:*?"<>|` 等非法字符并限制 72 字符，空标题回退“学习笔记”。
- `lib/study/notes/study_note_insertion.dart`：`appendStudyNotePages` 只在 `coreInfo.pages` 末尾追加新页并注册 Quill 监听，不修改既有页面；编辑器随后记录 `HistoricMultiplePageInsert`、触发 `autosaveAfterDelay()` 并滚动到新页。

### 15.4 UI 与笔记联动

- **统一混合选择器**：`StudyNoteReferencePickerPage` / `StudyNotePickerController` 同时加载知识点和题目；带搜索、知识点/题目 Tab、已选计数、全选当前可见、清空；按首次勾选顺序保留选择；支持可选标题字段与“题目包含答案与原解析”开关（默认开）。首页学习库“学习笔记”卡片→“选择内容生成笔记”使用它；生成后打开编辑器。
- **列表多选**：`KnowledgeListPage`、`QuestionListPage` AppBar 新增“多选生成学习笔记”按钮（`study-knowledge-select-note` / `study-question-select-note`）；进入选择模式后点击卡片切换勾选、支持全选当前/清空，底部“生成笔记”弹出标题与（题库）答案解析选项；导航使用 GoRouter `/edit?path=...`。选择按钮不依赖异步加载完成才可点，避免 AppBar 未随控制器刷新导致首次禁用。
- **编辑器**：`EditorBottomSheet` 顶部新增“学习库笔记”区：“插入学习库引用”（只读笔记禁用）与“学习库关联”。插入时在编辑器内直接打开统一选择器，调用 `buildPagesForReferences`（使用 `StudyNoteLinkService.instance.repository` 打开同一 `study.db`），追加页面、记录历史/自动保存并写关联；部分公式失败会提示。`StudyNoteLinksPage` 列出笔记关联的知识点/题目，并可打开对应详情。
- **详情页**：`StudyRelatedNotesCard` 加入知识点详情与题目详情，按条目反查关联笔记；笔记存在时可打开 `/edit`，缺失时显示原因并提供“清理关联”；打开返回后刷新。
- **FileManager 联动**：`moveFile` 对 `.sbn2/.sbn` 笔记成功后调用 `renameNotePath`（资产 `.sbn2.N`/`.p` 不触发）；`deleteFile` 删除笔记后清理全部该路径关联（文件已不存在也会尝试清理）；`renameDirectory` 调用 `renameNotePathPrefix` 同步目录下全部笔记。所有 hook 的数据库异常仅记 warning，不阻断文件操作。
- **测试隔离**：`StudyNoteLinkService.testInstance` 可注入测试仓储；`StudyNoteGenerator.noteGenerator` 可注入到首页/列表页；`StudyNoteGenerator.writer`/`pageBuilder` 可在测试提供内存 writer 与假公式渲染器。

### 15.5 验证与已知限制

- `study_core`：`dart analyze` 无问题；`dart test -r expanded` **77 项通过**（原 57 + 数据库迁移相关 3 + note_links 17）。
- 学习库 Flutter：`flutter test --no-pub test/study` **86 项通过**（新增 `study_note_builder_test` 9、`study_note_integration_test` 9、`study_note_formula_renderer_test` 1、`study_note_editor_menu_test` 1；其余原测试保持通过）。其中真实 `Math.tex` 渲染测试验证输出为有效 PNG；集成测试覆盖混合选择、首页/列表生成、编辑器关联页跳转、详情关联笔记打开/清理、FileManager 重命名/移动/删除联动、公式图片 embed 与富文本、AI 字段不进入笔记、includeAnswers 开关、分页/标题、空选择报错。
- 改动文件 `flutter analyze --no-pub ...` 无 error/warning（仍有项目既有风格 info 提示；analyze 因 info 返回退出码 1）。
- 代表性原有 root 测试 30 项运行：29 通过，`test/fm_write_stream_test.dart: system directory watch` 1 项失败（预期 `/test`、实际绝对临时路径，为 FileManager 目录监听在本环境的既有问题，与笔记关联 hook 无关）；根项目完整测试仍有已知 golden/文件占用/缺 Ghostscript 等基线缺口，尚未全绿。
- **尚未人工验证**：真实 Windows/Android GUI 中公式图片在编辑器画布/Light/Dark 下的实际排版、点击/删除图片、滚动、保存后重开及真机触控；统一选择器大库性能；与外部笔记路径、特殊文件名的边界；原 Saber 手写/PDF/同步人工回归。Android 无真机/模拟器，Windows 未进行真实 GUI 自动化点击；需用户在最新发布版复测。
- **快照语义**：知识点/题目更新不会自动改写已写入笔记的文字或公式图片；关联只说明来源，笔记中内容可任意编辑；需要更新可重新生成/插入，旧内容不会自动删除。笔记文件改名/移动/删除的关联同步只覆盖经过 FileManager 的应用内操作；外部直接改文件系统可能留下缺失关联（详情页可清理）。

---

## 16. 学习库管理增强：删除、难度筛选与重点标记（v1.6，2026-12-26 用户确认）

### 16.1 已确认需求

- 知识库、题库均支持删除：知识点/题目详情页单条删除；知识库/题库列表多选后批量删除；**不直接删除整张试卷**（保留试卷元数据，可能留下 0 题试卷）。
- 删除为本机彻底删除并清理关联；删除后导出 JSON 不再包含被删条目；重新导入原 JSON 可重新生成条目，但不会恢复已删除的重点标记。笔记正文/公式图片快照不修改。
- 知识库支持难度多选筛选：1–5 级 + “未标记难度”；多选难度为 OR，未标记匹配 `difficulty == null`，与其他筛选取交集。
- 知识库支持本机“重点”标记：详情页与列表卡片可切换星标；筛选栏“只看重点”可筛选重点知识点；标记只存本机 DB，不修改/不导出 JSON Schema 1.0。

### 16.2 数据与仓储（study_core）

- 数据库版本 `currentVersion = 3`；v3 迁移新增：
  ```sql
  CREATE TABLE study_key_knowledge_points (
    knowledge_point_id TEXT PRIMARY KEY,
    created_at TEXT NOT NULL
  );
  CREATE INDEX idx_study_key_kps_created ON study_key_knowledge_points(created_at);
  ```
  无外键；v1/v2 旧库顺序升级并保留旧数据。
- `StudyRepository` 新增：`setKnowledgePointKey(id,isKey,{now})`、`isKnowledgePointKey(id)`、`getKeyKnowledgePointIds()`；`deleteKnowledgePoint(id)`、`deleteKnowledgePoints(ids)`、`deleteQuestion(id)`、`deleteQuestions(ids)`（返回实际删除主记录数；批量事务、重复 ID 去重，空 id 抛 ArgumentError，不存在 ID 计数 0 但显式传入 ID 的遗留关联会被清理）。
- **删除知识点**（事务）：删除 `question_kp_links`（所有 source/status）；从题目 `knowledge_point_ids_json` 精确移除 ID；从其他知识点 `prerequisite_ids_json`/`related_ids_json` 精确移除 ID（`KP-1` 不误伤 `KP-10`）；删除该 KP 的 `study_note_links`；删除重点标记；删除 `knowledge_points` 行。不改题目答案/AI 历史/附件/笔记文件；不更新未变化行的时间戳。引用 JSON 非法时抛错回滚。
- **删除题目**（事务）：显式清理 `question_kp_links`、`ai_generations`、该题 `study_note_links`，再删 `questions` 行；保留试卷、其他题目/关联/AI 历史、附件文件。
- 重点标记独立表不被导入 upsert 触碰；导入/更新同 ID 后保留重点及 `created_at`；删除 KP 清理；导出 JSON 字节不因重点标记变化。重点状态不进入 AI 提示词/生成内容/学习库同步。

### 16.3 Flutter UI / 控制器

- `KnowledgeListController`：新增 `onlyKey`、`selectedDifficulties`、`includeUnmarkedDifficulty`、`difficultyLabel`、`keyError`、`toggleDifficulty`、`setIncludeUnmarkedDifficulty`、`clearDifficultyFilter`、`setOnlyKey`、`toggleKey`；`load()` 同时读取重点 ID（失败时保留知识点列表并暴露 `keyError`，不把未知状态当重点）；`hasActiveFilters`/`clearFilters` 包含难度和重点；`_applyFilters` 组合年级/学科/章节/搜索/难度/重点。重点变更即时更新可见列表并持久化。
- `KnowledgeListPage`：筛选栏新增“难度：…”多选对话框（1–5 级 + 未标记难度，清除/完成）与“只看重点”`FilterChip`；重点读取失败显示错误条与重试；卡片增加可点击星标（`study-kp-key-toggle-<id>`，不触发打开详情），星标失败/读取错误时不误显示；从详情返回列表时重新加载。
- `KnowledgeDetailPage`：AppBar 增加星标（`study-kp-detail-key-toggle`，加载/保存中禁用，失败回滚并提示；`study-kp-detail-key-retry` 可重试读取）与删除按钮（`study-kp-detail-delete`）；删除确认后调用仓储、显示“已删除知识点”、返回列表。
- `QuestionDetailPage`：AppBar 增加删除（`study-question-detail-delete`），确认后删除并返回列表。
- `QuestionListPage`：保留多选生成笔记，底部新增“删除选中”（`study-question-selection-delete`）；`KnowledgeListPage` 同增 `study-knowledge-selection-delete`；多选底栏文字改为“已选 N 个知识点/道题目”，按钮加宽换行避免窄屏溢出；删除确认通过共享 `showStudyDeleteConfirmDialog`（`study-delete-cancel`/`study-delete-confirm`），取消不删、确认后清空选择并刷新；失败保留选择并提示。
- 主题：重点星标实心金色/空心（`Icons.star_rounded`/`Icons.star_border_rounded`），卡片星标与详情一致；“只看重点”使用 FilterChip 星标。

### 16.4 验证与边界

- `study_core`：`dart analyze` 无问题；`dart test -r expanded` **93 项通过**（原 77 + 数据库 v3/升级 1 + 重点 6 + 删除 9）。
- Flutter：`flutter test --no-pub test/study` **89 项通过**（原 86 + 控制器筛选测试 1 + `library_manage_test.dart` 2 项 UI 删除/筛选/星标流程）；新增删除/筛选/星标测试覆盖取消/确认、单条/批量、组合筛选、仅重点、清除、重新加载后重点保留、试卷保留等。改动文件 `flutter analyze` 无 error/warning（仅既有 info 风格提示）；`dart format` 通过。
- 本机构建/测试环境备注：native asset 钩子重新用 MSVC 编译 PDFium gate 时，如果 `TEMP/TMP` 为默认不可写用户临时目录会报 cl D8018；将 `TEMP/TMP` 指向工作区可写临时目录（`.tmp_flutter_tests`）后测试通过。Android 构建仍需既有本地 Gradle/MICROSOFT JDK 临时覆盖及不含开发插件的 GeneratedPluginRegistrant，构建后恢复属性/生成物不提交。
- 构建结果（2026-12-26）：Windows 编译/AOT 完成，`app.so` 29,115,352 字节（SHA-256 `6a59a765…33f4`），但 `flutter build windows` 的 MSBuild INSTALL 因本机工作区目录 ACL `Permission denied`（非源码错误）失败；手动 `cmake --build build/windows/x64 --config Release --target INSTALL` 退出码 0 并核对产物（ZIP 27,680,972 字节 `5f410a…29c4`）。Android 构建退出码 0（`assembleRelease` 382.9s），APK **166,765,269 字节** SHA-256 `4041adc7…06b2`，v2 签名通过；Gradle/daemon 属性已恢复上游值。`lastRealease/SHA256SUMS.txt` 已更新并通过 `sha256sum -c`。
- 限制：不提供软删除/回收站/撤销；批量删除后不可恢复（只可从外部 JSON 重新导入）；不删除附件文件（无 GC）；题目删除后保留 0 题试卷；题库不新增难度筛选；不支持批量标记/取消重点；重点仅本机、不参与 JSON 导出/换设备迁移；真实 GUI/真机点击、布局视觉与异常持久化体验仍待用户人工验收。

---

## 14. 变更记录

| 版本 | 日期 | 说明 |
|---|---|---|
| 1.0 | 2026-12-25 | 将上位任务书与阶段 0/1 已确定架构、格式、合并语义、阶段门禁、测试和防偏移规则合并为开发设计基线；记录当前未验收/阻塞状态 |
| 1.1 | 2026-12-25 | 依据用户“优化并继续按方案阶段开发”“对照 DEVELOPMENT-DESIGN.md 进行开发与测试”的指示和交付后实测反馈，更新阶段状态、Windows 数据目录解析（LocalLow 优先/旧库兼容/回退）、测试与构建记录；未降低验收标准，真机/真实接口/人工验收未通过项保持显式标记 |
| 1.2 | 2026-12-25 | 依据用户 Android 手机导入报 `unknown_path` 的实测反馈，记录用户 JSON 校验结果、Android SAF 原生读取修复与 9 项文件服务测试（学习库测试 66 项）；未降低真机/真实接口验收门槛，仍待用户手机复测 |
| 1.3 | 2026-12-25 | 依据用户 Windows 导入 PDF 后保存无反应/无返回及启动“帮助改善程序”弹窗的实测反馈，记录 Low Mandatory Label 根因与 Windows Release 递归设 Medium 标签的部署修复、release 关闭自动 Sentry 弹窗并默认拒绝上报、26 项原 home/editor 测试与 2 项新增策略测试；未修改原编辑器/PDF/笔记格式，仍待用户 GUI 复测 |
| 1.4 | 2026-12-25 | 用户两轮确认新增通用“学习库笔记关联”：不改 `.sbn2` 格式，新增混合选择生成/已有笔记插入引用、公式图片 + 可编辑富文本、`study_note_links`（SQLite v2）、双向查看/跳转与 FileManager 联动；记录 77 项 core + 86 项学习库测试与未人工验证项 |
| 1.5 | 2026-12-25 | 按用户要求将学习库提升为首页主导航一级标签（与白板同级，`/home/study`），设置页快捷入口保留；新增导航/路由测试 |
| 1.6 | 2026-12-26 | 用户确认新增删除知识点/题目（单条+批量、本机彻底删除清理关联）、知识库难度多选筛选（含未标记）与重点标记（详情/列表星标+只看重点、仅本机）、DB v3；记录 core 93/学习库 89 项测试及边界 |

后续对本文件的任何修改，必须说明依据（用户确认/新阶段授权/实测发现），并同步更新相关 Schema、说明、样例、测试和 `ARCHITECTURE.md`；不得仅改文字以放行尚未满足的实现。
