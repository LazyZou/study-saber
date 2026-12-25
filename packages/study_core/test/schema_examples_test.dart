import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

void main() {
  late JsonSchema knowledgeSchema;
  late JsonSchema questionSchema;
  late StudyValidator validator;

  setUpAll(() {
    knowledgeSchema = JsonSchema.create(
      jsonDecode(File(knowledgeBaseSchemaPath).readAsStringSync()),
    );
    questionSchema = JsonSchema.create(
      jsonDecode(File(questionBankSchemaPath).readAsStringSync()),
    );
    validator = loadStudyValidatorFromDocs();
  });

  test('合法知识库样例通过 Schema 和导入校验器', () {
    final json = jsonDecode(readStudyFixture(validKnowledgeBasePath));
    expect(
      knowledgeSchema.validate(json, validateFormats: true).isValid,
      isTrue,
    );
    final result = validator.validateBytes(
      readStudyFixtureBytes(validKnowledgeBasePath),
    );
    expect(result.errors, isEmpty);
    expect(result.document, isNotNull);
  });

  test('合法题库样例通过 Schema 和导入校验器', () {
    final json = jsonDecode(readStudyFixture(validQuestionBankPath));
    expect(
      questionSchema.validate(json, validateFormats: true).isValid,
      isTrue,
    );
    final result = validator.validateBytes(
      readStudyFixtureBytes(validQuestionBankPath),
    );
    expect(result.errors, isEmpty);
    expect(result.document, isNotNull);
  });

  const cases = <String, ({String path, bool schemaRejects})>{
    'invalid-syntax.json': (path: r'$', schemaRejects: true),
    'invalid-missing-required.json': (
      path: r'$.knowledge_points[0].title',
      schemaRejects: true,
    ),
    'invalid-enum.json': (path: r'$.questions[0].type', schemaRejects: true),
    'invalid-duplicate-id.json': (
      path: r'$.questions[1].id',
      schemaRejects: false,
    ),
    'invalid-wrong-type.json': (
      path: r'$.knowledge_points[0].difficulty',
      schemaRejects: true,
    ),
    'invalid-unknown-schema-version.json': (
      path: r'$.schema_version',
      schemaRejects: true,
    ),
    'invalid-question-missing-options.json': (
      path: r'$.questions[0].options',
      schemaRejects: true,
    ),
    'invalid-unknown-paper.json': (
      path: r'$.questions[0].paper_id',
      schemaRejects: false,
    ),
    'invalid-unknown-asset.json': (
      path: r'$.questions[0].asset_ids[0]',
      schemaRejects: false,
    ),
    'invalid-duplicate-option-labels.json': (
      path: r'$.questions[0].options[1].label',
      schemaRejects: false,
    ),
    'invalid-asset-mime-mismatch.json': (
      path: r'$.assets["IMG-NUMBER-LINE-01"].data_base64',
      schemaRejects: false,
    ),
    'invalid-bad-base64.json': (
      path: r'$.assets["IMG-NUMBER-LINE-01"].data_base64',
      schemaRejects: true,
    ),
  };

  for (final entry in cases.entries) {
    test('非法样例 ${entry.key} 被拒绝并定位到 ${entry.value.path}', () {
      final bytes = File('$studyDocsRoot/examples/${entry.key}')
          .readAsBytesSync();
      final result = validator.validateBytes(bytes);
      expect(result.errors, isNotEmpty);
      expect(result.document, isNull);
      expect(
        result.errors.map((issue) => issue.path),
        contains(entry.value.path),
        reason: result.errors.join('\n'),
      );

      if (entry.key == 'invalid-syntax.json') {
        expect(result.errors.first.code, 'json_syntax_error');
        expect(
          () => jsonDecode(utf8.decode(bytes)),
          throwsA(isA<FormatException>()),
        );
        return;
      }

      final schema =
          entry.key.contains('knowledge-base') ||
              entry.key.contains('missing-required') ||
              entry.key.contains('wrong-type') ||
              entry.key.contains('unknown-schema-version')
          ? knowledgeSchema
          : questionSchema;
      final schemaResult = schema.validate(
        jsonDecode(utf8.decode(bytes)),
        validateFormats: true,
      );
      expect(
        schemaResult.isValid,
        isNot(entry.value.schemaRejects),
        reason: 'Schema 与语义校验职责应保持清晰',
      );
    });
  }

  test('未知字段、重复关键词、非法日期时间都会被拒绝', () {
    Map<String, dynamic> baseQuestionBank() =>
        jsonDecode(readStudyFixture(validQuestionBankPath))
            as Map<String, dynamic>;

    final unknownField = baseQuestionBank()..['api_key'] = 'sk-test-secret';
    final unknownResult = validator.validateText(jsonEncode(unknownField));
    expect(
      unknownResult.errors.map((issue) => issue.path),
      contains(r'$.api_key'),
    );
    expect(unknownResult.errors.first.code, 'unknown_field');

    final duplicateKeyword = jsonDecode(
      readStudyFixture(validKnowledgeBasePath),
    ) as Map<String, dynamic>;
    (duplicateKeyword['knowledge_points'] as List)[0]['keywords'] = [
      '有理数',
      '有理数',
    ];
    expect(
      validator.validateText(jsonEncode(duplicateKeyword)).errors,
      isNotEmpty,
    );

    final badDate = baseQuestionBank();
    ((badDate['questions'] as List)[0]['personal']
            as Map)['links'][0]['created_at'] =
        '2025-03-01 08:00:00';
    final badDateResult = validator.validateText(jsonEncode(badDate));
    expect(badDateResult.errors, isNotEmpty);
  });

  test('数字开头的附件 ID 在错误路径中保持对象键形式', () {
    final json = jsonDecode(
      readStudyFixture(validKnowledgeBasePath),
    ) as Map<String, dynamic>;
    json['assets'] = {
      '123': {'mime': 'image/png'},
    };
    ((json['knowledge_points'] as List)[0] as Map)['asset_ids'] = ['123'];
    final result = validator.validateText(jsonEncode(json));
    expect(result.errors, isNotEmpty);
    expect(
      result.errors.map((issue) => issue.path),
      contains(r'$.assets["123"].data_base64'),
      reason: result.errors.join('\n'),
    );
  });
}
