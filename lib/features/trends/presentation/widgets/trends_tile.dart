import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/trends/presentation/pages/trends_metric_page.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/trends_loaded_builder.dart';

/// One tile of the Trends overview: a metric's name, its headline for the
/// range, and a tap that opens the metric's page.
class TrendsTile extends StatelessWidget {
  /// The tile's test and automation handle, also its widget key.
  final String id;
  final String title;
  final Widget child;

  /// What the metric's page shows below the range pills.
  final TrendsCardBuilder page;

  const TrendsTile({
    super.key,
    required this.id,
    required this.title,
    required this.child,
    required this.page,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final text = Theme.of(context).textTheme;
    // The tile sits in an Expanded, so the node needs its own bounds.
    return Semantics(
      identifier: id,
      container: true,
      button: true,
      child: AppCard(
        key: ValueKey(id),
        padding: const EdgeInsets.all(Dimens.spacing16),
        onTap: () => TrendsMetricPage.open(context, title: title, body: page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  // Two lines, not AutoSizeText: that has no intrinsic
                  // height, which a row of two tiles needs.
                  child: Text(
                    title,
                    style: text.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: palette.textMuted),
              ],
            ),
            const SizedBox(height: Dimens.spacing8),
            child,
          ],
        ),
      ),
    );
  }
}

/// A tile's headline: a value and, around it, what the value is.
class TrendsTileValue extends StatelessWidget {
  final String? label;
  final String value;
  final String? caption;

  const TrendsTileValue({
    super.key,
    this.label,
    required this.value,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label case final label?) Text(label, style: text.labelMedium),
        Text(
          value,
          style: text.titleLarge?.copyWith(
            color: palette.textStrong,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (caption case final caption?)
          Text(
            caption,
            style: text.bodySmall?.copyWith(color: palette.textMuted),
          ),
      ],
    );
  }
}
