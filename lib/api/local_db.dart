import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'cafe_api.dart';
import 'shop_data.dart';

/// Keeps the shop on the tablet itself. It answers the same requests as the
/// server in docs/api.md, so the rest of the app does not know the difference.
class LocalDb implements ShopApi {
  LocalDb({required this.starter, DatabaseFactory? factory, this.path}) : _factory = factory ?? databaseFactory;

  /// Menu, stock and settings for the very first start.
  final ShopData Function() starter;
  final DatabaseFactory _factory;

  /// Null for the usual place.
  final String? path;

  DateTime? lastBackup;

  static const _lists = {
    'ingredients': 'ingredients',
    'menu-items': 'menuItems',
    'cup-sizes': 'cupSizes',
    'add-ons': 'addOns',
    'staff': 'staff',
  };

  /// Every record is one row. `at`, `paid_at`, `amount` and `open` only repeat
  /// parts of the JSON that are searched or added up. For an order, `amount`
  /// is its number.
  static const _schema = '''
    CREATE TABLE records (
      seq INTEGER PRIMARY KEY AUTOINCREMENT,
      kind TEXT NOT NULL,
      id TEXT NOT NULL,
      at INTEGER,
      paid_at INTEGER,
      amount INTEGER,
      open INTEGER,
      json TEXT NOT NULL,
      UNIQUE (kind, id)
    )''';

  Future<Database>? _opening;

