import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/off_const.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/core/utils/safe_url_launcher.dart';
import 'package:url_launcher/url_launcher.dart';

/// Settings → Food databases: lets the user pick which food databases the
/// search screens draw from. State is persisted on
/// [ConfigEntity.foodSourceToggles]; a source not present in the map
/// defaults to enabled, so users who never visit this screen search every
/// database. Open Food Facts powers the product and barcode search; it has
/// its own entry in the same map (#946), so it too is on until switched off.
class FoodSourcesScreen extends StatefulWidget {
  const FoodSourcesScreen({super.key});

  @override
  State<FoodSourcesScreen> createState() => _FoodSourcesScreenState();
}

class _FoodSourcesScreenState extends State<FoodSourcesScreen> {
  Map<String, bool> _toggles = <String, bool>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadToggles();
  }

  Future<void> _loadToggles() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() {
      _toggles = Map<String, bool>.from(config.foodSourceToggles);
      _loading = false;
    });
  }

  Future<void> _toggle(String sourceCode, bool enabled) async {
    setState(() => _toggles[sourceCode] = enabled);
    await locator<AddConfigUsecase>().setConfigFoodSourceToggles(_toggles);
  }

  /// Opens the database's public website in the in-app browser (Custom
  /// Tabs / SFSafariViewController) so the user stays inside the app.
  Future<void> _openSourceInfo(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    final errorText = S.of(context).errorOpeningBrowser;
    if (await tryLaunchExternalUrl(url, mode: LaunchMode.inAppBrowserView)) {
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(errorText)));
  }

  Widget _switch(
    String sourceCode, {
    required String infoUrl,
    required String name,
    String? subtitle,
  }) => _FoodSourceRow(
    switchIdentifier:
        'food-sources-switch-${sourceCode.replaceAll('_', '-')}',
    name: name,
    subtitle: subtitle,
    onInfo: () => _openSourceInfo(infoUrl),
    value: _toggles[sourceCode] ?? true,
    onChanged: (value) => _toggle(sourceCode, value),
  );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsFoodSourcesLabel)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16.0, vertical: 8.0),
                  child: Text(
                    s.foodSourcesIntroText,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                _switch(
                  OFFConst.offSourceCode,
                  infoUrl: OFFConst.offWebsiteUrl,
                  name: OFFConst.offSourceName,
                  subtitle: s.foodSourcesOffSubtitle,
                ),
                for (final sourceCode in SPConst.settingsSelectableFoodSources)
                  _switch(
                    sourceCode,
                    infoUrl: SPConst.foodSourceWebsites[sourceCode]!,
                    name:
                        SPConst.foodSourceDisplayNames[sourceCode] ??
                        sourceCode,
                  ),
              ],
            ),
    );
  }
}

/// A database with its switch and a button that opens its website.
///
/// [SwitchListTile] merges all it contains into one element for screen
/// readers, which left a button in its `secondary` slot out of their reach.
/// So the slot only keeps the space, and the button lies on top of it.
class _FoodSourceRow extends StatelessWidget {
  final String switchIdentifier;
  final String name;
  final String? subtitle;
  final VoidCallback onInfo;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _FoodSourceRow({
    required this.switchIdentifier,
    required this.name,
    required this.onInfo,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Stack(
      children: [
        Semantics(
          identifier: switchIdentifier,
          child: SwitchListTile(
            secondary: const SizedBox.square(
              dimension: kMinInteractiveDimension,
            ),
            title: Text(name),
            subtitle: subtitle == null ? null : Text(subtitle),
            value: value,
            onChanged: onChanged,
          ),
        ),
        Positioned.fill(
          // The same insets as inside the tile, also next to a display cutout.
          child: SafeArea(
            top: false,
            bottom: false,
            minimum: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                identifier: 'food-sources-info',
                child: IconButton(
                  // The text has a line break for the food page's button.
                  tooltip: S
                      .of(context)
                      .additionalInfoLabelSource(name)
                      .replaceAll('\n', ' '),
                  icon: const Icon(Icons.info_outline_rounded),
                  onPressed: onInfo,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
