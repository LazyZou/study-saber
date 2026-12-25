# 上游 GitHub Actions 工作流（本 Fork 已停用）

这里的文件来自 Saber 上游 `v1.38.0`，原位置为 `.github/workflows/`。

## 为什么停用

- 上游的 `Build for macOS`、`Build for Android`、`Build for Windows`、`Build for iOS`、`Build for Linux`、`Run tests` 等工作流使用上游的签名证书、Play Store 密钥、Sentry/其他 secrets、macOS/签名环境以及 Flutter 子模块；个人学习 Fork 没有这些配置，每次推送 `main` 都会自动触发并失败，给仓库所有者发送大量失败邮件。
- 本 Fork 的 Windows/Android 发布版本已在本地构建并校验，放在交付工作区的 `lastRealease/` 目录（不提交大体积二进制到 Git）。
- 上游的定时任务（更新 landing page、top issues、测试镜像等）和 Dependabot 也不适用于本 Fork，因此一并移出/禁用。

## 当前状态

- `.github/workflows/` 已不存在，GitHub 不会在 push / pull_request / schedule 时自动运行这些工作流。
- `.github/dependabot.yml` 已重命名为 `.github/dependabot.yml.disabled`，Dependabot 不会再自动创建依赖更新分支/PR。
- 之前已经失败的历史运行记录无法撤回；本提交之后不会再因这些工作流产生新的自动失败。

## 如何恢复

如果以后确实要启用某个工作流：

1. 先补齐必要 secrets、签名证书、Flutter 子模块及对应平台环境，确认失败项已修复；
2. 将所需工作流文件移回 `.github/workflows/`（或在 GitHub 网页新建），按需要只保留 `workflow_dispatch` 手动触发；
3. 建议只启用经过验证的工作流（例如只启用 `tests.yml` 或 `windows.yml`），不要重新启用全部上游发布/定时任务。

本地构建与测试命令见仓库根 [README.md](../../README.md)。
