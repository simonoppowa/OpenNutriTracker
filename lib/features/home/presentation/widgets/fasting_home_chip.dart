import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Renders while a fasting session is active, and after it reached its target
/// until the fasting screen has shown that. The chip is the home
/// surface's entire participation in fasting — no "start a fast" prompt
/// when dormant, no streak, no encouragement copy, all in line with the
/// rest of #84.
class FastingHomeChip extends StatelessWidget {
  const FastingHomeChip({super.key});

  static const _iconSize = 18.0;

  /// The height of the chip during a fast, also while there is none.
  static double heightOf(BuildContext context) {
    final label = TextPainter(
      text: TextSpan(text: ' ', style: Theme.of(context).textTheme.labelLarge),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final line = math.max(label.height, _iconSize);
    label.dispose();
    return Dimens.spacing4 + 2 * (Dimens.spacing12 + Dimens.hairline) + line;
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          locator<FastingBloc>()
            ..add(const FastingLoadRequested(storesCompletion: false)),
      // The chip owns its own FastingBloc, so a fast started or ended on
      // the fasting screen only shows up here once Home reloads (#1636).
      child: BlocListener<HomeBloc, HomeState>(
        bloc: locator<HomeBloc>(),
        listenWhen: (_, state) => state is HomeLoadedState,
        listener: (context, _) => context.read<FastingBloc>().add(
          const FastingLoadRequested(storesCompletion: false),
        ),
        child: const _FastingHomeChipView(),
      ),
    );
  }
}

class _FastingHomeChipView extends StatelessWidget {
  const _FastingHomeChipView();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FastingBloc, FastingState>(
      builder: (context, state) {
        final String label;
        final IconData icon;
        if (state is FastingActive) {
          final remaining = _formatHoursMinutes(state.remaining);
          label = S.of(context).fastingHomeChipBody(remaining);
          icon = Icons.timer_rounded;
        } else if (state is FastingCompleted) {
          label = S.of(context).fastingNotificationCompleteTitle;
          icon = Icons.check_rounded;
        } else {
          return const SizedBox.shrink();
        }
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final palette = isDark ? AppPalette.dark : AppPalette.light;
        final accent = Theme.of(context).colorScheme.primary;
        final textTheme = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing16,
            Dimens.spacing4,
            Dimens.spacing16,
            0,
          ),
          child: Semantics(
            identifier: 'home-fasting-chip',
            child: Material(
              color: Colors.transparent,
              borderRadius: Dimens.borderRadiusM,
              child: InkWell(
                borderRadius: Dimens.borderRadiusM,
                onTap: () => Navigator.of(context)
                    .pushNamed(NavigationOptions.fastingRoute),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing16,
                    vertical: Dimens.spacing12,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: Dimens.borderRadiusM,
                    border: Border.all(
                      color: palette.border,
                      width: Dimens.hairline,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: FastingHomeChip._iconSize,
                        color: accent,
                      ),
                      const SizedBox(width: Dimens.spacing8),
                      Flexible(
                        child: Text(
                          label,
                          style: textTheme.labelLarge?.copyWith(
                            color: palette.textStrong,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // Minutes resolution on the chip — seconds would twitch every tick.
  String _formatHoursMinutes(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h == 0) return '${m}m';
    return '${h}h ${m}m';
  }
}
