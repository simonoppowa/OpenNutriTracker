import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Takes the place of the camera picture while the app may not use the camera.
/// The system asks only once or twice, after that the settings are the one way
/// to allow it.
class CameraDeniedView extends StatelessWidget {
  final Future<void> Function() onOpenSettings;

  const CameraDeniedView({super.key, required this.onOpenSettings});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final l10n = S.of(context);
    return ColoredBox(
      color: palette.canvas,
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EmptyHint(
                icon: Icons.no_photography_rounded,
                title: l10n.scannerCameraDeniedTitle,
                subtitle: l10n.scannerCameraDeniedHint,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing32,
                ),
                child: Semantics(
                  identifier: 'scanner-open-settings',
                  child: FilledButton(
                    onPressed: onOpenSettings,
                    child: Text(
                      l10n.scannerOpenSettingsButton,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
