import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:val_latex_flutter/val_latex_flutter.dart';

/// One LaTeX formula that should be rasterized for embedding in a note.
class StudyFormulaRequest {
  const StudyFormulaRequest({
    required this.id,
    required this.latex,
    required this.display,
  });

  final String id;
  final String latex;
  final bool display;
}

class StudyRenderedFormula {
  const StudyRenderedFormula({
    required this.pngBytes,
    required this.width,
    required this.height,
  });

  final Uint8List pngBytes;
  final double width;
  final double height;

  String get dataUri => 'data:image/png;base64,${base64Encode(pngBytes)}';
}

/// Rasterizes formulas in one batch, showing a blocking progress dialog while
/// capturing them with the app's bundled LaTeX layout engine.
abstract class StudyFormulaRenderer {
  const StudyFormulaRenderer();

  Future<Map<String, StudyRenderedFormula?>> renderAll(
    BuildContext context,
    List<StudyFormulaRequest> requests,
  );
}

class WidgetStudyFormulaRenderer extends StudyFormulaRenderer {
  const WidgetStudyFormulaRenderer({this.pixelRatio = 1.5});

  final double pixelRatio;

  @override
  Future<Map<String, StudyRenderedFormula?>> renderAll(
    BuildContext context,
    List<StudyFormulaRequest> requests,
  ) async {
    if (requests.isEmpty) return const {};
    final controller = _FormulaCaptureController(requests.length);
    final stateKey = GlobalKey<_FormulaCaptureDialogState>();
    final Future<void> dialogFuture = showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierLabel: '正在生成公式图片',
      barrierColor: Colors.black54,
      transitionDuration: Duration.zero,
      pageBuilder: (dialogContext, _, _) => _FormulaCaptureDialog(
        key: stateKey,
        controller: controller,
        pixelRatio: pixelRatio,
      ),
    );
    final results = <String, StudyRenderedFormula?>{};
    try {
      await controller.ready.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          throw TimeoutException('公式图片渲染窗口未能打开');
        },
      );
      final state = stateKey.currentState;
      if (state == null) return results;
      for (var i = 0; i < requests.length; i++) {
        if (!state.mounted) break;
        results[requests[i].id] = await state.capture(requests[i], i);
      }
    } catch (_) {
      for (final request in requests) {
        results.putIfAbsent(request.id, () => null);
      }
    } finally {
      final stateContext = stateKey.currentContext;
      if (stateContext != null && stateContext.mounted) {
        Navigator.of(stateContext, rootNavigator: true).pop();
      }
      await dialogFuture.catchError((_) {});
      controller.dispose();
    }
    return results;
  }
}

class _FormulaCaptureController extends ChangeNotifier {
  _FormulaCaptureController(this.total);

  final int total;
  final Completer<void> ready = Completer<void>();
  StudyFormulaRequest? current;
  int currentIndex = 0;

  void update(StudyFormulaRequest request, int index) {
    current = request;
    currentIndex = index;
    notifyListeners();
  }
}

class _FormulaCaptureDialog extends StatefulWidget {
  const _FormulaCaptureDialog({
    super.key,
    required this.controller,
    required this.pixelRatio,
  });

  final _FormulaCaptureController controller;
  final double pixelRatio;

  @override
  State<_FormulaCaptureDialog> createState() => _FormulaCaptureDialogState();
}

class _FormulaCaptureDialogState extends State<_FormulaCaptureDialog> {
  final GlobalKey _boundaryKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.controller.ready.isCompleted) {
        widget.controller.ready.complete();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    if (!widget.controller.ready.isCompleted) {
      widget.controller.ready.complete();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<StudyRenderedFormula?> capture(
    StudyFormulaRequest request,
    int index,
  ) async {
    widget.controller.update(request, index);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary = _boundaryKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: widget.pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      final bytes = byteData.buffer.asUint8List();
      final logicalSize = boundary.size;
      return StudyRenderedFormula(
        pngBytes: bytes,
        width: logicalSize.width,
        height: logicalSize.height,
      );
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final captureWidth = math.max(120.0, math.min(760.0, screenWidth - 24));
    final current = controller.current;
    return PopScope(
      canPop: false,
      child: Material(
        color: theme.colorScheme.surface,
        child: SizedBox.expand(
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: captureWidth),
                  child: RepaintBoundary(
                    key: _boundaryKey,
                    child: ColoredBox(
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: current == null
                            ? const SizedBox(width: 1, height: 1)
                            : Math.tex(
                                current.latex,
                                displayMode: current.display,
                                block: false,
                                wrap: current.display,
                                textStyle: TextStyle(
                                  fontSize: current.display ? 22 : 18,
                                  color: Colors.black,
                                  height: 1.15,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: ColoredBox(
                  color: theme.colorScheme.surface,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(
                            '正在生成笔记：渲染公式 '
                            '${math.min(controller.currentIndex + 1, controller.total)}'
                            '/${controller.total}…',
                            style: theme.textTheme.titleMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '公式会以图片嵌入笔记，其余文字保持可编辑。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
