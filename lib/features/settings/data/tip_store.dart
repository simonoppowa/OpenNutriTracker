import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

/// The store calls the tip jar makes, behind one seam so the plugin never
/// loads under `flutter test` and the purchase handling can be tested with a
/// fake.
///
/// Typed on the plugin's platform interface, which is Dart only, so that a
/// build without a store can leave the plugins themselves out: they stay in
/// `in_app_purchase_tip_store.dart`, and `NoTipStore` takes its place.
abstract class TipStore {
  /// Every purchase update, including ones left unfinished by an earlier run
  /// of the app.
  Stream<List<PurchaseDetails>> get purchaseStream;

  /// Whether this device can reach the platform store at all.
  Future<bool> isAvailable();

  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids);

  /// Opens the store's purchase sheet. The outcome arrives on
  /// [purchaseStream].
  Future<bool> buyConsumable(ProductDetails product);

  Future<void> completePurchase(PurchaseDetails purchase);

  /// Re-delivers owned purchases on [purchaseStream] as
  /// [PurchaseStatus.restored]. On Android that is every tip not yet
  /// consumed.
  Future<void> restorePurchases();

  /// Whether purchases have to be consumed by the app (Google Play) before
  /// the same tip can be bought again.
  bool get needsConsume;

  /// Consumes [purchase] on Google Play, and reports whether Play confirmed
  /// it. Never called where [needsConsume] is false.
  Future<bool> consume(PurchaseDetails purchase);
}
