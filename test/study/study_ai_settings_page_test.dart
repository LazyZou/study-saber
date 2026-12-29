import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/ai/study_ai_settings_page.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeStudyAiConfigStore store;
  late FakeStudyAiClient client;
  late StudyAiDependencies dependencies;

  setUp(() {
    store = FakeStudyAiConfigStore();
    client = FakeStudyAiClient(response: 'OK');
    final service = StudyAiService(store: store, client: client);
    dependencies = StudyAiDependencies(store: store, service: service);
  });

  String fieldText(WidgetTester tester, String key) {
    return tester
            .widget<TextField>(find.byKey(ValueKey(key)))
            .controller
            ?.text ??
        '';
  }

  testWidgets('loads stored config, hides key by default and can toggle it', (
    tester,
  ) async {
    store.config = const StudyAiConfig(
      baseUrl: 'http://localhost:11434/v1',
      model: 'qwen2.5:7b',
      apiKey: 'local-placeholder',
    );
    await pumpStudyApp(
      tester,
      StudyAiSettingsPage(dependencies: dependencies),
      size: const Size(800, 1100),
    );
    expect(fieldText(tester, 'study-ai-base-url'), 'http://localhost:11434/v1');
    expect(fieldText(tester, 'study-ai-model'), 'qwen2.5:7b');
    expect(fieldText(tester, 'study-ai-api-key'), 'local-placeholder');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('study-ai-api-key')))
          .obscureText,
      isTrue,
    );
    expect(find.textContaining('正在使用本地 HTTP 地址'), findsOneWidget);
    expect(find.textContaining('只有你点击'), findsNothing);
    expect(find.textContaining('不会自动上传整本教材'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('study-ai-toggle-key')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('study-ai-api-key')))
          .obscureText,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects non-local HTTP and saves valid config securely', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      StudyAiSettingsPage(dependencies: dependencies),
      size: const Size(800, 1100),
    );
    await tester.enterText(
      find.byKey(const ValueKey('study-ai-base-url')),
      'http://example.com/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('study-ai-model')),
      'model-x',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study-ai-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('只有 localhost 或局域网地址可以使用 HTTP'), findsOneWidget);
    expect(store.saveCalls, 0);

    await tester.enterText(
      find.byKey(const ValueKey('study-ai-base-url')),
      'http://localhost:11434/v1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('study-ai-api-key')),
      'test-placeholder-local-key',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study-ai-save')));
    await tester.pumpAndSettle();
    expect(store.saveCalls, 1);
    expect(store.config?.baseUrl, 'http://localhost:11434/v1');
    expect(store.config?.model, 'model-x');
    expect(store.config?.apiKey, 'test-placeholder-local-key');
    expect(find.text('AI 配置已保存到系统安全存储。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('test connection shows success and readable errors', (
    tester,
  ) async {
    store.config = const StudyAiConfig(
      baseUrl: 'https://api.example.test/v1',
      model: 'fake-model',
      apiKey: 'test-placeholder-ui-key',
    );
    await pumpStudyApp(
      tester,
      StudyAiSettingsPage(dependencies: dependencies),
      size: const Size(800, 1100),
    );
    await tester.tap(find.byKey(const ValueKey('study-ai-test')));
    await tester.pumpAndSettle();
    expect(client.calls, 1);
    expect(client.lastConfig?.apiKey, 'test-placeholder-ui-key');
    expect(find.textContaining('连接成功'), findsOneWidget);

    client.error = const StudyAiException('AI 服务返回 HTTP 401：invalid key');
    await tester.tap(find.byKey(const ValueKey('study-ai-test')));
    await tester.pumpAndSettle();
    expect(client.calls, 2);
    expect(find.textContaining('连接失败：AI 服务返回 HTTP 401'), findsOneWidget);
    final statusText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('study-ai-status')),
            matching: find.byType(Text),
          ),
        )
        .map((widget) => widget.data ?? '')
        .join();
    expect(statusText, contains('连接失败：AI 服务返回 HTTP 401'));
    expect(statusText, isNot(contains('test-placeholder-ui-key')));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clear asks for confirmation and clears secure config and fields',
    (tester) async {
      store.config = const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-model',
        apiKey: 'test-placeholder-clear-key',
      );
      await pumpStudyApp(
        tester,
        StudyAiSettingsPage(dependencies: dependencies),
        size: const Size(800, 1100),
      );
      await tester.tap(find.byKey(const ValueKey('study-ai-clear')));
      await tester.pumpAndSettle();
      expect(find.text('清除 AI 配置？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(store.clearCalls, 0);
      expect(fieldText(tester, 'study-ai-model'), 'fake-model');

      await tester.tap(find.byKey(const ValueKey('study-ai-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-ai-clear-confirm')));
      await tester.pumpAndSettle();
      expect(store.clearCalls, 1);
      expect(store.config, isNull);
      expect(fieldText(tester, 'study-ai-base-url'), isEmpty);
      expect(fieldText(tester, 'study-ai-model'), isEmpty);
      expect(fieldText(tester, 'study-ai-api-key'), isEmpty);
      expect(find.text('AI 配置已清除。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
