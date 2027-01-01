import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';

/// For screens that start an export: it has nothing to write, and counts how
/// often it was asked to.
class NoHealthExport extends Fake implements ExportDiaryToHealthUsecase {
  int calls = 0;

  @override
  Future<int> exportIfDue() async {
    calls++;
    return 0;
  }
}
