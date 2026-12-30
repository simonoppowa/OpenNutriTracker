import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// A ruler that is dragged sideways to pick a number, with a fixed marker in
/// the middle.
///
/// The ruler shows [divisions] equal steps from [minValue] to [maxValue],
/// labelled with one decimal, and opens on the middle one. Nothing is reported
/// or highlighted until it is moved. From then on [onChanged] gets the value
/// under the marker, rounded to one decimal, each time another step reaches it.
/// The ruler rests wherever it is let go; it does not snap to a step.
///
/// To a screen reader it is a slider: one element with [label], [value] and
/// [suffix], raised and lowered by one step.
class HorizontalPicker extends StatefulWidget {
  /// What is picked, for screen readers. The ruler does not show it.
  final String label;

  /// The value the caller holds and would save, for screen readers only. The
  /// ruler does not move to it.
  final double value;
  final double height;

  /// The limits are read once, when the picker is first built. The dialogs
  /// compute them around the selected value, so following later changes would
  /// move the ruler away under the finger.
  final double minValue;
  final double maxValue;
  final int divisions;
  final String suffix;
  final ValueChanged<double> onChanged;

  const HorizontalPicker({
    super.key,
    required this.label,
    required this.value,
    required this.height,
    required this.minValue,
    required this.maxValue,
    required this.divisions,
    required this.suffix,
    required this.onChanged,
  }) : assert(minValue < maxValue),
       assert(divisions > 0);

  @override
  State<HorizontalPicker> createState() => _HorizontalPickerState();
}

class _HorizontalPickerState extends State<HorizontalPicker> {
  static const _stepWidth = 60.0;

  late final double _minValue;
  late final double _step;
  late final int _stepCount;
  late final FixedExtentScrollController _controller;

  int? _selected;

  @override
  void initState() {
    super.initState();
    _minValue = widget.minValue;
    _step = (widget.maxValue - widget.minValue) / widget.divisions;
    _stepCount = widget.divisions + 1;
    _controller = FixedExtentScrollController(initialItem: _stepCount ~/ 2);
  }

  double _toTenths(double value) => (value * 10).round() / 10;

  double _valueAt(int index) => _toTenths(_minValue + _step * index);

  // Runs for every step that passes the marker, also during a fling.
  void _select(int index) {
    setState(() => _selected = index);
    widget.onChanged(_valueAt(index));
  }

  /// The steps next to the marker, null at an end. Until the ruler is moved
  /// they are those next to [HorizontalPicker.value], which need not be under
  /// the marker.
  ({int? lower, int? higher}) get _neighbours {
    if (_selected case final selected?) {
      return (
        lower: selected > 0 ? selected - 1 : null,
        higher: selected < _stepCount - 1 ? selected + 1 : null,
      );
    }
    final held = _toTenths(widget.value);
    int? lower;
    for (var i = 0; i < _stepCount; i++) {
      final value = _valueAt(i);
      if (value > held) return (lower: lower, higher: i);
      if (value < held) lower = i;
    }
    return (lower: lower, higher: null);
  }

  void _moveTo(int index) {
    // The wheel does not report the step it is already on.
    if (index == _controller.selectedItem) {
      _select(index);
    } else {
      _controller.jumpToItem(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (:lower, :higher) = _neighbours;
    final number = NumberFormat(
      '0.#',
      Localizations.localeOf(context).toString(),
    );
    String spoken(double value) =>
        '${number.format(_toTenths(value))} ${widget.suffix}';

    // Not a container: it is one element with the caller's identifier.
    return Semantics(
      slider: true,
      label: widget.label,
      value: spoken(widget.value),
      increasedValue: higher == null ? null : spoken(_valueAt(higher)),
      decreasedValue: lower == null ? null : spoken(_valueAt(lower)),
      onIncrease: higher == null ? null : () => _moveTo(higher),
      onDecrease: lower == null ? null : () => _moveTo(lower),
      child: ExcludeSemantics(child: _buildRuler()),
    );
  }

  Widget _buildRuler() {
    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(8),
      alignment: Alignment.center,
      child: Stack(
        children: [
          // The wheel only scrolls vertically, so it is turned on its side
          // and each label is turned back.
          RotatedBox(
            quarterTurns: 3,
            child: ListWheelScrollView.useDelegate(
              controller: _controller,
              itemExtent: _stepWidth,
              onSelectedItemChanged: _select,
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: _stepCount,
                builder: (context, index) => FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 1,
                    ),
                    child: RotatedBox(
                      quarterTurns: 1,
                      child: _StepLabel(
                        value: _valueAt(index),
                        suffix: widget.suffix,
                        selected: index == _selected,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // A bar above and below the chosen value rather than a line
          // through it.
          const Positioned.fill(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _Marker(key: ValueKey('ruler-marker-top')),
                _Marker(key: ValueKey('ruler-marker-bottom')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Half of the fixed marker. In the text colour, not the accent: several accent
/// presets are too faint for a shape this thin.
class _Marker extends StatelessWidget {
  const _Marker({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3,
      height: 12,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
    );
  }
}

/// One value on the ruler, with a tick above and below. The decimal is smaller
/// than the whole number and left out when it is 0.
class _StepLabel extends StatelessWidget {
  final double value;
  final String suffix;
  final bool selected;

  const _StepLabel({
    required this.value,
    required this.suffix,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    final fontSize = selected ? 15.0 : 14.0;
    final [whole, decimal] = value.toStringAsFixed(1).split('.');
    final isWhole = decimal == '0';
    final tick = Text('|', style: TextStyle(fontSize: 8, color: color));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        tick,
        const SizedBox(height: 5),
        // RichText, not Text: the label is fitted into the width of a step,
        // so it takes neither the system text size nor the dialog's style.
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: whole,
                style: TextStyle(
                  fontSize: fontSize,
                  color: color,
                  fontWeight: isWhole ? FontWeight.w800 : FontWeight.w400,
                ),
              ),
              if (!isWhole)
                TextSpan(
                  text: '.$decimal',
                  style: TextStyle(fontSize: fontSize - 3, color: color),
                ),
              TextSpan(
                text: suffix,
                style: TextStyle(fontSize: fontSize, color: color),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        tick,
      ],
    );
  }
}