  Future<Database> _open() async => _factory.openDatabase(
    path ?? p.join(await _factory.getDatabasesPath(), 'cafe.db'),
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, _) async {
        await db.execute(_schema);
        await db.execute('CREATE INDEX records_at ON records (kind, at)');
        await db.execute('CREATE INDEX records_paid ON records (kind, paid_at)');
        final s = starter().toJson();
        final batch = db.batch();
        for (final kind in _lists.values) {
          // The sample staff stay out: the owner makes the first login.
          if (kind == 'staff') continue;
          for (final j in s[kind] as List) {
            batch.insert('records', _row(kind, j as Json));
          }
        }
        batch.insert('records', _row('settings', {...s['settings'] as Json, 'id': 'shop'}));
        await batch.commit(noResult: true);
      },
    ),
  );

  Future<T> _guard<T>(Future<T> Function(Database db) work) async {
    try {
      return await work(await (_opening ??= _open()));
    } on DatabaseException catch (e) {
      throw ApiException('The tablet could not save or read its records. $e', temporary: true);
    }
  }

  static int? _ms(Object? time) => time == null ? null : DateTime.parse(time as String).millisecondsSinceEpoch;

  static Map<String, Object?> _row(String kind, Json j) {
    final payment = j['payment'] as Json?;
    return {
      'kind': kind,
      'id': j['id'],
      'at': _ms(j['time']),
      'paid_at': _ms(payment?['paidAt']),
      'amount': kind == 'orders' ? j['number'] : (j['amount'] as num?)?.round(),
      'open': kind == 'orders' && (payment == null || j['status'] != 'done') ? 1 : 0,
      'json': jsonEncode(j),
    };
  }

  static Future<Json?> _get(DatabaseExecutor db, String kind, String id) async {
    final rows = await db.query('records', columns: ['json'], where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
    return rows.isEmpty ? null : jsonDecode(rows.single['json'] as String) as Json;
  }

  /// Updates in place, so lists keep the order things were added in.
  static Future<void> _put(DatabaseExecutor db, String kind, Json j) async {
    final row = _row(kind, j);
    final changed = await db.update('records', row, where: 'kind = ? AND id = ?', whereArgs: [kind, j['id']]);
    if (changed == 0) await db.insert('records', row);
  }

  static Future<List<Json>> _find(DatabaseExecutor db, String kind, [String where = '1', List<Object?>? args]) async {
    final rows = await db.query(
      'records',
      columns: ['json'],
      where: 'kind = ? AND ($where)',
      whereArgs: [kind, ...?args],
      orderBy: 'seq',
    );
    return [for (final r in rows) jsonDecode(r['json'] as String) as Json];
  }

  static Future<int> _number(DatabaseExecutor db, String sql, [List<Object?>? args]) async =>
      (await db.rawQuery(sql, args)).single.values.single as int? ?? 0;

  @override
  Future<ShopData> load(DateTime now) => _guard((db) async {
    final today = DateTime(now.year, now.month, now.day);
    final start = today.millisecondsSinceEpoch;
    final from = DateTime(now.year, now.month - 5).millisecondsSinceEpoch;
    final backup = await _get(db, 'meta', 'backup');
    lastBackup = backup == null ? null : DateTime.parse(backup['time'] as String).toLocal();
    return ShopData.fromJson({
      for (final kind in _lists.values) kind: await _find(db, kind),
      'orders': await _find(db, 'orders', 'at >= ? OR paid_at >= ? OR open = 1', [start, start]),
      'lastOrderNumber': await _number(db, "SELECT MAX(amount) FROM records WHERE kind = 'orders'"),
      'cashMoves': [
        ...await _find(db, 'cashMoves', 'at >= ?', [start]),
        {
          'id': 'opening-${dayText(today)}',
          'kind': 'opening',
          'label': 'Opening cash',
          'amount': await _number(db, "SELECT SUM(amount) FROM records WHERE kind = 'cashMoves' AND at < ?", [start]),
          'time': today.toUtc().toIso8601String(),
        },
      ],
      'expenses': await _find(db, 'expenses', 'at >= ?', [from]),
      'dailySales': _dailySales(await _find(db, 'orders', 'paid_at >= ? AND paid_at < ?', [from, start])),
      'settings': await _get(db, 'settings', 'shop') ?? <String, dynamic>{},
    });
  });

  /// Money received per menu item per day. A discount is shared by the lines
  /// so that each day adds up to what was paid.
  static List<Json> _dailySales(List<Json> orders) {
    final days = <String, Map<String, int>>{};
    for (final o in orders) {
      final payment = o['payment'] as Json;
      final lines = (o['lines'] as List).cast<Json>();
      final day = days.putIfAbsent(dayText(DateTime.parse(payment['paidAt'] as String).toLocal()), () => {});
      var discount = payment['discount'] as int;
      var left = lines.fold(0, (s, l) => s + (l['total'] as int));
      for (final l in lines) {
        final total = l['total'] as int;
        final share = left == 0 ? 0 : (discount * total / left).round();
        discount -= share;
        left -= total;
        day.update(l['itemId'] as String, (v) => v + total - share, ifAbsent: () => total - share);
      }
    }
    return [
      for (final e in days.entries) {'date': e.key, 'items': e.value},
    ];
  }

  @override
  Future<Json> send(Change c) => _guard((db) => db.transaction((t) => _apply(t, c)));

  static Future<Json> _apply(Transaction t, Change c) async {
    final body = c.body ?? {};
    final [first, ...rest] = c.path.split('/').where((s) => s.isNotEmpty).toList();
    final list = _lists[first];
    if (list != null) {
      final id = rest.single;
      if (c.method == 'DELETE') {
        await t.delete('records', where: 'kind = ? AND id = ?', whereArgs: [list, id]);
      } else {
        // Keeps the stock when the change does not carry one.
        await _put(t, list, {...?await _get(t, list, id), ...body});
      }
      return {};
    }
    switch ((c.method, first, rest)) {
      case ('POST', 'orders', []):
        if (await _get(t, 'orders', body['id'] as String) != null) return {};
        await _put(t, 'orders', {...body}..remove('stockUsed'));
        for (final e in (body['stockUsed'] as Map).entries) {
          await _addStock(t, e.key as String, -(e.value as num));
        }
      case ('POST', 'orders', [final id, 'payment']):
        final order = await _get(t, 'orders', id);
        if (order == null) throw const ApiException('This order was not saved, so its payment cannot be.');
        if (order['payment'] != null) return {};
        await _put(t, 'orders', {...order, 'payment': body});
        if (body['method'] == 'cash') {
          await _put(t, 'cashMoves', {
            'id': id,
            'kind': 'sale',
            'label': 'Order #${order['number']}',
            'amount': body['total'],
            'time': body['paidAt'],
          });
        }
      case ('PUT', 'orders', [final id, 'status']):
        final order = await _get(t, 'orders', id);
        if (order == null) throw const ApiException('This order was not saved.');
        await _put(t, 'orders', {...order, ...body});
      case ('POST', 'restocks', []):
        final expense = body['expense'] as Json;
        if (await _get(t, 'expenses', expense['id'] as String) != null) return {};
        await _addStock(t, body['ingredientId'] as String, body['amount'] as num, unitCost: body['unitCost'] as num);
        await _spend(t, expense);
      case ('POST', 'expenses', []):
        await _spend(t, body);
      case ('POST', 'cash-moves', []):
        await _put(t, 'cashMoves', body);
      case ('PUT', 'settings', []):
        await _put(t, 'settings', {...body, 'id': 'shop'});
      default:
        throw ApiException('Unknown change: ${c.method} ${c.path}');
    }
    return {};
  }

  static Future<void> _addStock(Transaction t, String id, num amount, {num? unitCost}) async {
    final i = await _get(t, 'ingredients', id);
    if (i == null) return;
    final stock = (i['stock'] as num) + amount;
    await _put(t, 'ingredients', {
      ...i,
      'stock': stock,
      'full': stock > (i['full'] as num) ? stock : i['full'],
      'unitCost': unitCost ?? i['unitCost'],
    });
  }

  static Future<void> _spend(Transaction t, Json expense) async {
    await _put(t, 'expenses', expense);
    if (expense['fromVault'] != true) return;
    await _put(t, 'cashMoves', {
      'id': expense['id'],
      'kind': 'expense',
      'label': expense['label'],
      'amount': -(expense['amount'] as int),
      'time': expense['time'],
    });
  }

  /// Everything ever recorded, as the text of a backup file.
  Future<String> backup() => _guard((db) async {
    final rows = await db.query('records', columns: ['kind', 'json'], where: "kind != 'meta'", orderBy: 'seq');
    return jsonEncode({
      'app': 'cafe_pos',
      'version': 1,
      'records': [
        for (final r in rows) [r['kind'], jsonDecode(r['json'] as String)],
      ],
    });
  });

  Future<void> markBackup(DateTime now) => _guard((db) async {
    await _put(db, 'meta', {'id': 'backup', 'time': now.toUtc().toIso8601String()});
    lastBackup = now;
  });

  /// Replaces everything with [text] from [backup], or changes nothing when
  /// it is not a good backup.
  Future<void> restore(String text) async {
    final rows = <Map<String, Object?>>[];
    try {
      final j = jsonDecode(text) as Json;
      if (j['app'] != 'cafe_pos' || j['version'] != 1) throw const FormatException();
      final byKind = <String, List<Json>>{};
      for (final r in (j['records'] as List).cast<List<dynamic>>()) {
        final kind = r[0] as String;
        final record = r[1] as Json;
        rows.add(_row(kind, record));
        byKind.putIfAbsent(kind, () => []).add(record);
      }
      // Reading it all once proves the app can open it.
      ShopData.fromJson({...byKind, 'settings': byKind['settings']!.single});
    } catch (_) {
      throw const ApiException('This file is not a cafe backup, or it is damaged. Nothing was changed.');
    }
    await _guard(
      (db) => db.transaction((t) async {
        await t.delete('records');
        final batch = t.batch();
        for (final r in rows) {
          batch.insert('records', r);
        }
        await batch.commit(noResult: true);
      }),
    );
  }

  @override
  void close() => _opening?.then((db) => db.close()).ignore();
}
