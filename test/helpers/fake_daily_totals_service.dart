import 'package:flutter/foundation.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_state.dart';

/// Turned off, which is all the Settings list reads of it.
class FakeDailyTotalsService extends ChangeNotifier
    implements DailyTotalsService {
  @override
  DailyTotalsState get state => const DailyTotalsState();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
