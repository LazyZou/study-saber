# 学习库阶段 0/1 交接说明

> 后续更新：本文是阶段 0/1 的历史交接记录。阶段 2–5 已继续开发并完成最终工程交付，最新状态、验证证据与未验证项见 `docs/study/FINAL-HANDOFF.md` 和 `docs/study/ARCHITECTURE.md`。

> 打包时间：2026-12-24（工作已暂停）。这是一份可迁移的源码工作副本，不包含本机 SDK、下载缓存和构建产物。

## 当前进度

- 已固定 Saber 上游稳定 tag `v1.38.0`（上游提交 `a817561306e4ffefbf025fc521a77ce5c1d1e5b3`），本地基线提交 `d909fcb73d65c3625a650c99fb23abc8eefbe46c`，分支 `study-tool`。
- 阶段 0：已完成源码能力核对（PDF、手写、打字、马克笔多色、笔记导入导出、响应式导航）、最小“学习库”占位入口（设置页顶部 → `/study`）。**Windows 构建、Android APK 构建、真机运行和原功能回归尚未完成。**
- 阶段 1：已完成两份 JSON Schema、字段说明、合法/非法样例、外部 AI 提示词、SQLite 数据层、校验/预览、原子导入导出、按 ID 合并与个人数据保留规则及测试。未实现知识库/题库 UI，也未实现应用内 AI。
- 阶段 1 自动化测试：最后一次运行 `37 tests passed`（`dart test -r expanded`）；纯 Dart 核心 `dart analyze` 为 `No issues found`。
- 重要：当前工作区的改动**尚未提交**；请先看 `git status` / `git diff`。

## 本包已做的可迁移处理

打包时只复制了当前工作树中应进入 Git 的源码/文档（816 个文件）和 `.git` 历史；没有包含 `.toolchain/`、`build/`、`.dart_tool/`、`android/.gradle/`、生成的插件注册文件等。

另外只在打包副本中做了以下清理，**源工作区没有因此改变**：

- `pubspec.yaml` 中三个 build-only 依赖覆盖恢复为上游固定 Git 引用（`native_toolchain_rust`、`flutter_quill`、`flutter_web_auth_2_desktop_webview`），保留新增的 `sqflite`、`sqflite_common_ffi`、`sqlite3_flutter_libs`、`study_core` 与 Schema assets。
- `pubspec.lock` 中上述三个包恢复为上游固定 Git 条目，pub 地址恢复为 `https://pub.dev`，仍保留 `study_core` 本地包。
- `android/gradle/wrapper/gradle-wrapper.properties`、`android/gradle/gradle-daemon-jvm.properties` 恢复为上游值；没有 `.toolchain` 或本机绝对路径。
- 去掉了生成文件 `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java`；`flutter build apk` 会重新生成。

## 在新电脑上继续

### 必需环境

- Flutter **3.50.4 stable**（Dart 3.14.4 随 Flutter 提供）。
- JDK 21（或可用的 17+）。
- Android：platforms **37.0、36、35、34**，build-tools 37.0.0/36.0.0，NDK **29.0.14206865**，CMake 3.22.1。Saber Android CI 固定使用 NDK 29。
- Windows 桌面及 Rust 原生插件的宿主编译：**Visual Studio 2022 Build Tools，勾选“使用 C++ 的桌面开发”**（包含 MSVC 链接器和 Windows SDK）。本次源环境正是因为缺少它而未能完成构建。
- Rust **1.97.1** 与 Android targets（`aarch64-linux-android`、`armv7-linux-androideabi`、`x86_64-linux-android`）；某些插件还要求 CMake/NDK。
- Windows 下运行纯 Dart 核心测试时，PATH 中需有 64 位 `sqlite3.dll`；生产 APK 由 `sqlite3_flutter_libs` 负责打包，测试 DLL 不需要提交。

### 首次命令

```powershell
cd Saber-Study-Phase01
flutter pub get
cd packages/study_core
dart pub get
dart test -r expanded
cd ../..
flutter build windows
flutter build apk
```

在另一台有网络的机器上，`flutter pub get` 需要 GitHub 和 pub.dev（也可用官方镜像，但不要提交镜像 URL 的 lock 变更）。若 GitHub 很慢，可把三个依赖覆盖临时指向对应固定提交的本地快照；继续提交前恢复为 `pubspec.yaml` 中当前的 Git 引用。

## 继续构建前需要注意

- `docs/study/ARCHITECTURE.md` 的“验证结果”和 Android/Windows 状态仍是暂停时的未完成稿，完成构建后要据实更新。
- 暂停时 Android 构建已经走过 JDK/SDK/NDK/Gradle/部分 Java 编译，停在 **Rust 原生插件需要 Windows 宿主链接器**（缺少 MSVC `link.exe`）；当前电脑没有安装好 Visual Studio C++ 工作负载。这不是 Dart 数据层的问题。
- 另一个上游依赖问题是 `pdfium_dart 0.4.3` 的构建钩子会把 GitHub release tag 的斜杠编码成 `%2F`；本次尝试时该地址对 PDFium `chromium/8125` 返回 HTTP 404。源工作区通过把同一版本的官方二进制放到钩子缓存绕过了它，本包不携带缓存。新电脑如再次遇到，需安装 C++ 工具链并处理这一上游钩子问题（或使用已经修好该问题的兼容依赖），**不要修改 Saber 的 PDF 模块或笔记格式来绕过**。
- 本环境曾尝试 Windows 构建，但无法安装 Visual Studio C++ 工具链；没有生成 Windows 可执行文件，也没有做任何真机/模拟器验证。不要把阶段 0 视作已验收。

## 接手时建议先读

1. `HANDOFF.md`（本文件）
2. `git status` / `git diff --stat`
3. `docs/study/ARCHITECTURE.md`
4. `packages/study_core/test/` 和最后的 `docs/study/formats/README.md`

按任务书约定：只有阶段 0、1 验收通过并得到用户确认后，才开始知识库/题库 UI 或应用内 AI。
