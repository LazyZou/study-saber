import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';

/// Appends newly built study pages after all existing pages without modifying
/// the existing pages. Returns the starting page index for scrolling/history.
int appendStudyNotePages(
  EditorCoreInfo coreInfo,
  List<EditorPage> newPages, {
  required void Function(QuillStruct quill, int pageIndex) listenToQuillChanges,
}) {
  final startPageIndex = coreInfo.pages.length;
  coreInfo.pages.addAll(newPages);
  for (var i = 0; i < newPages.length; i++) {
    listenToQuillChanges(newPages[i].quill, startPageIndex + i);
  }
  return startPageIndex;
}
