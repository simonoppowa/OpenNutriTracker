import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';

/// For tests that open Home but are not about the health store: nothing waits
/// to be sent.
class NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<void> writePending() async {}
}
