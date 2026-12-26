import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/organizer/study_organizer_settings_page.dart';

/// AI endpoint settings. The API key is only persisted through
/// [StudyAiConfigStore] (platform secure storage in production).
class StudyAiSettingsPage extends StatefulWidget {
  const StudyAiSettingsPage({super.key, this.dependencies});

  final StudyAiDependencies? dependencies;

  @override
  State<StudyAiSettingsPage> createState() => _StudyAiSettingsPageState();
}

class _StudyAiSettingsPageState extends State<StudyAiSettingsPage> {
  late final StudyAiDependencies _dependencies;
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  bool _obscureKey = true;
  bool _loadingConfig = true;
  bool _saving = false;
  bool _testing = false;
  String? _error;
  String? _status;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _dependencies = widget.dependencies ?? StudyAiDependencies.production();
    unawaited(_loadConfig());
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  StudyAiConfig get _config => StudyAiConfig(
    baseUrl: _baseUrl.text,
    model: _model.text,
    apiKey: _apiKey.text,
  );

  Future<void> _loadConfig() async {
    try {
      final config = await _dependencies.store.load();
      if (!mounted) return;
      if (config != null) {
        _baseUrl.text = config.baseUrl;
        _model.text = config.model;
        _apiKey.text = config.apiKey;
      }
      setState(() => _loadingConfig = false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingConfig = false;
        _error = '读取已保存的 AI 配置失败，请重新填写或清除配置。';
      });
    }
  }

  void _onFieldChanged(String _) {
    setState(() {
      _status = null;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving || _testing) return;
    final validation = _config.validate();
    if (validation != null) {
      setState(() {
        _error = validation;
        _status = null;
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _status = null;
    });
    try {
      await _dependencies.store.save(_config);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _statusIsError = false;
        _status = 'AI 配置已保存到系统安全存储。';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存 AI 配置失败，请检查系统安全存储是否可用。';
      });
    }
  }

  Future<void> _testConnection() async {
    if (_saving || _testing) return;
    final config = _config;
    final validation = config.validate();
    if (validation != null) {
      setState(() {
        _error = validation;
        _status = null;
      });
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
      _status = null;
    });
    try {
      await _dependencies.service.testConnection(config);
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = false;
        _status = '连接成功：AI 服务返回了有效响应。';
      });
    } on StudyAiException catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = true;
        _status = '连接失败：${error.message}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = true;
        _status = '连接失败：无法完成请求，请检查地址、模型和网络。';
      });
    }
  }

  Future<void> _clear() async {
    if (_saving || _testing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除 AI 配置？'),
        content: const Text(
          '将从系统安全存储中删除 Base URL、模型名和 API Key。不会删除已生成的 AI 解析记录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('study-ai-clear-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _dependencies.store.clear();
      if (!mounted) return;
      _baseUrl.clear();
      _model.clear();
      _apiKey.clear();
      setState(() {
        _error = null;
        _statusIsError = false;
        _status = 'AI 配置已清除。';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '清除 AI 配置失败，请稍后重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final busy = _saving || _testing;
    final config = _config;
    return Scaffold(
      appBar: AppBar(title: const Text('AI 设置')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.privacy_tip_outlined,
                        color: colors.onSecondaryContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '只有你点击“测试连接”或题目详情中的“AI 分析”时才会发送网络请求。'
                          '发送内容仅包括当前题目、原答案/原解析（如有）和必要的候选知识点片段，'
                          '不会自动上传整本教材或整个知识库。API Key 保存在系统安全存储，'
                          '不写入学习库数据库、日志或导出 JSON。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSecondaryContainer,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_loadingConfig)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: LinearProgressIndicator(),
                  )
                else ...[
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OpenAI 兼容接口',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '支持 OpenAI 兼容的 Chat Completions 接口，以及本地 Ollama 等服务。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            key: const ValueKey('study-ai-base-url'),
                            controller: _baseUrl,
                            enabled: !busy,
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            onChanged: _onFieldChanged,
                            decoration: const InputDecoration(
                              labelText: 'Base URL',
                              hintText: 'https://api.openai.com/v1 或 http://localhost:11434/v1',
                              helperText:
                                  '兼容 /v1 基地址；若地址未以 /chat/completions 结尾会自动追加。',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          if (config.usesLocalHttp) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: colors.tertiaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 18,
                                    color: colors.onTertiaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '正在使用本地 HTTP 地址：允许用于本机或可信局域网服务，但流量未加密。',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colors.onTertiaryContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          TextField(
                            key: const ValueKey('study-ai-model'),
                            controller: _model,
                            enabled: !busy,
                            autocorrect: false,
                            onChanged: _onFieldChanged,
                            decoration: const InputDecoration(
                              labelText: '模型名称',
                              hintText: '例如 gpt-4o-mini、qwen2.5:7b',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            key: const ValueKey('study-ai-api-key'),
                            controller: _apiKey,
                            enabled: !busy,
                            obscureText: _obscureKey,
                            autocorrect: false,
                            enableSuggestions: false,
                            onChanged: _onFieldChanged,
                            decoration: InputDecoration(
                              labelText: 'API Key',
                              helperText: '本地服务可留空或填占位值；远程服务需要真实 Key。',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                key: const ValueKey('study-ai-toggle-key'),
                                tooltip: _obscureKey
                                    ? '显示 API Key'
                                    : '隐藏 API Key',
                                onPressed: () =>
                                    setState(() => _obscureKey = !_obscureKey),
                                icon: Icon(
                                  _obscureKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            _StatusBanner(
                              key: const ValueKey('study-ai-error'),
                              message: _error!,
                              isError: true,
                            ),
                          ],
                          if (_status != null) ...[
                            const SizedBox(height: 12),
                            _StatusBanner(
                              key: const ValueKey('study-ai-status'),
                              message: _status!,
                              isError: _statusIsError,
                            ),
                          ],
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.icon(
                                key: const ValueKey('study-ai-save'),
                                onPressed: busy ? null : _save,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.save_outlined, size: 19),
                                label: Text(_saving ? '正在保存…' : '保存配置'),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey('study-ai-test'),
                                onPressed: busy ? null : _testConnection,
                                icon: _testing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.wifi_tethering,
                                        size: 19,
                                      ),
                                label: Text(_testing ? '正在测试…' : '测试连接'),
                              ),
                              TextButton.icon(
                                key: const ValueKey('study-ai-clear'),
                                onPressed: busy ? null : _clear,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                ),
                                label: const Text('清除配置'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    key: const ValueKey('study-organizer-ai-settings'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StudyOrganizerSettingsPage(),
                      ),
                    ),
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: const Text('配置资料整理模型（AI 整理题库）'),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '提示：Windows 使用凭据管理器、Android 使用系统 Keystore 支持的安全存储。'
                    '保存后可在题目详情页手动点击“AI 分析”；未配置或离线时，学习库的导入、浏览和导出仍可正常使用。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.55,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background = isError
        ? colors.errorContainer
        : colors.primaryContainer;
    final foreground = isError
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline,
            size: 19,
            color: foreground,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: foreground,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
