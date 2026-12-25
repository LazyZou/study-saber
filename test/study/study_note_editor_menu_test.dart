import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/editor_bottom_sheet.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(FlavorConfig.setup);

  testWidgets('editor bottom sheet exposes study-library note actions', (
    tester,
  ) async {
    final coreInfo = EditorCoreInfo.createEmpty(filePath: '/menu-test');
    coreInfo.pages.add(EditorPage());
    addTearDown(coreInfo.dispose);
    var insertCalled = 0;
    var linksCalled = 0;

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const ValueKey('open-editor-menu'),
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (sheetContext) => EditorBottomSheet(
                        invert: false,
                        coreInfo: coreInfo,
                        currentPageIndex: 0,
                        setBackgroundPattern: (_) {},
                        setLineHeight: (_) {},
                        setLineThickness: (_) {},
                        removeBackgroundImage: () {},
                        redrawImage: () {},
                        clearPage: () {},
                        clearAllPages: () {},
                        redrawAndSave: () {},
                        pickPhotos: () async => 0,
                        importPdf: () async => false,
                        canRasterPdf: false,
                        getIsWatchingServer: () => false,
                        setIsWatchingServer: (_) {},
                        onInsertStudyReferences: () => insertCalled++,
                        onOpenStudyLinks: () => linksCalled++,
                      ),
                    );
                  },
                  child: const Text('打开菜单'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-editor-menu')));
    await tester.pumpAndSettle();
    expect(find.text('学习库笔记'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('editor-insert-study-reference')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('editor-open-study-links')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('editor-insert-study-reference')),
    );
    await tester.pumpAndSettle();
    expect(insertCalled, 1);
    expect(find.text('学习库笔记'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('open-editor-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-open-study-links')));
    await tester.pumpAndSettle();
    expect(linksCalled, 1);
    expect(tester.takeException(), isNull);
  });
}
