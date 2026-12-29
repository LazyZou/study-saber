import 'package:material_ui/material_ui.dart';

/// Shared labeled dropdown used by the knowledge-base and question-bank filter
/// bars. A `null` value selects [allLabel].
class StudyFilterDropdown<T> extends StatelessWidget {
  const StudyFilterDropdown({
    super.key,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  static final Object _all = Object();

  final String label;
  final String allLabel;
  final T? value;
  final List<(T, String)> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        isDense: true,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<Object>(
          value: value ?? _all,
          isExpanded: true,
          isDense: true,
          items: [
            DropdownMenuItem<Object>(value: _all, child: Text(allLabel)),
            for (final option in options)
              DropdownMenuItem<Object>(
                value: option.$1 as Object,
                child: Text(option.$2, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (selected) {
            onChanged(selected == _all ? null : selected as T?);
          },
        ),
      ),
    );
  }
}