import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Says that a food's numbers are a model's estimate (#1640).
///
/// Words beside the icon, not an icon alone: the words are what a screen
/// reader speaks, and an icon would have to be learned. It may take a
/// second line before it ellipsizes, because half of this label says nothing.
class AiEstimateLabel extends StatelessWidget {
  const AiEstimateLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.auto_awesome_rounded, size: 14, color: color),
        const SizedBox(width: Dimens.spacing4),
        Flexible(
          child: Text(
            S.of(context).aiEstimateLabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
