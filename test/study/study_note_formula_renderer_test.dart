import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/notes/study_formula_renderer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('WidgetStudyFormulaRenderer produces real PNG formula images', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    Map<String, StudyRenderedFormula?>? results;
    var done = false;
    Object? failure;
    const renderer = WidgetStudyFormulaRenderer(pixelRatio: 1.0);
    renderer
        .renderAll(context, const [
          StudyFormulaRequest(
            id: 'inline',
            latex: r'x^2 + \frac{1}{2}',
            display: false,
          ),
          StudyFormulaRequest(
            id: 'display',
            latex: r'\Delta = b^2 - 4ac',
            display: true,
          ),
        ])
        .then(
          (value) {
            results = value;
            done = true;
          },
          onError: (Object error, StackTrace stackTrace) {
            failure = error;
            done = true;
          },
        );
    for (var i = 0; i < 60 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(failure, isNull);
    expect(done, isTrue, reason: 'formula rendering did not complete');
    final inline = results!['inline'];
    final display = results!['display'];
    expect(inline, isNotNull);
    expect(display, isNotNull);
    for (final formula in [inline!, display!]) {
      expect(formula.pngBytes, isNotEmpty);
      expect(formula.pngBytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(formula.width, greaterThan(1));
      expect(formula.height, greaterThan(1));
      expect(formula.dataUri, startsWith('data:image/png;base64,'));
      expect(Uint8List.fromList(formula.pngBytes), isNotEmpty);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('正在生成笔记'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
