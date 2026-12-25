import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';

/// Renders image embeds produced when generated study notes contain formulas
/// or other inline images. Saber normally stores images as separate canvas
/// objects, so these embeds are used only by the study-note generator; notes
/// without them render exactly as before.
class StudyImageEmbedBuilder extends EmbedBuilder {
  const StudyImageEmbedBuilder();

  @override
  String get key => BlockEmbed.imageType;

  @override
  bool get expanded => false;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final value = embedContext.node.value.data;
    if (value is String && value.startsWith('data:image/')) {
      final comma = value.indexOf(',');
      if (comma > 0) {
        try {
          final bytes = base64Decode(value.substring(comma + 1));
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Image.memory(
              Uint8List.fromList(bytes),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) =>
                  _brokenImage(context),
            ),
          );
        } catch (_) {
          return _brokenImage(context);
        }
      }
    }
    if (value is String && value.startsWith('http')) {
      return Image.network(
        value,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => _brokenImage(context),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _brokenImage(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      color: theme.colorScheme.errorContainer,
      child: Text(
        '[公式图片无法显示]',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
    );
  }
}
