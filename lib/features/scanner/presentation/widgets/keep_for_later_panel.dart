import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Offers to put the scanned barcode on the "look up later" list, with an
/// optional amount (#1692).
class KeepForLaterPanel extends StatefulWidget {
  final String hint;

  /// Owned by the screen, so an amount typed while the lookup still ran is
  /// there when it fails and this panel is built anew.
  final TextEditingController amountController;

  /// Whether the amount is typed in ounces instead of g/ml.
  final bool usesImperialUnits;
  final Future<void> Function(double? amount, bool amountInOunces) onKeep;

  const KeepForLaterPanel({
    super.key,
    required this.hint,
    required this.amountController,
    required this.usesImperialUnits,
    required this.onKeep,
  });

  @override
  State<KeepForLaterPanel> createState() => _KeepForLaterPanelState();
}

class _KeepForLaterPanelState extends State<KeepForLaterPanel> {
  /// The most the detail screen logs at once (#210).
  static const _maxAmount = 10000;

  bool _isInvalid = false;

  void _onKeepPressed() {
    final text = widget.amountController.text.trim();
    final amount = text.toLenientDoubleOrNull();
    // Written so that NaN, which compares false with everything, is refused.
    final isValid =
        text.isEmpty || (amount != null && amount > 0 && amount <= _maxAmount);
    setState(() => _isInvalid = !isValid);
    if (isValid) widget.onKeep(amount, widget.usesImperialUnits);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    return Padding(
      padding: const EdgeInsets.all(Dimens.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.hint, textAlign: TextAlign.center),
          const SizedBox(height: Dimens.spacing16),
          Semantics(
            identifier: 'scanner-keep-amount',
            child: TextField(
              controller: widget.amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: CustomTextInputFormatter.doubleOnly(),
              decoration: InputDecoration(
                labelText: l10n.keepForLaterAmountLabel,
                suffixText: widget.usesImperialUnits
                    ? l10n.ozUnit
                    : l10n.gramMilliliterUnit,
                errorText: _isInvalid ? l10n.keepForLaterAmountInvalid : null,
                errorMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          Semantics(
            identifier: 'scanner-keep-for-later',
            child: FilledButton.tonalIcon(
              onPressed: _onKeepPressed,
              icon: const Icon(Icons.schedule_rounded),
              label: Text(l10n.keepForLaterButton),
            ),
          ),
        ],
      ),
    );
  }
}
