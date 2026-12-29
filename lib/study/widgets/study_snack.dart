import 'package:material_ui/material_ui.dart';

/// Shows a short SnackBar, replacing any message still on screen so rapid
/// actions do not queue stale feedback.
void showStudySnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}