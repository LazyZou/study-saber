import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:saber/study/ai/study_ai_config.dart';

/// Separate OpenAI-compatible text model used only by the built-in organizer.
/// It never shares storage with the question AI-analysis configuration.
abstract class StudyOrganizerConfigStore {
  Future<StudyAiConfig?> load();
  Future<void> save(StudyAiConfig config);
  Future<void> clear();
}

class SecureStudyOrganizerConfigStore implements StudyOrganizerConfigStore {
  SecureStudyOrganizerConfigStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const storageKey = 'saber.study.organizer.config.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<StudyAiConfig?> load() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return StudyAiConfig.fromStorageJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(StudyAiConfig config) => _storage.write(
    key: storageKey,
    value: jsonEncode(config.toStorageJson()),
  );

  @override
  Future<void> clear() => _storage.delete(key: storageKey);
}
