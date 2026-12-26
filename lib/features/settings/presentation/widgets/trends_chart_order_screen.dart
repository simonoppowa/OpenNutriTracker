import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A small sub-screen inside Settings that lets the user put the charts on
/// the Trends page in their own order (#531). Every row has a button to move
/// it up and one to move it down, so it needs no dragging. A move is saved
/// at once.
class TrendsChartOrderScreen extends StatefulWidget {
  const TrendsChartOrderScreen({super.key});

  @override
  State<TrendsChartOrderScreen> createState() => _TrendsChartOrderScreenState();
}

class _TrendsChartOrderScreenState extends State<TrendsChartOrderScreen> {
  /// Null until the saved order has been read.
  List<TrendsChart>? _order;

  @override
  void initState() {
    super.initState();
    _loadOrder();
  }

  Future<void> _loadOrder() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() => _order = config.trendsChartOrder);
  }

  Future<void> _move(TrendsChart chart, int offset) async {
    final order = List.of(_order!);
    final index = order.indexOf(chart) + offset;
    // A second tap can land before the button at the end is disabled.
    if (index < 0 || index >= order.length) return;
    order
      ..remove(chart)
      ..insert(index, chart);
    setState(() => _order = order);
    // The row moves away under the finger; say where it went.
    SemanticsService.sendAnnouncement(
      View.of(context),
      _positionLabel(chart, index),
      Directionality.of(context),
    );
    await locator<AddConfigUsecase>().setConfigTrendsChartOrder(order);
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
  }

  /// The heading each chart has on the Trends page.
  String _labelFor(TrendsChart chart) => switch (chart) {
    TrendsChart.calories => S.of(context).trendsCaloriesLabel,
    TrendsChart.macros => S.of(context).trendsDailyAverageLabel,
    TrendsChart.water => S.of(context).trendsWaterLabel,
    TrendsChart.weight => S.of(context).weightHistoryWeightLabel,
  };

  String _positionLabel(TrendsChart chart, int index) => S
      .of(context)
      .trendsChartOrderPosition(
        _labelFor(chart),
        index + 1,
        TrendsChart.values.length,
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final order = _order;
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsTrendsChartOrderLabel)),
      body: order == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                  child: Text(
                    s.settingsTrendsChartOrderHelp,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                for (final (index, chart) in order.indexed)
                  ListTile(
                    // Keeps a screen reader on the row it just moved.
                    key: ValueKey(chart),
                    title: Text(
                      _labelFor(chart),
                      semanticsLabel: _positionLabel(chart, index),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          identifier: 'trends-chart-order-${chart.name}-up',
                          child: IconButton(
                            tooltip: s.trendsChartOrderMoveUp(_labelFor(chart)),
                            icon: const Icon(Icons.arrow_upward_rounded),
                            onPressed: index == 0
                                ? null
                                : () => _move(chart, -1),
                          ),
                        ),
                        Semantics(
                          identifier: 'trends-chart-order-${chart.name}-down',
                          child: IconButton(
                            tooltip: s.trendsChartOrderMoveDown(
                              _labelFor(chart),
                            ),
                            icon: const Icon(Icons.arrow_downward_rounded),
                            onPressed: index == order.length - 1
                                ? null
                                : () => _move(chart, 1),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
