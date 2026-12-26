import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';
import 'package:opennutritracker/features/settings/data/tip_store.dart';

/// [TipStore] for a build without a store: it is never available, so the
/// Support page says that tips could not load and where they work.
///
/// No build in this repository uses it. It is here for F-Droid, which cannot
/// ship Play Billing; `docs/fdroid-submission-feasibility.md` has the swap.
class NoTipStore implements TipStore {
  @override
  Stream<List<PurchaseDetails>> get purchaseStream => const Stream.empty();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async =>
      ProductDetailsResponse(
        productDetails: const [],
        notFoundIDs: ids.toList(),
      );

  @override
  Future<bool> buyConsumable(ProductDetails product) async => false;

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {}

  @override
  Future<void> restorePurchases() async {}

  @override
  bool get needsConsume => false;

  @override
  Future<bool> consume(PurchaseDetails purchase) async => false;
}
