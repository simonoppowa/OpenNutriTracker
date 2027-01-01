import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Builds part of a Trends screen from the loaded state.
typedef TrendsCardBuilder =
    Widget Function(
      BuildContext context,
      TrendsLoaded state,
      AppPalette palette,
    );

/// What the Trends tab and each metric's page show while the shared bloc has
/// no loaded state: a spinner, or the error with a retry.
class TrendsLoadedBuilder extends StatelessWidget {
  final TrendsCardBuilder builder;

  const TrendsLoadedBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocBuilder<TrendsBloc, TrendsState>(
      // A reload keeps the loaded page until its result is in: a spinner in
      // between would flash and lose the scroll position on every resume.
      buildWhen: (previous, current) =>
          !(previous is TrendsLoaded && current is TrendsLoading),
      builder: (context, state) {
        // A failed reload also replaces the charts: they could be old, for
        // another range, or another profile's.
        if (state is TrendsFailed) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Center(
              child: ErrorDialog(
                errorText: S.of(context).errorLoadingTrends,
                // Refresh, not Load: it keeps the range the user picked.
                onRefreshPressed: () =>
                    context.read<TrendsBloc>().add(const RefreshTrendsEvent()),
                retryIdentifier: 'trends-retry',
              ),
            ),
          );
        }
        if (state is! TrendsLoaded) {
          return const Center(child: CircularProgressIndicator());
        }
        // Never one profile's charts under another's name.
        if (context.read<TrendsBloc>().isOfPreviousProfile) {
          return const Center(child: CircularProgressIndicator());
        }
        return builder(context, state, palette);
      },
    );
  }
}
