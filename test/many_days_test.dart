import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cafe_pos/api/local_db.dart';
import 'package:cafe_pos/models.dart';
import 'package:cafe_pos/store.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Days of random work, always the same for one seed. What is on screen must
/// match what a fresh start reads back, and the money must add up.
void main() {
  setUpAll(sqfliteFfiInit);

  for (final seed in [1, 2, 3, 4, 5, 6]) {
    test('many days of random work add up, seed $seed', () async {
      final folder = Directory.systemTemp.createTempSync('cafe_test');
      final random = Random(seed);
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];
      var file = 0;
      late LocalDb db;

      Future<CafeStore> open() async {
        db = LocalDb(starter: () => CafeStore().data, factory: databaseFactoryFfi, path: '${folder.path}/cafe$file.db');
        final s = CafeStore(api: db);
        while (s.loading) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        expect(s.loadError, isNull);
        return s;
      }

      Future<void> saved(CafeStore s) async {
        while (s.outbox!.waiting.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        expect(s.outbox!.refused.map((r) => '${r.$1.label}: ${r.$2}'), isEmpty);
        expect(s.unsaved, 0);
      }

      /// Sorted, since a list on screen may be in another order than the saved one.
      Map<String, dynamic> plain(CafeStore s) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final j = s.data.toJson();
        // One of an earlier day is not loaded again once nothing is left to do.
        final still = {
          for (final o in s.orders)
            if (!o.time.isBefore(today) || !(o.paidAt ?? o.time).isBefore(today) || o.isOpen || o.isUnpaid) o.id,
        };
        (j['orders'] as List).removeWhere((o) => !still.contains((o as Map)['id']));
        for (final list in ['orders', 'ingredients', 'menuItems', 'addOns', 'cashMoves', 'expenses']) {
          (j[list] as List).sort((a, b) => ((a as Map)['id'] as String).compareTo((b as Map)['id'] as String));
        }
        (j['dailySales'] as List).sort(
          (a, b) => ((a as Map)['date'] as String).compareTo((b as Map)['date'] as String),
        );
        for (final d in j['dailySales'] as List) {
          ((d as Map)['items'] as Map).removeWhere((_, v) => v == 0);
        }
        (j['dailySales'] as List).removeWhere((d) => ((d as Map)['items'] as Map).isEmpty);
        return j;
      }

      var s = await open();
      s.saveStaff(null, name: 'Grace', role: Role.owner, pin: '1234');
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final long = DateTime(now.year, now.month, now.day - 60);

      /// All money received and not given back, whatever the day.
      final received = <String, int>{};
      var spent = 0;

      void work() {
        switch (random.nextInt(20)) {
          case < 7:
            for (var i = 0; i <= random.nextInt(3); i++) {
              final item = pick(s.menu);
              if (item.recipe.isEmpty) continue;
              s.addToCart(
                OrderLine(
                  item,
                  size: item.isDrink ? pick(s.sizes) : CupSize.regular,
                  sweetness: pick([0, 50, 100]),
                  addOns: item.isDrink && s.addOns.isNotEmpty && random.nextBool() ? [pick(s.addOns)] : const [],
                  quantity: 1 + random.nextInt(2),
                ),
              );
            }
            if (s.cart.isEmpty) return;
            final o = s.placeOrder(customer: random.nextBool() ? 'Joy' : '');
            if (random.nextInt(4) == 0) return;
            final discount = random.nextBool() ? (o.subtotal * .2).round() : 0;
            final method = pick(PayMethod.values);
            final total = o.subtotal - discount;
            s.payOrder(
              o,
              method: method,
              discount: discount,
              tendered: method == PayMethod.cash ? total + 5000 : total,
            );
            received[o.id] = total;
          case 7 || 8:
            if (s.unpaidOrders.isEmpty) return;
            final o = pick(s.unpaidOrders);
            s.payOrder(o, method: pick(PayMethod.values), discount: 0, tendered: o.subtotal);
            received[o.id] = o.subtotal;
          case 9 || 10 || 11:
            final open = s.orders.where((o) => o.isOpen).toList();
            if (open.isNotEmpty) s.advance(pick(open));
          case 12:
            final some = s.orders.where((o) => !o.isVoid).toList();
            if (some.isEmpty) return;
            final o = pick(some);
            if (s.refundFor(o, inCash: true) > s.cashExpected) return;
            s.voidOrder(
              o,
              by: s.staff.first,
              reason: 'Wrong order',
              putBack: random.nextBool(),
              inCash: random.nextBool(),
            );
            received.remove(o.id);
          case 13:
            final paid = 100 * (1 + random.nextInt(900));
            final vault = random.nextBool() && paid <= s.cashExpected;
            s.restock(pick(s.ingredients), 500.0 + random.nextInt(900), paid: paid, fromVault: vault);
            spent += paid;
          case 14:
            final amount = 100 * (1 + random.nextInt(900));
            final vault = random.nextBool() && amount <= s.cashExpected;
            s.addExpense(pick(ExpenseCategory.values), 'Something', amount, fromVault: vault);
            spent += amount;
          case 15:
            if (s.expenses.isEmpty) return;
            final e = pick(s.expenses);
            if (random.nextBool()) {
              s.removeExpense(e);
              spent -= e.amount;
            } else {
              final amount = 100 * (1 + random.nextInt(900));
              if (s.changesVault(e) && amount > s.cashExpected + e.amount) return;
              s.editExpense(e, category: pick(ExpenseCategory.values), label: 'Corrected', amount: amount);
              spent += amount - e.amount;
            }
          case 16:
            s.saveCount(max(0, s.cashExpected + 100 * (random.nextInt(21) - 10)));
          case 17:
            final item = pick(s.menu);
            switch (random.nextInt(4)) {
              case 0 when item.recipe.isNotEmpty:
                final r = pick(item.recipe);
                s.setRecipeAmount(item, r, r.amount + random.nextInt(3) - 1);
              case 1:
                s.setRecipeIngredients(
                  item,
                  {pick(s.ingredients).id, pick(s.ingredients).id}.where((i) => !i.startsWith('cup')).toList(),
                );
              case 2 when s.menu.length > 5:
                s.removeItem(item);
              default:
                s.saveItem(
                  null,
                  name: newId(),
                  price: 100 * (50 + random.nextInt(200)),
                  category: pick(Category.values),
                  iced: false,
                  copyFrom: item,
                );
            }
          case 18:
            switch (random.nextInt(5)) {
              case 0:
                s.saveSize(
                  null,
                  label: newId().substring(0, 6),
                  ounces: 5 + random.nextInt(300) / 10,
                  extra: 500,
                  cups: 50,
                  cupCost: 400,
                );
              case 1:
                s.removeSize(pick(s.sizes));
              case 2:
                s.saveAddOn(
                  null,
                  AddOn(newId().substring(0, 6), 1500, pick(s.ingredients.where((i) => !i.isCup).toList()).id, 7),
                );
              case 3 when s.addOns.isNotEmpty:
                s.saveAddOn(pick(s.addOns), null);
              default:
                final i = pick(s.ingredients);
                s.removeIngredient(i);
            }
          default:
            final i = pick(s.ingredients);
            s.saveIngredient(
              i,
              name: i.name,
              unit: i.unit,
              stock: random.nextBool() ? i.stock : 3000.0 + random.nextInt(100) / 4,
              low: i.low,
              unitCost: i.unitCost + random.nextInt(3),
              color: const Color(0xFF3B2114),
              layer: i.layer,
            );
            s.updateSettings((x) => x.discountPercent = 5 * (1 + random.nextInt(10)));
            s.setGcashQr(random.nextBool() ? null : Uint8List.fromList([random.nextInt(256)]));
        }
      }

      var closing = 0;
      for (var day = 0; day < 6; day++) {
        expect(s.openingCash, closing, reason: 'day $day starts with what was left');
        expect(s.dayStarted, isFalse);
        s.startDay(100 * random.nextInt(3000));
        expect(s.dayStarted, isTrue);
        for (var n = 0; n < 120; n++) {
          work();
          expect(s.cashExpected, greaterThanOrEqualTo(0));
          if (n % 40 == 39) {
            await saved(s);
            final again = await open();
            expect(plain(again), plain(s), reason: 'day $day, step $n');
            for (final p in Period.values) {
              expect(
                [for (final b in again.buckets(p)) (b.sales, b.expenses)],
                [for (final b in s.buckets(p)) (b.sales, b.expenses)],
              );
            }
            if (random.nextBool()) s = again;
          }
        }
        await saved(s);
        expect(s.salesBetween(long, tomorrow), received.values.fold(0, (a, b) => a + b), reason: 'sales, day $day');
        expect(s.topSellers(long, tomorrow).fold(0, (a, e) => a + e.$2), s.salesBetween(long, tomorrow));
        expect(s.expensesBetween(long, tomorrow), spent, reason: 'expenses, day $day');
        final numbers = {for (final o in s.orders) o.number};
        expect(numbers.length, s.orders.length, reason: 'no number is used twice');
        closing = s.cashExpected;

        final history = await s.cashHistory(31);
        expect(history.first.closing, closing);
        expect(history.length, day + 1);
        for (var i = 0; i + 1 < history.length; i++) {
          expect(history[i].moves.first.amount, history[i + 1].closing, reason: 'history, day $day');
        }

        // Overnight: everything recorded so far becomes a day older.
        final text = (await db.backup()).replaceAllMapped(
          RegExp(r'"(\d{4}-\d\d-\d\dT[^"]+Z)"'),
          (m) => '"${DateTime.parse(m[1]!).subtract(const Duration(days: 1)).toIso8601String()}"',
        );
        file++;
        s = await open();
        await db.restore(text);
        await s.reload();
        expect(s.loadError, isNull);
        expect(s.salesBetween(today, tomorrow), 0);
      }
    });
  }
}
