import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/organizer/study_organizer_config.dart';

/// Settings for the dedicated text model used by the built-in organizer.
/// This page is intentionally separate from the question AI-analysis config.
class StudyOrganizerSettingsPage extends StatefulWidget {
  const StudyOrganizerSettingsPage({super.key, this.store, this.client});
  final StudyOrganizerConfigStore? store;
  final StudyAiClient? client;

  @override
  State<StudyOrganizerSettingsPage> createState() =>
      _StudyOrganizerSettingsPageState();
}

class _StudyOrganizerSettingsPageState
    extends State<StudyOrganizerSettingsPage> {
  late final StudyOrganizerConfigStore _store;
  late final StudyAiClient _client;
  final _baseUrl = TextEditingController();
  final _model = TextEditingController();
  final _apiKey = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? SecureStudyOrganizerConfigStore();
    _client = widget.client ?? HttpStudyAiClient();
    _load();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    StudyAiConfig? config;
    try {
      config = await _store.load();
    } catch (e) {
      if (mounted) setState(() => _error = '读取配置失败：$e');
    }
    if (!mounted) return;
    setState(() {
      _baseUrl.text = config?.baseUrl ?? '';
      _model.text = config?.model ?? '';
      _apiKey.text = config?.apiKey ?? '';
      _loading = false;
    });
  }

  StudyAiConfig get _config => StudyAiConfig(
    baseUrl: _baseUrl.text.trim(),
    model: _model.text.trim(),
    apiKey: _apiKey.text.trim(),
  );

  Future<void> _save() async {
    if (_busy) return;
    final error = _config.validate();
    if (error != null) {
      setState(() {
        _error = error;
        _status = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      await _store.save(_config);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '资料整理模型配置已安全保存。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '保存失败：$e';
      });
    }
  }

  Future<void> _test() async {
    if (_busy) return;
    final error = _config.validate();
    if (error != null) {
      setState(() {
        _error = error;
        _status = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = '正在测试连接…';
    });
    try {
      await _client.complete(
        config: _config,
        systemPrompt: '你是连通性测试助手。',
        userPrompt: '请只回复 OK。',
        timeout: const Duration(seconds: 20),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '连接成功。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
        _error = '连接失败：$e';
      });
    }
  }

  Future<void> _clear() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除资料整理模型配置？'),
        content: const Text('仅清除资料整理模型配置，不影响题目 AI 分析配置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _store.clear();
      if (!mounted) return;
      _baseUrl.clear();
      _model.clear();
      _apiKey.clear();
      setState(() {
        _busy = false;
        _error = null;
        _status = '资料整理模型配置已清除。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '清除失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('资料整理模型')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
              children: [
                Text(
                  '用于题库“AI 整理”的独立文本模型（OpenAI 兼容 /chat/completions）。'
                  '与“题目 AI 分析”模型分开，仅调用文字模型，不支持视觉/OCR。',
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('study-organizer-ai-base-url'),
                  controller: _baseUrl,
                  decoration: const InputDecoration(
                    labelText: 'Base URL',
                    hintText: 'https://api.example.com/v1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('study-organizer-ai-model'),
                  controller: _model,
                  decoration: const InputDecoration(
                    labelText: '模型名',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('study-organizer-ai-api-key'),
                  controller: _apiKey,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'API Key',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? '显示 Key' : '隐藏 Key',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (_status != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _status!,
                    key: const ValueKey('study-organizer-ai-status'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    key: const ValueKey('study-organizer-ai-error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('study-organizer-ai-save'),
                      onPressed: _busy ? null : _save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存配置'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('study-organizer-ai-test'),
                      onPressed: _busy ? null : _test,
                      icon: const Icon(Icons.wifi_tethering_rounded),
                      label: const Text('测试连接'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('study-organizer-ai-clear'),
                      onPressed: _busy ? null : _clear,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('清除配置'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'API Key 只保存在系统安全存储中，不写入学习库数据库、日志、导出 JSON 或整理报告。'
                  '资料整理时会把你选择的文件文本分段发送到上述 AI 服务；不会自动后台调用。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}
