import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';

/// An onboarding page's content in two groups either side of iPhone Duo's
/// fold, for the book pose.
///
/// The page lays its body out the full width of the screen when split (see
/// `OnboardingScreen`), so [columns] line up with the fold. Each column gets
/// back the 16 pt margin the page otherwise gives its content. Both columns
/// scroll with the page.
///
/// Children that hold typed text in their own State need a [GlobalKey] to
/// keep it when the device turns and they move between this row and the
/// page's single column.
class OnboardingFoldRow extends StatelessWidget {
  final FoldColumns columns;
  final List<Widget> leading;
  final List<Widget> trailing;
  final CrossAxisAlignment crossAxisAlignment;

  static const margin = 16.0;

  const OnboardingFoldRow({
    super.key,
    required this.columns,
    required this.leading,
    required this.trailing,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  @override
  Widget build(BuildContext context) {
    Widget column(List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: margin),
      child: Column(crossAxisAlignment: crossAxisAlignment, children: children),
    );
    return columns.row(
      context,
      crossAxisAlignment: CrossAxisAlignment.start,
      leading: column(leading),
      trailing: column(trailing),
    );
  }
}
