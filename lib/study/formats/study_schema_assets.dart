import 'package:flutter/services.dart';

import 'package:study_core/study_core.dart';

/// Loads the shipped schema documents from Flutter assets. The same files are
/// used as formal documentation under `docs/study/formats/`.
class StudySchemaAssets {
  static Future<StudyValidator> load(AssetBundle bundle) async {
    final knowledgeBase = await bundle.loadString(
      StudyValidator.knowledgeBaseSchemaAsset,
    );
    final questionBank = await bundle.loadString(
      StudyValidator.questionBankSchemaAsset,
    );
    return StudyValidator.fromSchemaText(
      knowledgeBaseSchemaText: knowledgeBase,
      questionBankSchemaText: questionBank,
    );
  }
}
