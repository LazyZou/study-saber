import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/formats/study_schema_assets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:study_core/study_core.dart';

class StudyUiHarness {
  StudyUiHarness({required this.tempDir, required this.dataLayer});

  final Directory tempDir;
  final StudyDataLayer dataLayer;

  Future<void> dispose() async {
    await dataLayer.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  }
}

Future<StudyUiHarness> createStudyUiHarness() async {
  ffi.sqfliteFfiInit();
  final tempDir = await Directory.systemTemp.createTemp('saber_study_ui_');
  final validator = await StudySchemaAssets.load(rootBundle);
  final dataLayer = await StudyDataLayer.openAt(
    rootDirectory: tempDir.path,
    validator: validator,
    // The no-isolate factory completes database calls on the test event loop,
    // so widget tests can await real queries while FakeAsync is active.
    databaseFactory: ffi.databaseFactoryFfiNoIsolate,
  );
  return StudyUiHarness(tempDir: tempDir, dataLayer: dataLayer);
}

Uint8List exampleBytes(String name) =>
    File('docs/study/formats/examples/$name').readAsBytesSync();

Uint8List knowledgeBaseBytes(List<Map<String, dynamic>> points) {
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'schema_version': '1.0',
        'type': 'knowledge_base',
        'knowledge_points': points,
        'assets': <String, dynamic>{},
      }),
    ),
  );
}

Uint8List questionBankBytes(
  List<Map<String, dynamic>> papers,
  List<Map<String, dynamic>> questions, {
  Map<String, dynamic> assets = const {},
}) {
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'schema_version': '1.0',
        'type': 'question_bank',
        'papers': papers,
        'questions': questions,
        'assets': assets,
      }),
    ),
  );
}

Map<String, dynamic> makeKnowledgePoint({
  required String id,
  required String title,
  String grade = '七年级',
  String subject = '数学',
  List<String> chapterPath = const [],
  String? summary,
  String content = '这里是知识点正文。',
  List<String> keywords = const [],
  int? difficulty,
  List<String> prerequisiteIds = const [],
  List<String> relatedIds = const [],
  String? source,
}) {
  final json = <String, dynamic>{
    'id': id,
    'grade': grade,
    'subject': subject,
    'title': title,
    'content': content,
  };
  if (chapterPath.isNotEmpty) json['chapter_path'] = chapterPath;
  if (summary != null) json['summary'] = summary;
  if (keywords.isNotEmpty) json['keywords'] = keywords;
  if (difficulty != null) json['difficulty'] = difficulty;
  if (prerequisiteIds.isNotEmpty) {
    json['prerequisite_ids'] = prerequisiteIds;
  }
  if (relatedIds.isNotEmpty) json['related_ids'] = relatedIds;
  if (source != null) json['source'] = source;
  return json;
}

Map<String, dynamic> makePaper({
  required String id,
  required String title,
  String grade = '七年级',
  String subject = '数学',
}) => {'id': id, 'title': title, 'grade': grade, 'subject': subject};

Map<String, dynamic> makeQuestion({
  required String id,
  required String paperId,
  String type = 'single_choice',
  String? section,
  int? order,
  String? stem,
  List<Map<String, String>> options = const [],
  String? answer,
  String? explanation,
  List<String> knowledgePointIds = const [],
  int? difficulty,
  num? score,
  Map<String, dynamic>? personal,
}) {
  final json = <String, dynamic>{
    'id': id,
    'paper_id': paperId,
    'type': type,
    'stem': stem ?? '题目 $id 的题干',
  };
  if (section != null) json['section'] = section;
  if (order != null) json['order'] = order;
  if (options.isNotEmpty) json['options'] = options;
  if (answer != null) json['answer'] = answer;
  if (explanation != null) json['explanation'] = explanation;
  if (knowledgePointIds.isNotEmpty) {
    json['knowledge_point_ids'] = knowledgePointIds;
  }
  if (difficulty != null) json['difficulty'] = difficulty;
  if (score != null) json['score'] = score;
  if (personal != null) json['personal'] = personal;
  return json;
}

