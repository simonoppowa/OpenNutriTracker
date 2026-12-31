part of 'kept_barcodes_bloc.dart';

enum KeptLookUpStatus {
  /// Not asked yet, or asked without getting an answer.
  waiting,
  lookingUp,
  found,
  notFound,

  /// This product's record could not be read. The others are not affected.
  failed,
}

class KeptLookUp extends Equatable {
  final KeptLookUpStatus status;

  /// Set when [status] is [KeptLookUpStatus.found].
  final MealEntity? meal;

  const KeptLookUp(this.status, [this.meal]);

  static const waiting = KeptLookUp(KeptLookUpStatus.waiting);

  @override
  List<Object?> get props => [status, meal];
}

/// Why a run stopped before the end of the list.
enum KeptLookUpProblem { offline, server }

class KeptBarcodesState extends Equatable {
  final bool isLoaded;
  final List<KeptBarcodeEntity> barcodes;

  /// By barcode, so two rows with the same code share one lookup.
  final Map<String, KeptLookUp> lookUps;
  final KeptLookUpProblem? problem;

  /// The run is waiting for Open Food Facts' request limit.
  final bool isPaced;
  final bool usesImperialUnits;
  final int dayStartOffsetMinutes;

  const KeptBarcodesState({
    this.isLoaded = false,
    this.barcodes = const [],
    this.lookUps = const {},
    this.problem,
    this.isPaced = false,
    this.usesImperialUnits = false,
    this.dayStartOffsetMinutes = 0,
  });

  KeptLookUp lookUpOf(KeptBarcodeEntity barcode) =>
      lookUps[barcode.barcode] ?? KeptLookUp.waiting;

  KeptBarcodesState copyWith({
    bool? isLoaded,
    List<KeptBarcodeEntity>? barcodes,
    Map<String, KeptLookUp>? lookUps,
    KeptLookUpProblem? Function()? problem,
    bool? isPaced,
    bool? usesImperialUnits,
    int? dayStartOffsetMinutes,
  }) => KeptBarcodesState(
    isLoaded: isLoaded ?? this.isLoaded,
    barcodes: barcodes ?? this.barcodes,
    lookUps: lookUps ?? this.lookUps,
    problem: problem == null ? this.problem : problem(),
    isPaced: isPaced ?? this.isPaced,
    usesImperialUnits: usesImperialUnits ?? this.usesImperialUnits,
    dayStartOffsetMinutes: dayStartOffsetMinutes ?? this.dayStartOffsetMinutes,
  );

  @override
  List<Object?> get props => [
    isLoaded,
    barcodes,
    lookUps,
    problem,
    isPaced,
    usesImperialUnits,
    dayStartOffsetMinutes,
  ];
}
