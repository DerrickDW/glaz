import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// Consumable tip tiers configured in Google Play Console.
/// Google Play Billing does not support arbitrary user-entered amounts, so
/// offering 3-4 fixed consumable tiers (re-purchasable as often as desired)
/// is the standard Play-compliant tip jar pattern. Only tiers active in Play
/// Console are shown.
const tipProductIds = ['tip_small', 'tip_medium', 'tip_large', 'tip_xl'];

/// A single tip option returned by the store.
class TipOption {
  const TipOption({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.rawPrice,
    this.details,
  });

  final String id;
  final String title;
  final String description;
  final String price;
  final double rawPrice;

  /// Underlying store product details, passed back to [TipStore.buy].
  final ProductDetails? details;
}

enum TipPurchaseOutcome { pending, purchased, canceled, error }

/// Normalized purchase update emitted by [TipStore.updates].
class TipPurchaseUpdate {
  const TipPurchaseUpdate(
    this.outcome, {
    this.error,
    this.pendingComplete = false,
    this.raw,
  });

  final TipPurchaseOutcome outcome;
  final String? error;
  final bool pendingComplete;
  final PurchaseDetails? raw;
}

/// Abstract billing backend so [TipService] is unit-testable without Play
/// Services.
abstract class TipStore {
  Stream<List<TipPurchaseUpdate>> get updates;
  Future<bool> isAvailable();
  Future<List<TipOption>> query(Set<String> ids);
  Future<bool> buy(TipOption option);
  Future<void> complete(TipPurchaseUpdate update);
}

/// Google Play Billing / StoreKit backend via `in_app_purchase`.
class PlayTipStore implements TipStore {
  PlayTipStore([InAppPurchase? iap]) : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;

  @override
  Stream<List<TipPurchaseUpdate>> get updates => _iap.purchaseStream.map(
    (list) => [
      for (final p in list)
        TipPurchaseUpdate(
          switch (p.status) {
            PurchaseStatus.pending => TipPurchaseOutcome.pending,
            PurchaseStatus.purchased ||
            PurchaseStatus.restored => TipPurchaseOutcome.purchased,
            PurchaseStatus.canceled => TipPurchaseOutcome.canceled,
            PurchaseStatus.error => TipPurchaseOutcome.error,
          },
          error: p.error?.message,
          pendingComplete: p.pendingCompletePurchase,
          raw: p,
        ),
    ],
  );

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<List<TipOption>> query(Set<String> ids) async {
    final res = await _iap.queryProductDetails(ids);
    return [
      for (final p in res.productDetails)
        TipOption(
          id: p.id,
          title: _cleanTitle(p.title),
          description: p.description,
          price: p.price,
          rawPrice: p.rawPrice,
          details: p,
        ),
    ];
  }

  /// Play Store appends " (App Name)" to product titles; strip it for a clean
  /// tip-jar label.
  static String _cleanTitle(String raw) =>
      raw.replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();

  @visibleForTesting
  static String cleanTitleForTest(String raw) => _cleanTitle(raw);

  @override
  Future<bool> buy(TipOption option) async {
    final details = option.details;
    if (details == null) return false;
    return _iap.buyConsumable(
      purchaseParam: PurchaseParam(productDetails: details),
      autoConsume: true,
    );
  }

  @override
  Future<void> complete(TipPurchaseUpdate update) async {
    final raw = update.raw;
    if (raw != null) await _iap.completePurchase(raw);
  }
}

/// Optional voluntary tip jar backed by Google Play Billing. Collects zero
/// user data and unlocks no features — monkey-glaz is 100% free.
class TipService extends ChangeNotifier {
  TipService({TipStore? store, Set<String>? productIds})
    : _store = store ?? PlayTipStore(),
      _ids = productIds ?? tipProductIds.toSet();

  final TipStore _store;
  final Set<String> _ids;

  StreamSubscription<List<TipPurchaseUpdate>>? _sub;
  bool loading = false;
  bool available = false;
  bool busy = false;
  bool thankYou = false;
  String? error;
  List<TipOption> options = const [];

  /// Whether this platform supports Play Billing / StoreKit tips.
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Queries the store for active tip tiers and listens for purchase updates.
  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      available = await _store.isAvailable();
      if (!available) {
        options = const [];
        return;
      }
      _sub ??= _store.updates.listen(
        _onUpdates,
        onError: (Object e) {
          busy = false;
          error = '$e';
          notifyListeners();
        },
      );
      final found = await _store.query(_ids);
      found.sort((a, b) => a.rawPrice.compareTo(b.rawPrice));
      options = found;
    } catch (e) {
      available = false;
      options = const [];
      error = '$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Launches the Google Play Billing sheet for [option].
  Future<void> tip(TipOption option) async {
    if (busy) return;
    busy = true;
    error = null;
    thankYou = false;
    notifyListeners();
    try {
      final started = await _store.buy(option);
      if (!started) {
        busy = false;
        error = 'Could not start purchase';
        notifyListeners();
      }
    } catch (e) {
      busy = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> _onUpdates(List<TipPurchaseUpdate> updates) async {
    for (final u in updates) {
      switch (u.outcome) {
        case TipPurchaseOutcome.pending:
          busy = true;
        case TipPurchaseOutcome.purchased:
          if (u.pendingComplete) {
            try {
              await _store.complete(u);
            } catch (_) {}
          }
          busy = false;
          thankYou = true;
          error = null;
        case TipPurchaseOutcome.canceled:
          busy = false;
        case TipPurchaseOutcome.error:
          if (u.pendingComplete) {
            try {
              await _store.complete(u);
            } catch (_) {}
          }
          busy = false;
          error = u.error ?? 'Purchase failed';
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
