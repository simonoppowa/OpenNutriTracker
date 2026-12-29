import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';

import 'package:opennutritracker/core/presentation/widgets/accent_preset_tooltip.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class AccentColourScreen extends StatefulWidget {
  const AccentColourScreen({super.key});

  @override
  State<AccentColourScreen> createState() => _AccentColourScreenState();
}

class _AccentColourScreenState extends State<AccentColourScreen> {
  late final SettingsBloc _settingsBloc;

  @override
  void initState() {
    _settingsBloc = locator<SettingsBloc>();
    _settingsBloc.add(LoadSettingsEvent());
    super.initState();
  }

  Future<void> _selectMaterialYou() async {
    final theme = Provider.of<ThemeModeProvider>(context, listen: false);
    // Both writes start at once here and in [_selectColor], so that those of
    // a quick second pick cannot land between them.
    await Future.wait([
      _settingsBloc.setUseMaterialYou(true),
      _settingsBloc.setAccentColor(null),
    ]);
    theme.updateUseMaterialYou(true);
    theme.updateAccentColor(null);
    _settingsBloc.add(LoadSettingsEvent());
  }

  Future<void> _selectColor(Color color) async {
    final argb = color.toARGB32();
    final theme = Provider.of<ThemeModeProvider>(context, listen: false);
    await Future.wait([
      _settingsBloc.setAccentColor(argb),
      // A custom colour should win over Material You; otherwise the picked
      // shade silently does nothing on Android 12+.
      _settingsBloc.setUseMaterialYou(false),
    ]);
    theme.updateAccentColor(argb);
    theme.updateUseMaterialYou(false);
    _settingsBloc.add(LoadSettingsEvent());
  }

