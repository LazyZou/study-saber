import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// User-configurable OpenAI-compatible endpoint. The API key is kept only in
/// memory and the platform secure store, never in study.db or exported JSON.
class StudyAiConfig {
  const StudyAiConfig({this.baseUrl = '', this.model = '', this.apiKey = ''});

  final String baseUrl;
  final String model;
  final String apiKey;

  StudyAiConfig copyWith({String? baseUrl, String? model, String? apiKey}) {
    return StudyAiConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      apiKey: apiKey ?? this.apiKey,
    );
  }

  bool get isConfigured => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  Uri? get endpointUri {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return null;
    final Uri uri;
    try {
      uri = Uri.parse(raw);
    } on FormatException {
      return null;
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    if (uri.host.isEmpty) return null;
    final path = uri.path.endsWith('/chat/completions')
        ? uri.path
        : '${uri.path.replaceAll(RegExp(r'/+$'), '')}/chat/completions';
    return uri.replace(path: path);
  }

  bool get usesLocalHttp {
    final uri = Uri.tryParse(baseUrl.trim());
    return uri != null && uri.scheme == 'http' && isLocalHttpHost(uri.host);
  }

  /// Returns a Chinese validation message, or null when usable.
  String? validate() {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return '请填写 Base URL。';
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return 'Base URL 必须是有效的 http(s) 地址。';
    }
    if (uri.scheme == 'http' && !isLocalHttpHost(uri.host)) {
      return '出于安全考虑，只有 localhost 或局域网地址可以使用 HTTP；公网地址请使用 HTTPS。';
    }
    if (model.trim().isEmpty) return '请填写模型名称。';
    return null;
  }

  Map<String, dynamic> toStorageJson() => {
    'base_url': baseUrl.trim(),
    'model': model.trim(),
    'api_key': apiKey,
  };

  factory StudyAiConfig.fromStorageJson(Map<String, dynamic> json) {
    return StudyAiConfig(
      baseUrl: json['base_url'] is String ? json['base_url'] as String : '',
      model: json['model'] is String ? json['model'] as String : '',
      apiKey: json['api_key'] is String ? json['api_key'] as String : '',
    );
  }

  @override
  String toString() =>
      'StudyAiConfig(baseUrl: $baseUrl, model: $model, apiKey: [redacted])';
}

/// Whether an HTTP (not HTTPS) endpoint is limited to loopback/LAN hosts.
bool isLocalHttpHost(String host) {
  final normalized = host.toLowerCase();
  if (normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '::1' ||
      normalized == '[::1]' ||
      normalized == '0.0.0.0') {
    return true;
  }
  if (normalized.startsWith('10.') ||
      normalized.startsWith('192.168.') ||
      normalized.endsWith('.local')) {
    return true;
  }
  final parts = normalized.split('.');
  if (parts.length == 4 && parts[0] == '172') {
    final second = int.tryParse(parts[1]);
    if (second != null && second >= 16 && second <= 31) return true;
  }
  return false;
}

abstract class StudyAiConfigStore {
  Future<StudyAiConfig?> load();
  Future<void> save(StudyAiConfig config);
  Future<void> clear();
}

/// Stores the complete AI config (including API key) using the platform secure
/// storage (Windows Credential Manager / Android Keystore-backed storage).
class SecureStudyAiConfigStore implements StudyAiConfigStore {
  SecureStudyAiConfigStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String storageKey = 'saber.study.ai.config.v1';

  final FlutterSecureStorage _storage;

  @override
  Future<StudyAiConfig?> load() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('AI 配置格式无效。');
    }
    return StudyAiConfig.fromStorageJson(decoded);
  }

  @override
  Future<void> save(StudyAiConfig config) {
    return _storage.write(
      key: storageKey,
      value: jsonEncode(config.toStorageJson()),
    );
  }

  @override
  Future<void> clear() => _storage.delete(key: storageKey);
}
