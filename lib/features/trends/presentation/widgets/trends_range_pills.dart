import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The range Trends covers, from a week to everything logged. Picking one
/// reloads the shared [TrendsBloc], so the overview and an open metric page
/// move together.
class TrendsRangePills extends StatefulWidget {
  /// The ranges to pick from; 0 is the "All" sentinel, which the bloc
  /// resolves to the full span.
  static const ranges = [7, 30, 90, 180, 365, 0];

  final int rangeDays;

  const TrendsRangePills({super.key, required this.rangeDays});

  @override
  State<TrendsRangePills> createState() => _TrendsRangePillsState();
}

class _TrendsRangePillsState extends State<TrendsRangePills> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _showSelected();
  }

  @override
  void didUpdateWidget(TrendsRangePills oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rangeDays != widget.rangeDays) _showSelected();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Where the pills do not all fit, the picked one can be past the edge: on
  /// a page just opened, or when it was picked elsewhere. All pills are
  /// equally wide, so this offset always has the picked one in view.
  void _showSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final index = TrendsRangePills.ranges.indexOf(widget.rangeDays);
      if (index < 0) return;
      _scroll.jumpTo(
        _scroll.position.maxScrollExtent *
            index /
            (TrendsRangePills.ranges.length - 1),
      );
    });
  }

  String _labelOf(S s, int days) => switch (days) {
    7 => s.trendsRangeWeekLabel,
    30 => s.trendsRangeMonthLabel,
    90 => s.trendsRangeThreeMonthsLabel,
    180 => s.trendsRangeSixMonthsLabel,
    365 => s.trendsRangeYearLabel,
    _ => s.allItemsLabel,
  };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        identifier: 'trends-range-selector',
        // Scrolls rather than overflows at a large font on a narrow screen.
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            // Narrower than the default, so all six fit a 360 dp phone.
            style: SegmentedButton.styleFrom(
              // SegmentedButton ignores a minimumSize; this makes it 52 dp.
              visualDensity: const VisualDensity(horizontal: -3),
              padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing8),
            ),
            segments: [
              for (final days in TrendsRangePills.ranges)
                ButtonSegment(
                  value: days,
                  label: Text(_labelOf(s, days)),
                  tooltip: days == 0 ? null : s.trendsRangeTooltip(days),
                ),
            ],
            selected: {widget.rangeDays},
            onSelectionChanged: (selected) => context.read<TrendsBloc>().add(
              LoadTrendsEvent(rangeDays: selected.first),
            ),
          ),
        ),
      ),
    );
  }
}