  @override
  Widget build(BuildContext context) {
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).settingsAccentColourTitle)),
      body: BlocBuilder<SettingsBloc, SettingsState>(
        bloc: _settingsBloc,
        builder: (context, state) {
          if (state is SettingsFailedState) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(Dimens.spacing16),
              child: Center(
                child: ErrorDialog(
                  errorText: S.of(context).errorLoadingData,
                  onRefreshPressed: () =>
                      _settingsBloc.add(LoadSettingsEvent()),
                  retryIdentifier: 'accent-retry',
                ),
              ),
            );
          }
          if (state is! SettingsLoadedState) {
            return const Center(child: CircularProgressIndicator());
          }
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final palette = isDark ? AppPalette.dark : AppPalette.light;
          final accent = Theme.of(context).colorScheme.primary;
          final materialYouActive = isAndroid && state.useMaterialYou;
          final currentArgb = state.accentColor;
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing32,
            ),
            children: [
              if (isAndroid)
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
                  child: Semantics(
                    identifier: 'accent-option-material-you',
                    child: ListTile(
                      leading: _SwatchTile.iconChip(
                        Icons.auto_awesome_rounded,
                        accent,
                      ),
                      title: Text(
                        S.of(context).settingsMaterialYouTitle,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      subtitle: Text(
                        S.of(context).settingsMaterialYouSubtitle,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: palette.textMuted,
                            ),
                      ),
                      trailing: Icon(
                        materialYouActive
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: materialYouActive ? accent : palette.textMuted,
                      ),
                      onTap: _selectMaterialYou,
                    ),
                  ),
                ),
              if (isAndroid) const SizedBox(height: Dimens.spacing24),
              Padding(
                padding: const EdgeInsets.only(
                  left: Dimens.spacing4,
                  bottom: Dimens.spacing12,
                ),
                child: Text(
                  S.of(context).settingsAccentPresetsHeader,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: palette.textMuted,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.all(Dimens.spacing16),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: accentPresetColors.length,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    childAspectRatio: 1,
                    mainAxisSpacing: Dimens.spacing12,
                    crossAxisSpacing: Dimens.spacing12,
                  ),
                  itemBuilder: (context, index) {
                    final preset = accentPresetColors[index];
                    final color = resolveAccentColor(
                      preset.toARGB32(),
                      Theme.of(context).brightness,
                    );
                    final selected =
                        !materialYouActive && currentArgb == preset.toARGB32();
                    final swatch = Semantics(
                      identifier:
                          'accent-preset-${index.toString().padLeft(2, '0')}',
                      child: InkWell(
                        onTap: () => _selectColor(preset),
                        borderRadius: Dimens.borderRadiusM,
                        child: Container(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: Dimens.borderRadiusM,
                            border: selected
                                ? Border.all(
                                    color: palette.textStrong,
                                    width: 3,
                                  )
                                : Border.all(
                                    color: palette.border,
                                    width: Dimens.hairline,
                                  ),
                          ),
                          child: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  color: AppPalette.readableOn(color),
                                )
                              : null,
                        ),
                      ),
                    );
                    return AccentPresetTooltip(preset: preset, child: swatch);
                  },
                ),
              ),
              const SizedBox(height: Dimens.spacing24),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
                child: Semantics(
                  identifier: 'accent-custom-colour',
                  child: ListTile(
                    leading: _SwatchTile.iconChip(Icons.colorize_rounded, accent),
                    title: Text(
                      S.of(context).settingsAccentCustomColour,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    subtitle: Text(
                      S.of(context).settingsAccentCustomSubtitle,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: palette.textMuted,
                          ),
                    ),
                    trailing: Icon(Icons.chevron_right_rounded, color: accent),
                    onTap: () => _openCustomColourDialog(currentArgb),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCustomColourDialog(int? initialArgb) async {
    final picked = await showDialog<Color?>(
      context: context,
      builder: (_) => _CustomColourDialog(
        initialColor: initialArgb != null
            ? Color(initialArgb)
            : accentPresetColors.first,
      ),
    );
    if (picked != null) {
      await _selectColor(picked);
    }
  }
}

/// Small helper namespace for the soft rounded leading icon chip shared by
/// the Material You and custom-colour rows, matching the chips on the Profile
/// and Settings screens.
abstract final class _SwatchTile {
  static Widget iconChip(IconData icon, Color color) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: Dimens.borderRadiusS,
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class _CustomColourDialog extends StatefulWidget {
  final Color initialColor;

  const _CustomColourDialog({required this.initialColor});

  @override
  State<_CustomColourDialog> createState() => _CustomColourDialogState();
}

class _CustomColourDialogState extends State<_CustomColourDialog> {
  late double _hue;
  late TextEditingController _hexController;
  String? _hexError;

  @override
  void initState() {
    final hsl = HSLColor.fromColor(widget.initialColor);
    _hue = hsl.hue;
    _hexController = TextEditingController(text: _toHex(widget.initialColor));
    super.initState();
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  String _toHex(Color color) {
    // Render as RRGGBB (no alpha) — that's what people type and recognise.
    final argb = color.toARGB32();
    final rgb = argb & 0xFFFFFF;
    return rgb.toRadixString(16).padLeft(6, '0').toUpperCase();
  }

  Color get _currentColor =>
      HSLColor.fromAHSL(1, _hue, 0.7, 0.5).toColor();

  void _onHueChanged(double value) {
    setState(() {
      _hue = value;
      _hexError = null;
      _hexController.text = _toHex(_currentColor);
    });
  }

  void _onHexSubmitted(String raw) {
    final cleaned = raw.trim().replaceAll('#', '').toUpperCase();
    if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(cleaned)) {
      setState(() => _hexError = S.of(context).settingsAccentHexInvalid);
      return;
    }
    final value = int.parse(cleaned, radix: 16) | 0xFF000000;
    final color = Color(value);
    setState(() {
      _hue = HSLColor.fromColor(color).hue;
      _hexError = null;
      _hexController.text = cleaned;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Show whatever the hex field would resolve to: typed hex (if valid)
    // wins over the slider, so the preview always matches what the app would
    // show after confirming. The original green has its own dark-mode shade.
    final previewColor = resolveAccentColor(
      _chosenColor().toARGB32(),
      Theme.of(context).brightness,
    );
    return AlertDialog(
      title: Text(S.of(context).settingsAccentCustomColour),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: previewColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            identifier: 'accent-custom-slider',
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 16,
                thumbColor: previewColor,
                overlayColor: previewColor.withValues(alpha: 0.2),
                trackShape: const _HueGradientTrackShape(_hueTrackColors),
              ),
              child: Slider(
                value: _hue,
                min: 0,
                max: 360,
                onChanged: _onHueChanged,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            identifier: 'accent-custom-hex-field',
            child: TextField(
              controller: _hexController,
              maxLength: 7,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[#0-9A-Fa-f]')),
              ],
              decoration: InputDecoration(
                prefixText: '#',
                labelText: S.of(context).settingsAccentHexLabel,
                hintText: 'FF5733',
                errorText: _hexError,
                counterText: '',
              ),
              onSubmitted: _onHexSubmitted,
              onChanged: (_) => setState(() => _hexError = null),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogCancelLabel),
        ),
        FilledButton(
          onPressed: _onConfirm,
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
  }

  Color _chosenColor() {
    final raw = _hexController.text.trim().replaceAll('#', '').toUpperCase();
    if (RegExp(r'^[0-9A-F]{6}$').hasMatch(raw)) {
      return Color(int.parse(raw, radix: 16) | 0xFF000000);
    }
    return HSLColor.fromAHSL(1, _hue, 0.7, 0.5).toColor();
  }

  void _onConfirm() {
    final raw = _hexController.text.trim().replaceAll('#', '').toUpperCase();
    if (raw.isNotEmpty && !RegExp(r'^[0-9A-F]{6}$').hasMatch(raw)) {
      setState(() => _hexError = S.of(context).settingsAccentHexInvalid);
      return;
    }
    final color = _chosenColor();
    Navigator.of(context).pop(color);
  }
}

const List<Color> _hueTrackColors = <Color>[
  Color(0xFFFF0000),
  Color(0xFFFFFF00),
  Color(0xFF00FF00),
  Color(0xFF00FFFF),
  Color(0xFF0000FF),
  Color(0xFFFF00FF),
  Color(0xFFFF0000),
];

class _HueGradientTrackShape extends RoundedRectSliderTrackShape {
  final List<Color> colors;
  const _HueGradientTrackShape(this.colors);

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final paint = Paint()
      ..shader = LinearGradient(colors: colors).createShader(trackRect);
    final rrect = RRect.fromRectAndRadius(
      trackRect,
      Radius.circular(trackRect.height / 2),
    );
    context.canvas.drawRRect(rrect, paint);
  }
}