Future<StudyImportResult> importKnowledgePoints(
  StudyDataLayer layer,
  List<Map<String, dynamic>> points,
) async {
  final result = await layer.formats.importBytes(
    knowledgeBaseBytes(points),
    sourceName: 'test-knowledge-base.json',
  );
  expect(result.preview.canImport, isTrue, reason: '${result.preview.errors}');
  return result;
}

class FakeStudyFileService extends StudyFileService {
  FakeStudyFileService();

  PickedStudyFile? pickedFile;
  Object? pickError;
  PickedStudyFile? pickedDocument;
  Object? pickDocumentError;
  int pickDocumentCalls = 0;
  StudySaveResult saveResult = const StudySaveResult.saved(
    'file:///tmp/saber-export.json',
  );
  Object? saveError;
  int pickCalls = 0;
  int saveCalls = 0;
  String? savedFileName;
  Uint8List? savedBytes;

  @override
  Future<PickedStudyFile?> pickStudyJson() async {
    pickCalls++;
    final error = pickError;
    if (error != null) throw error;
    return pickedFile;
  }

  @override
  Future<PickedStudyFile?> pickStudyDocument() async {
    pickDocumentCalls++;
    final error = pickDocumentError;
    if (error != null) throw error;
    return pickedDocument;
  }

  @override
  Future<StudySaveResult> saveStudyJson({
    required String fileName,
    required Uint8List bytes,
  }) async {
    saveCalls++;
    savedFileName = fileName;
    savedBytes = Uint8List.fromList(bytes);
    final error = saveError;
    if (error != null) throw error;
    return saveResult;
  }
}

class FakeStudyAiConfigStore implements StudyAiConfigStore {
  FakeStudyAiConfigStore({StudyAiConfig? config}) : config = config;

  StudyAiConfig? config;
  int loadCalls = 0;
  int saveCalls = 0;
  int clearCalls = 0;

  @override
  Future<StudyAiConfig?> load() async {
    loadCalls++;
    return config;
  }

  @override
  Future<void> save(StudyAiConfig config) async {
    saveCalls++;
    this.config = StudyAiConfig(
      baseUrl: config.baseUrl.trim(),
      model: config.model.trim(),
      apiKey: config.apiKey,
    );
  }

  @override
  Future<void> clear() async {
    clearCalls++;
    config = null;
  }
}

class FakeStudyAiClient implements StudyAiClient {
  FakeStudyAiClient({this.response = '', this.error});

  String response;
  Object? error;
  Duration? delay;
  int calls = 0;
  StudyAiConfig? lastConfig;
  String? lastSystemPrompt;
  String? lastUserPrompt;
  Duration? lastTimeout;

  @override
  Future<String> complete({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required Duration timeout,
  }) async {
    calls++;
    lastConfig = config;
    lastSystemPrompt = systemPrompt;
    lastUserPrompt = userPrompt;
    lastTimeout = timeout;
    final wait = delay;
    if (wait != null) await Future<void>.delayed(wait);
    final failure = error;
    if (failure != null) throw failure;
    return response;
  }
}

/// Fake client that also supports the vision entry point used by the
/// AI-assisted import wizard. Text prompts and page images are both recorded.
class FakeStudyAiVisionClient implements StudyAiClient, StudyAiVisionClient {
  FakeStudyAiVisionClient({this.responses = const [], this.error});

  List<String> responses;
  Object? error;
  int calls = 0;
  final List<String> userPrompts = [];
  final List<List<StudyAiImage>> imageRequests = [];
  final List<bool> usedImages = [];

  @override
  Future<String> complete({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required Duration timeout,
  }) {
    return completeWithImages(
      config: config,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      images: const [],
      timeout: timeout,
    );
  }

  @override
  Future<String> completeWithImages({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required List<StudyAiImage> images,
    required Duration timeout,
    int? maxTokens,
  }) async {
    final index = calls;
    calls++;
    userPrompts.add(userPrompt);
    imageRequests.add(images);
    usedImages.add(images.isNotEmpty);
    final failure = error;
    if (failure != null) throw failure;
    if (responses.isEmpty) return '';
    return responses[index < responses.length ? index : responses.length - 1];
  }
}

Future<void> pumpStudyApp(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(800, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(theme: ThemeData(useMaterial3: true), home: home),
  );
  await tester.pumpAndSettle();
}
