/// Shared user-facing messages for the study import flows.
const studyImportMissingAiConfigMessage =
    '还没有配置 AI 服务。请先在“AI 设置”里填写 Base URL 和模型名称。';
const studyImportResultTooLargeMessage =
    '识别结果过大，超过单次导入上限（32 MiB）。请拆分文件后分批导入。';
const studyImportCancelledMessage = '已取消。';
const studyImportEmptyContentMessage = '没有从文件里读到可整理的内容。';

/// Strips the noisy `Exception: ` prefix from errors shown to users.
String studyFriendlyErrorMessage(Object error) {
  var message = error.toString();
  if (message.startsWith('Exception: ')) {
    message = message.substring('Exception: '.length);
  }
  return message;
}