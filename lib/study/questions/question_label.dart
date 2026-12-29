import 'package:study_core/study_core.dart';

String studyQuestionTypeLabel(StudyQuestionType type) {
  return switch (type) {
    StudyQuestionType.singleChoice => '单选题',
    StudyQuestionType.multipleChoice => '多选题',
    StudyQuestionType.trueFalse => '判断题',
    StudyQuestionType.fillBlank => '填空题',
    StudyQuestionType.shortAnswer => '简答题',
    StudyQuestionType.calculation => '计算题',
    StudyQuestionType.proof => '证明题',
    StudyQuestionType.application => '应用题',
    StudyQuestionType.other => '其他',
  };
}