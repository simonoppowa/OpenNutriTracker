import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The field on the add-activity screen that takes one or several
/// activities as text (#1757). It keeps its text, so coming back from the
/// review leaves it there to correct.
class DescribeActivityField extends StatefulWidget {
  /// Completes with true once something of the text has been logged. The
  /// text is then dropped: sending it again would log that part twice.
  final Future<bool> Function(String text) onSubmitted;

  const DescribeActivityField({super.key, required this.onSubmitted});

  @override
  State<DescribeActivityField> createState() => _DescribeActivityFieldState();
}

class _DescribeActivityFieldState extends State<DescribeActivityField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final isLogged = await widget.onSubmitted(text);
    if (isLogged && mounted) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: Dimens.borderRadiusM,
      borderSide: BorderSide(color: color, width: width),
    );
    return Semantics(
      identifier: 'add-activity-describe-input',
      // At a large text size two lines would push the tabs off a small
      // screen while the keyboard is up; the field scrolls instead.
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 88),
        child: TextField(
          controller: _controller,
          // Two lines rather than one: a single-line field drops the line
          // breaks of a pasted list, and they separate activities.
          minLines: 1,
          maxLines: 2,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            filled: true,
            fillColor: palette.surface,
            labelText: S.of(context).addMealDescribeLabel,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: S.of(context).describeActivityInputHint,
            hintMaxLines: 1,
            prefixIcon: Icon(Icons.notes_rounded, color: palette.textMuted),
            suffixIcon: ValueListenableBuilder(
              valueListenable: _controller,
              builder: (context, value, _) => Semantics(
                identifier: 'add-activity-describe-submit',
                child: IconButton(
                  tooltip: S.of(context).bulkAddReviewTitle,
                  onPressed: value.text.trim().isEmpty ? null : _submit,
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ),
            ),
            border: border(palette.border, Dimens.hairline),
            enabledBorder: border(palette.border, Dimens.hairline),
            focusedBorder: border(accent, 1.5),
          ),
        ),
      ),
    );
  }
}
