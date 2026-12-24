import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks for the year of birth and nothing more (#1313). Pops the year, or
/// null when cancelled. The caller turns a new year into a date with
/// [ValueValidator.birthdayFromYear].
class YearOfBirthDialog extends StatefulWidget {
  /// What is stored now, or null when nothing was entered yet.
  final DateTime? birthday;

  const YearOfBirthDialog({super.key, this.birthday});

  @override
  State<YearOfBirthDialog> createState() => _YearOfBirthDialogState();
}

class _YearOfBirthDialogState extends State<YearOfBirthDialog> {
  late final int _firstYear;
  late final int _lastYear;
  late int _year;

  @override
  void initState() {
    super.initState();
    final birthday = widget.birthday;
    _firstYear = ValueValidator.getFirstBirthYear();
    final lastYear = ValueValidator.getLastBirthYear();
    // A stored year is on the list even when it is too late for a new profile,
    // such as that of someone who turned 13 this year. Opening the dialog and
    // pressing OK must not make them older.
    _lastYear = birthday != null && !birthday.isAfter(DateTime.now())
        ? math.max(lastYear, birthday.year)
        : lastYear;
    // Clamped, because older builds also stored impossible dates: in the
    // future, or more than a lifetime ago.
    _year = (birthday?.year ?? ValueValidator.getInitialBirthYear()).clamp(
      _firstYear,
      _lastYear,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Large text can outgrow a small screen. The buttons stay in view.
      scrollable: true,
      title: Text(S.of(context).yearOfBirthLabel),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _YearGrid(
              // Turning the phone centres the selected year again.
              key: ValueKey(MediaQuery.sizeOf(context)),
              firstYear: _firstYear,
              lastYear: _lastYear,
              selectedYear: _year,
              // A short screen still shows the selected year between the
              // title and the buttons.
              height: (MediaQuery.sizeOf(context).height * 0.4).clamp(
                120.0,
                300.0,
              ),
              onSelected: (year) => setState(() => _year = year),
            ),
            const SizedBox(height: 16),
            // Below the years, so that it is the first to go when space is
            // short.
            Text(S.of(context).yearOfBirthHint),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogCancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_year),
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
  }
}

/// The years as a grid that opens with [selectedYear] in the middle.
///
/// Not Flutter's [YearPicker]: with text any larger than default its rows
/// grow but its scroll offset does not, so it opens, and jumps after every
/// tap, to years decades away from the selected one.
class _YearGrid extends StatefulWidget {
  final int firstYear;
  final int lastYear;
  final int selectedYear;
  final double height;
  final ValueChanged<int> onSelected;

  const _YearGrid({
    super.key,
    required this.firstYear,
    required this.lastYear,
    required this.selectedYear,
    required this.height,
    required this.onSelected,
  });

  @override
  State<_YearGrid> createState() => _YearGridState();
}

class _YearGridState extends State<_YearGrid> {
  ScrollController? _controller;
  late int _columns;
  late double _rowHeight;

  int get _count => widget.lastYear - widget.firstYear + 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final textScaler = MediaQuery.textScalerOf(context);
    _columns = textScaler.scale(1) > 1.6 ? 2 : 3;
    _rowHeight = math.max(48, textScaler.scale(20) + 20);
    if (_controller != null) return;
    final row = (widget.selectedYear - widget.firstYear) ~/ _columns;
    final contentHeight = (_count / _columns).ceil() * _rowHeight;
    _controller = ScrollController(
      initialScrollOffset: (row * _rowHeight - (widget.height - _rowHeight) / 2)
          .clamp(0.0, math.max(0.0, contentHeight - widget.height)),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      identifier: 'year-of-birth-grid',
      container: true,
      explicitChildNodes: true,
      child: SizedBox(
        height: widget.height,
        child: GridView.builder(
          controller: _controller,
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columns,
            mainAxisExtent: _rowHeight,
          ),
          itemCount: _count,
          itemBuilder: (context, index) {
            final year = widget.firstYear + index;
            final isSelected = year == widget.selectedYear;
            return MergeSemantics(
              child: Semantics(
                selected: isSelected,
                inMutuallyExclusiveGroup: true,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    foregroundColor: isSelected
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                    backgroundColor: isSelected ? colors.primary : null,
                  ),
                  onPressed: () => widget.onSelected(year),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatYear(DateTime(year)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
