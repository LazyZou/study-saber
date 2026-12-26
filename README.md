# Saber 学习库（Study Library）

> 基于 [Saber](https://github.com/saber-notes/saber) `v1.38.0` 的个人学习用途 Fork。在保留原有手写笔记、PDF、笔记导入导出与同步能力的基础上，新增独立的本地优先“学习库”模块：**知识库、题库、应用内 AI 解析、JSON 导入导出**。

本仓库包含项目完整源码、测试、格式规范、文档和 AI 技能文件。原始 Saber 英文 README 已保留为 [README-upstream.md](README-upstream.md)，其他上游语言说明（如 [README-zh-CN.md](README-zh-CN.md)）一并保留。

## 当前状态（2026-12-27）

- **已实现**：知识库、题库、应用内 AI、导入预览/写入、导出、Windows/Android 适配、JSON 格式与示例、两份 AI 技能；**学习库与笔记关联**（混合多选生成可编辑笔记、已有笔记插入引用、公式转图片、双向关联查看/跳转、关联随重命名/移动/删除同步）；**学习库管理**（知识点/题目单条+批量本机删除并清理关联、知识库难度多选筛选、重点本机标记与只看重点）。
- **自动化**：`study_core` **93 项通过**；学习库 Flutter 测试 **89 项通过**（含笔记关联、删除/难度筛选/重点标记新增测试）；代表性原 Saber 测试 30 项中 29 项通过（`fm_write_stream_test` 目录监听 1 项既有环境失败）；`study_core` `dart analyze` 无问题，改动文件 `flutter analyze` 无 error/warning。
- **构建**：Windows 与 Android 最新版（学习库管理增强：删除/难度筛选/重点标记）发布产物已重建：Windows 编译完成并成功执行 CMake INSTALL（`flutter build windows` 最终 MSBuild INSTALL 因本机构建目录 ACL 拒绝，随后用同一构建树的 `cmake --build ... --target INSTALL` 成功完成，退出码 0）；Android `flutter build apk --release --no-pub` 成功，APK 约 159.0 MiB / 166,765,269 字节，v2 签名通过；最终产物及校验值见下文“发布产物”。
- **未验证/限制**：本环境没有可用 Android 真机或模拟器，Windows 自动化代理未进行真实 GUI 点击验收；**真实手机安装/文件选择、真实 OpenAI 兼容服务请求、真实 Windows/Android 安全存储的系统级持久化、原 Saber 手写/打字/PDF/同步完整人工回归尚未完成**。根项目原有自动化基线仍有已知 golden/文件占用/缺 Ghostscript 项未解决。详见 [docs/study/ARCHITECTURE.md](docs/study/ARCHITECTURE.md) 与 [FINAL-HANDOFF.md](docs/study/FINAL-HANDOFF.md)。

## 功能概览

### 学习库入口

打开 Saber → **首页主导航栏的“学习库”标签**（与“白板”同级：手机底部导航、桌面左侧导航或 Linux 顶栏；路由 `/home/study`），点击直接进入学习库。设置页顶部的“学习库”快捷入口与 `/study` 路由仍然保留。学习库首页展示知识库、题库、AI 设置、学习笔记四张卡片与本地数量。

### 知识库

- 导入知识库 JSON：原始字节 ≤ 32 MiB；校验失败会给出带 JSONPath 的中文错误，非法文件不写入。
- 浏览：按年级、学科筛选，宽屏章节树/窄屏章节抽屉，按标题/摘要/正文/关键词/ID 搜索。
- 详情：Markdown 与 LaTeX 公式（行内 `$...$`、独立 `$$...$$`）、章节、摘要、关键词、来源、难度、先修/相关知识、关联题目。
- 筛选与重点：支持难度 1–5 级多选和“未标记难度”；卡片或详情可切换金色星标“重点”，筛选栏“只看重点”可只看重点知识点；重点只保存在本机学习库数据库，不写入/导出 JSON，更新/重新导入同 ID 知识点会保留，删除知识点后清除。
- 删除：详情页右上角删除单条；列表多选后底部“删除选中”可批量删除（先确认）。为本机彻底删除并清理题目↔知识点关联、题目导入声明、其他知识点引用、笔记关联记录与重点标记；已有笔记正文/公式快照不变，附件文件不删除。
- 导出知识库 JSON（保留附件、个人数据等完整语义）。

### 题库

- 导入题库 JSON：预览试卷/题目/附件、新增/更新计数、错误与警告，用户确认后原子写入。
- 列表：按年级、学科、试卷、题型筛选与搜索，显示题号、题型、题干摘要、所属试卷、是否已有 AI 解析；`ListView.builder` 懒构建。
- 详情：题干、选项、附件图片、答案默认隐藏/可显示；原答案/原解析与 AI 答案/AI 解析分区展示；AI 改写不会覆盖原答案。
- 知识点关联：显示导入/手动/AI 建议/已采纳来源；手动添加/撤销；AI 建议采纳/忽略；可跳转知识点详情；未知引用显示“未找到”。
- 删除：题目详情右上角删除单条；题库列表多选后底部“删除选中”可批量删除（先确认）。同时清理题目↔知识点关联、该题 AI 生成记录和题目笔记关联；试卷元数据保留（可能成为 0 题试卷），其他题目与附件不删除。
- 导出题库 JSON（包含个人关联、AI 生成记录，不包含 API Key）。

### 学习笔记（学习库关联）

- **从学习库生成**：首页“学习笔记”卡片 →“选择内容生成笔记”，或在知识库/题库列表点右上角笔记图标进入多选。统一选择器可搜索、切换知识点/题目 Tab、全选当前可见、清空；按首次勾选顺序把多个知识点/题目生成同一份笔记。可填标题（留空自动“学习笔记”，重名自动加序号）；题目默认写入原答案与原解析（有则写），生成前可取消；**不写入 AI 答案/解析**。
- **生成结果**：标准可编辑 `.sbn2` 笔记，保存到 Saber 笔记根目录；知识点写标题、摘要、正文，题目写题干、选项、原答案、原解析；长内容自动分页并保留一个空白页；生成后自动打开 Saber 编辑器。公式在应用内渲染成 PNG 图片嵌入，其余文字是可编辑的 Quill 富文本；个别公式渲染失败时保留 LaTeX 源码并提示。
- **在已有笔记中插入**：打开笔记 → 右上角“更多”→ 底部“学习库笔记”→“插入学习库引用”；选内容与是否含答案解析后，追加到**末尾的新文字页**（不改动原手写/文字/PDF 页），自动保存。只读笔记禁用插入。
- **双向查看**：知识点/题目详情“关联笔记（N）”列出引用它的笔记，点击可打开编辑；笔记已不存在时提示并可清理关联。笔记编辑器“更多”→“学习库关联”列出该笔记记录的知识点/题目，点击打开详情。
- **存储与联动**：关联只存于学习库独立 SQLite v2 新表 `study_note_links`（不改 `.sbn2` 格式/版本、手写/PDF/同步引擎或学习库 JSON 1.0）；应用内重命名/移动/删除笔记或目录会同步更新/清理关联。笔记内容为快照，知识点/题目后续更新不会自动改写已生成内容。
- **未人工验证**：真实 GUI 中公式图片的视觉大小/行内对齐/深色模式、删除图片、滚动保存重开、长资料实际排版、真实手机触控/文件对话框；自动化与构建通过不等于这些人工验收已通过。详见 `docs/study/ARCHITECTURE.md` 第 11 节与 `docs/study/FINAL-HANDOFF.md`。

### 应用内 AI（OpenAI 兼容接口）

- 设置：Base URL、模型名、API Key（默认掩码、可切换显示）；支持“测试连接”“保存配置”“清除配置”。
- **只在用户手动点击“测试连接”或题目详情“AI 分析/重新生成 AI 解析”时发起请求**；无自动请求/自动上传。
- 上下文只包含当前题目、原答案/原解析（如有）和本地候选知识点片段（已有确认关联优先，再按同年级同学科简单文本匹配，最多 8 个），不发送整库。
- API Key 使用 `flutter_secure_storage` 保存到系统安全存储；不写入学习库 SQLite、导出 JSON、生成记录或本实现日志。仅允许 HTTPS 或本机/局域网 HTTP，本地 HTTP 有未加密提示。
- 输出 JSON 经过严格校验：`answer`、`explanation_markdown`、`suggested_links`、`insufficient_basis`；非法 JSON/类型错误不写库；候选外/不存在的知识点建议丢弃并提示。
- AI 内容有“AI 生成/建议”标识；答案与原答案冲突时提示但保留两者；`insufficient_basis` 显示依据不足警告；关联建议须用户采纳才成为已确认关联。
- 成功结果保存模型名、提示词版本（`1`）、时间、原始响应、解析结果与建议；重新生成保留历史，每题最多一条当前采纳记录；失败不写入采纳状态。

### 文件与存储可靠性

- **Windows 数据目录**：修复了从资源管理器启动时进程处于 Low Integrity 导致无法写 Roaming 的问题；现在默认使用 `%USERPROFILE%\AppData\LocalLow\Saber\study`，并兼容已有 `study.db` 的旧应用支持目录；再按 LocalAppData → 应用支持目录 → Temp 顺序回退，每处都用真实写探针验证。
- **Android JSON 导入**：不使用 file_picker 的缓存路径解析；通过 `MainActivity` 原生通道以 `ContentResolver` 直接读取 SAF 文档字节，避免“下载/最近/第三方文件”入口的 `unknown_path` 错误；流式 32 MiB 上限，中文错误提示。
- **Windows Release 完整性标签**：本机交付目录中的 `release` 文件夹已设为 Medium Integrity Label，避免 Low Integrity 进程无法保存原 Saber 笔记；若在新机器/新目录重建或重新解压，建议在正常用户目录（如桌面/下载）运行，必要时执行：

```powershell
icacls "<解压后的 Release 目录>" /setintegritylevel (OI)(CI)M /T /C /Q
```

### 启动弹窗与隐私

- Release 构建不再自动显示 Sentry “Help improve Saber?” 错误上报同意弹窗；新安装默认拒绝上报，设置页仍可手动开启。Debug 构建保留上游提示供测试。
- 没有账号、登录、云同步服务、聊天问答、自动批量出题、错题本、向量检索、PDF/OCR 解析或学习库自动同步。

## 发布产物（EXE / APK）

预编译产物体积较大，**不提交到 Git 仓库**；在完整交付工作区中位于仓库同级的 `lastRealease/` 目录（本 README 所在目录的上一层）：

```text
lastRealease/
  Saber-Study-Windows-x64/       # 完整可运行目录，直接运行 saber.exe
  Saber-Study-Windows-x64.zip    # 同一 Windows 目录的压缩包
  Saber-Study-Android.apk        # Android 安装包（166,765,269 字节，约 159.0 MiB）
  SHA256SUMS.txt
```

- Windows 必须保留整个 `Saber-Study-Windows-x64` 目录（`saber.exe` 依赖同目录 DLL、`data/` 等）运行，不能只拿走单个 EXE。
- Android APK 由于超过常见的单文件 Git 托管限制（约 157 MB），请通过交付的 `lastRealease` 目录、Git 仓库 Releases 或 Git LFS 分发。
- 最终构建校验值（2026-12-27，v1.6）：
  - Windows `saber.exe`：82,944 字节，SHA-256 `4db7cb6da6dc1420b10304ce8d7ed67d81db840bab51977fca57d390372c7021`
  - Windows `data/app.so`：29,115,352 字节，SHA-256 `6a59a765fee98898293b546ba8f2fb8aff54a973629beed1c3c5db772aff33f4`
  - Windows `Saber-Study-Windows-x64.zip`：27,680,972 字节，SHA-256 `26728f148eb1df3e21b26af7d9891f8314c9e4afad959536dae1900406e07919`
  - Android APK：166,765,269 字节，SHA-256 `4041adc751c63cd3f829dfd870b38cd7d911f88020e2dae88c01160afba606b2`（v2 签名通过，三 ABI：arm64-v8a / armeabi-v7a / x86_64）

> 如果你只收到 Git 仓库本身而没有 `lastRealease/`，请向仓库维护者索取发布产物，或从源码按下方步骤构建。

## AI 技能（Skills）

两份技能位于 [`skills/`](skills/README.md)，均为**通用技能**：不限定年级、学科、教材版本或高考，支持用户上传任意试卷/教材/论文/文件。可直接导入支持 Agent Skills 的 AI，或把 `SKILL.md` 全文粘贴给聊天 AI：

| 技能 | 适用与触发示例 | 输出 |
|---|---|---|
| [saber-knowledge-base](skills/saber-knowledge-base/SKILL.md) | 上传教材/论文/讲义/笔记/文件后说：**“帮我整理这个文件的知识点”**；也支持“帮我整理七年级上册数学的知识库数据” | `knowledge-base-<slug>.json`（`knowledge_base` 1.0；资料结构、年级/学科/版本从文件与请求推断，无法判断用 `"未指定"`/省略） |
| [saber-question-bank](skills/saber-question-bank/SKILL.md) | 上传任意试卷后说：**“帮我整理这份试卷的题目”**；也支持“帮我整理2024年江苏高考数学真题试卷的题目”“2025年江苏语文高考真题”等任意试卷名称 | `question-bank-<slug>.json`（`question_bank` 1.0；从实际试卷读取题目，元数据从试卷/文件名推断） |

支持的文件格式：PDF、Word/DOCX、PPT、TXT、Markdown、图片等**取决于所用 AI 自身具备的文件读取/视觉能力**；若 AI 不能读取附件，它无法真正整理文件，也不应凭空编造。

使用要点：

1. 在支持 Agent Skills 的 AI 中导入对应技能文件夹，然后**同一条消息上传文件并说出触发语**（如“帮我整理这份试卷的题目”“帮我整理这个文件的知识点”）。若之前导入过旧版 `saber-math-g7-kb`/`saber-gaokao-math-2024-js-qb`，请替换为新版两个文件夹。
2. 优先使用能读取附件并写入文件的 AI：它会直接读取你的 PDF/Word/图片并生成 `.json` 文件；纯聊天 AI 会返回完整 JSON，需要手动保存为 UTF-8 `.json`。
3. 题库技能强调**真题/答案不得编造**：AI 只写有可靠依据的原题、答案与解析；没有真实图片时不伪造图/Base64；依赖图形或不确定的题目/答案会省略并在回复中说明。知识库技能同理，不编造论文结论、页码、版本或图片；论文等非教材资料无法判断年级/学科时用 `"未指定"`。
4. 在 Saber 学习库中导入：首页 → 学习库 → 知识库/题库卡片 → 导入 JSON → 预览 → 确认。
5. 更多说明见 [skills/README.md](skills/README.md)；字段规范见 `docs/study/formats/README.md`、两份 Schema 与外置提示词文件。

## 导入/导出 JSON

- 示例文件：`docs/study/formats/examples/valid-knowledge-base.json`、`valid-question-bank.json`。
- 格式说明：`docs/study/formats/README.md`；正式 Schema：`docs/study/formats/knowledge_base.schema.json`、`question_bank.schema.json`。
- 外部 AI 提示词：`docs/study/formats/prompts/generate-knowledge-base.md`、`generate-question-bank.md`。
- 导入前会校验 JSON 语法、版本/类型、严格字段、重复 ID、引用、附件等；原始字节上限 32 MiB。**错误文件不会写入任何数据**；题库/知识库按 ID 更新，缺失的本地记录不删除；已有题目的 `personal` 数据在重新导入时保留。
- 导出的 JSON 为 UTF-8、2 空格缩进，附件从本地内容寻址存储读回并校验 SHA-256/大小；缺失或损坏会失败而不是静默导出缺图。

## 目录结构

```text
respo/
  README.md                       # 本中文说明
  README-upstream.md              # 上游 Saber 英文 README 备份
  LICENSE.md                      # GPL-3.0 与上游许可（保留）
  pubspec.yaml / pubspec.lock     # Flutter 根工程
  lib/study/                      # 学习库 Flutter 功能
    data/                         # 数据层组合根、Windows 存储目录解析
    files/                        # 文件选择/保存（Windows file_picker + Android 原生 SAF 通道）
    knowledge/                    # 知识库列表/详情/章节/导入预览/导出
    questions/                    # 题库列表/详情/关联/AI 分析
    ai/                           # AI 配置/安全存储/提示词/候选/服务/设置页
    widgets/                      # Markdown+LaTeX 等
  packages/study_core/            # 纯 Dart 数据层、格式校验、导入导出、SQLite 仓库与测试
  test/study/                     # 学习库控制器/Widget/服务/全流程测试
  test/sentry_consent_policy_test.dart  # release 不自动弹错误上报同意框的测试
  docs/study/                     # 架构、交接、开发设计、格式 Schema/样例/提示词/技能
  skills/                         # 两份可直接交给其他 AI 的 SKILL.md
  android/ windows/ ...           # Saber 原有平台工程（未重写笔记/PDF/同步）
```

核心分层：业务规则、SQL、JSON Schema 校验、合并与附件逻辑都在纯 Dart 包 `packages/study_core`；Flutter 壳层通过 `StudyDataLayer` 组合使用；不修改原 Saber 手写引擎、`.sbn2` 笔记格式、PDF 模块或 Nextcloud 同步。

## 从源码构建

> **GitHub Actions 提示**：本 Fork 已停用上游 Saber 的全部自动 CI 工作流与 Dependabot，原因与恢复方法见 [.github/workflows-disabled/README.md](.github/workflows-disabled/README.md)。因此推送代码不会再自动触发 macOS/Android/Windows 等上游构建，也不会产生对应失败邮件；发布版由本地构建并放入交付工作区的 `lastRealease/` 目录。

环境要求（本机已验证版本）：

- Flutter 3.50.4 stable / Dart 3.14.4
- Windows：Visual Studio 2022 Build Tools（C++ 桌面开发 + ATL）、Windows SDK
- Android：Android SDK（platform 37/36/35/34、build-tools）、JDK 21、NDK（Flutter 默认 28.2.13676358 与上游 CI 指定 29.0.14206865）、Rust 及 Android targets
- `android/fallback-key.jks` 已包含在仓库（上游 Saber 的 fallback 签名密钥，发布构建需要）；若使用自己的签名配置请替换并遵循 `android/.gitignore`

标准命令（在项目根目录）：

```powershell
flutter pub get

# 学习库核心（纯 Dart）
cd packages/study_core
dart pub get
dart test -r expanded
dart analyze
cd ../..

# 学习库 Flutter 测试
flutter test --no-pub test/study -r expanded

# 构建
flutter build windows
flutter build apk
```

本机交付时使用的 `.toolchain/`、PDFium/Sentry/NDK 缓存和 Gradle 临时覆盖不进入仓库；本机特定网络/原生依赖处理见 [docs/study/ARCHITECTURE.md](docs/study/ARCHITECTURE.md) 第 2.3 节。其他具备正常 Flutter/Android/Windows 工具链的机器按上面标准命令即可；`pubspec.lock` 使用官方 pub.dev/GitHub 来源，无本地 `.toolchain`/镜像地址。

### 本机特有注意事项

- 该工作区位于 `D:\DSH\STU`（带 Low 完整性标签），所以本机构建出的 Windows Release 目录默认可能继承 Low 标签并导致原 Saber 笔记无法保存；交付的 `lastRealease/Saber-Study-Windows-x64` 已递归设置为 Medium。
- Android 构建在本机若 Gradle 官方下载过慢，曾临时修改 `android/gradle/wrapper/gradle-wrapper.properties` 与 `android/gradle/gradle-daemon-jvm.properties` 使用本地 Gradle/Microsoft JDK 21；**已恢复上游值**。具体见架构文档。
- `flutter clean` 后需重新准备 `.dart_tool/hooks_runner` 的 PDFium 缓存以及 `printing`/Sentry 的 Windows 缓存，或按架构文档处理。

## 已知限制与待人工验收

- **真实设备/接口未验证**：无 Android 真机/模拟器；真实 Windows 图形界面交互、真实 Android 文件选择器/安装、真实模型服务请求、真实系统安全存储持久化尚未人工验收。自动化测试与 Mock/fake 覆盖见架构文档。
- **原 Saber 回归**：根项目既有自动化基线中 `test/sbn_test.dart` 有 16 项 golden 像素差、`SBA export and import` 在 Windows 清理 `.sba` 时文件占用失败、12 项 PDF golden 因无 Ghostscript 跳过；原有手写/打字（Quill）/多色马克笔/PDF 导入查看标注/完整笔记导入导出/Nextcloud 真网同步仍需人工回归。本次笔记关联完成后重跑代表性原测试 30 项：29 通过，`test/fm_write_stream_test.dart` 的目录监听断言因临时目录绝对路径失败（1 项既有环境问题）；此前首页/编辑器/无 Sentry 弹窗等 26 + 2 项亦通过，不代表全套回归通过。
- **笔记关联范围**：不修改 `.sbn2` 格式/版本；引用内容为生成时的文字/公式图片快照，不是可刷新卡片，知识点/题目更新不会自动改写笔记；公式图片本身不可编辑（其余文字可编辑）；应用内通过 FileManager 重命名/移动/删除才会同步关联，外部改文件系统可能留下缺失关联（可在详情页清理）；长内容分页为启发式，真实页面排版与图片对齐仍需人工确认。
- **删除/重点/难度范围**：删除是本机彻底删除，无回收站/撤销；不删除附件文件（无附件 GC）；不直接删除试卷，删完题目的试卷仍保留；重新导入原 JSON 可恢复被删条目/关联，但重点标记不会恢复；重点标记仅本机 SQLite 保存，不导出 JSON、不随 Saber 同步，跨设备需重新标记；本次题库不新增难度筛选，也不支持批量标记重点。
- **本机构建环境备注**：Windows 最新版已完成 Dart AOT/编译与手动 CMake INSTALL 并校验产物；`flutter build windows` 的最终 MSBuild INSTALL 因工作区既有目录 ACL（拒绝删除子项/权限）失败，非源码编译错误。Android 构建使用既有本地 Gradle/MICROSOFT JDK 临时覆盖及不含开发插件 `integration_test` 的忽略生成注册文件，构建后已恢复上游属性。Flutter 测试/构建的 native asset 钩子在本机需要把 `TEMP/TMP` 指向可写目录（如 `.tmp_flutter_tests`），否则可能报 cl D8018/临时文件错误；这些环境操作不进入仓库。真实 GUI/真机人工验收仍未完成。
- **固定范围外功能**：不解析 PDF/不做 OCR、不做向量检索、聊天问答、自动批量出题、学习计划、错题本、间隔重复、账号/云同步；不做题目/知识点删除 UI；无附件垃圾回收；导入声明关联不能在 UI 撤销（需更新 JSON 重新导入）；题干/题目仅图片附件，不解析 PDF 附件。
- **性能**：知识库/题库列表目前分页读入后在内存筛选，`ListView.builder` 懒构建；题库列表为 AI 标记逐题读取 personal 数据。大库可继续做 SQL/FTS 下推与批量查询（SQLite JSON1/FTS5 需评估旧 Android 支持）。
- **AI 边界**：不同 OpenAI 兼容服务的 Base URL/额外参数/响应格式可能不同；测试连接发送最小对话请求，部分本地服务可能需要额外配置；应用不承诺所有模型都能稳定输出严格 JSON。AI 内容仅供学习参考，不覆盖原答案；官方解析/答案需以原卷为准。

## 许可证与致谢

- 本项目基于 Saber（<https://github.com/saber-notes/saber>，GPL-3.0），保留 [LICENSE.md](LICENSE.md) 与全部第三方许可/版权声明。上游版本 `v1.38.0`。
- 学习库模块仅为个人学习工具扩展，与 Saber 上游官方无附属关系。使用/分发请遵守 GPL-3.0 及第三方依赖许可。
- 学习库使用的主要新增开源依赖：`gpt_markdown`（Markdown/LaTeX 渲染）及其传递包；其余文件选择、网络、安全存储依赖沿用项目原有依赖。完整清单见 `pubspec.lock` 与各依赖内 LICENSE。
