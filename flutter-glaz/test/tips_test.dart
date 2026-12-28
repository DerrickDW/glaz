import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:glaz/services/tips.dart';

class FakeTipStore implements TipStore {
  FakeTipStore({this.storeAvailable = true, this.products = const []});

  bool storeAvailable;
  List<TipOption> products;
  bool buyResult = true;
  final bought = <String>[];
  int completed = 0;
  final controller = StreamController<List<TipPurchaseUpdate>>.broadcast();

  @override
  Stream<List<TipPurchaseUpdate>> get updates => controller.stream;

  @override
  Future<bool> isAvailable() async => storeAvailable;

  @override
  Future<List<TipOption>> query(Set<String> ids) async =>
      products.where((p) => ids.contains(p.id)).toList();

  @override
  Future<bool> buy(TipOption option) async {
    bought.add(option.id);
    return buyResult;
  }

  @override
  Future<void> complete(TipPurchaseUpdate update) async {
    completed++;
  }
}

void main() {
  test('unavailable store leaves options empty without error', () async {
    final store = FakeTipStore(storeAvailable: false);
    final tips = TipService(store: store);
    await tips.load();
    expect(tips.available, isFalse);
    expect(tips.options, isEmpty);
    expect(tips.error, isNull);
    tips.dispose();
  });

  test('loads active tip tiers sorted by raw price', () async {
    final store = FakeTipStore(
      products: const [
        TipOption(
          id: 'tip_large',
          title: 'Big tip',
          description: '',
          price: r'$10.00',
          rawPrice: 10,
        ),
        TipOption(
          id: 'tip_small',
          title: 'Small tip',
          description: '',
          price: r'$2.00',
          rawPrice: 2,
        ),
        TipOption(
          id: 'tip_medium',
          title: 'Coffee tip',
          description: '',
          price: r'$5.00',
          rawPrice: 5,
        ),
      ],
    );
    final tips = TipService(store: store);
    await tips.load();
    expect(tips.available, isTrue);
    expect(tips.options.map((o) => o.id), [
      'tip_small',
      'tip_medium',
      'tip_large',
    ]);
    tips.dispose();
  });

  test('completes consumable purchase and sets thankYou', () async {
    const coffee = TipOption(
      id: 'tip_medium',
      title: 'Coffee tip',
      description: '',
      price: r'$5.00',
      rawPrice: 5,
    );
    final store = FakeTipStore(products: const [coffee]);
    final tips = TipService(store: store);
    await tips.load();
    await tips.tip(coffee);
    expect(store.bought, ['tip_medium']);
    expect(tips.busy, isTrue);

    store.controller.add(const [
      TipPurchaseUpdate(TipPurchaseOutcome.purchased, pendingComplete: true),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(store.completed, 1);
    expect(tips.busy, isFalse);
    expect(tips.thankYou, isTrue);
    expect(tips.error, isNull);
    tips.dispose();
  });

  test('handles canceled and errored purchases cleanly', () async {
    const small = TipOption(
      id: 'tip_small',
      title: 'Small tip',
      description: '',
      price: r'$2.00',
      rawPrice: 2,
    );
    final store = FakeTipStore(products: const [small]);
    final tips = TipService(store: store);
    await tips.load();

    await tips.tip(small);
    store.controller.add(const [TipPurchaseUpdate(TipPurchaseOutcome.canceled)]);
    await Future<void>.delayed(Duration.zero);
    expect(tips.busy, isFalse);
    expect(tips.thankYou, isFalse);
    expect(tips.error, isNull);

    await tips.tip(small);
    store.controller.add(const [
      TipPurchaseUpdate(TipPurchaseOutcome.error, error: 'billing unavailable'),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(tips.busy, isFalse);
    expect(tips.error, 'billing unavailable');
    tips.dispose();
  });

  test('PlayTipStore strips app name suffix from Play titles', () {
    expect(PlayTipStore.cleanTitleForTest('Coffee tip (monkey-glaz)'), 'Coffee tip');
  });
}
