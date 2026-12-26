import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Opens the "look up later" list (#1692). Takes no space while that list is
/// empty, and looks nothing up itself.
class KeptBarcodesHomeTile extends StatefulWidget {
  const KeptBarcodesHomeTile({super.key});

  @override
  State<KeptBarcodesHomeTile> createState() => _KeptBarcodesHomeTileState();
}

class _KeptBarcodesHomeTileState extends State<KeptBarcodesHomeTile> {
  final _repository = locator<KeptBarcodeRepository>();
  late final StreamSubscription<void> _changes;

  // Held rather than read in build: a rebuild can fall into a profile
  // switch, while the box is closed.
  late int _count;

  @override
  void initState() {
    super.initState();
    _count = _repository.getAll().length;
    _changes = _repository.watch().listen(
      (_) => setState(() => _count = _repository.getAll().length),
    );
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        0,
      ),
      child: Semantics(
        identifier: 'home-kept-barcodes',
        container: true,
        child: AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: Dimens.spacing16,
            vertical: Dimens.spacing12,
          ),
          onTap: () => Navigator.of(
            context,
          ).pushNamed(NavigationOptions.keptBarcodesRoute),
          child: Row(
            children: [
              const Icon(Icons.schedule_rounded),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                child: Text(
                  S.of(context).keptBarcodesHomeLabel(_count),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
