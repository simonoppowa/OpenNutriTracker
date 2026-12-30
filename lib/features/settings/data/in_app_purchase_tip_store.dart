import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:opennutritracker/features/settings/data/tip_store.dart';

/// [TipStore] on the `in_app_purchase` plugin: StoreKit 2 on iOS, Play
/// Billing on Android.
class InAppPurchaseTipStore implements TipStore {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream.map(
    (purchases) => [for (final purchase in purchases) withPlayState(purchase)],
  );

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) =>
      _iap.queryProductDetails(ids);

  /// On Android the tip jar consumes every tip itself (see [consume]), so the
  /// plugin's own auto-consume is off there: it only remembers purchases
  /// started in the current process, and one consume path for all tips is
  /// simpler than two that overlap. StoreKit requires `autoConsume: true`.
  @override
  Future<bool> buyConsumable(ProductDetails product) => _iap.buyConsumable(
    purchaseParam: PurchaseParam(productDetails: product),
    autoConsume: !needsConsume,
  );

  @override
  Future<void> completePurchase(PurchaseDetails purchase) =>
      _iap.completePurchase(purchase);

  @override
  Future<void> restorePurchases() => _iap.restorePurchases();

  @override
  bool get needsConsume => Platform.isAndroid;

  @override
  Future<bool> consume(PurchaseDetails purchase) async {
    final result = await _iap
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
        .consumePurchase(purchase);
    return result.responseCode == BillingResponse.ok;
  }
}

/// The Android plugin marks everything `restorePurchases` returns as
/// restored, including a purchase whose payment is still pending (a cash
/// payment, say). That one cannot be consumed yet, so it is reported as
/// pending instead; it arrives again as purchased once the payment clears.
@visibleForTesting
PurchaseDetails withPlayState(PurchaseDetails purchase) {
  if (purchase is GooglePlayPurchaseDetails &&
      purchase.status == PurchaseStatus.restored &&
      purchase.billingClientPurchase.purchaseState !=
          PurchaseStateWrapper.purchased) {
    purchase.status = PurchaseStatus.pending;
  }
  return purchase;
}
