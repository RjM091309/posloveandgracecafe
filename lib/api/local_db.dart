import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models.dart';
import 'backup_folder.dart';
import 'cafe_api.dart';
import 'shop_data.dart';

/// The newest automatic copy, and why a later one failed.
typedef CopyStatus = ({DateTime? time, String? path, String? problem});

/// Keeps the shop on the tablet itself. It answers the same requests as the
/// server in docs/api.md, so the rest of the app does not know the difference.
class LocalDb implements ShopApi {
  LocalDb({required this.starter, DatabaseFactory? factory, this.path, this.folder})
    : _factory = factory ?? databaseFactory;

  /// Gets a copy of everything each day. Null where that is not possible.
  final BackupFolder? folder;

  /// Menu, stock and settings for the very first start.
  final ShopData Function() starter;
  final DatabaseFactory _factory;

  /// Null for the usual place.
  final String? path;

  /// The last backup someone saved by hand, such as to Google Drive.
  DateTime? lastBackup;

  final copy = ValueNotifier<CopyStatus>((time: null, path: null, problem: null));

  /// Where the records themselves are. Android lets only this app open it.
  String? file;

  static const _lists = {
    'ingredients': 'ingredients',
    'menu-items': 'menuItems',
    'cup-sizes': 'cupSizes',
    'add-ons': 'addOns',
    'staff': 'staff',
  };

  /// What can be replaced or deleted by its id alone.
  static const _byId = {..._lists, 'expenses': 'expenses', 'cash-moves': 'cashMoves', 'files': 'files'};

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

  /// Opens it once. After a failure the next call tries again.
  Future<Database> _db() async {
    try {
      return await (_opening ??= _open());
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Database> _open() async => _factory.openDatabase(
    file = path ?? p.join(await _factory.getDatabasesPath(), 'cafe.db'),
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
      return await work(await _db());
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
      'open': kind == 'orders' && j['void'] == null && (payment == null || j['status'] != 'done') ? 1 : 0,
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
    final saved = await _get(db, 'meta', 'copy');
    if (saved?['time'] case final String time) {
      copy.value = (time: DateTime.parse(time).toLocal(), path: saved!['path'] as String?, problem: null);
    }
    final copied = copy.value.time;
    if (folder != null && (copied == null || copied.isBefore(today))) {
      // Not while the shop is still opening on screen.
      _daily?.cancel();
      _daily = Timer(const Duration(seconds: 20), saveCopy);
    }
    return ShopData.fromJson({
      for (final kind in _lists.values) kind: await _find(db, kind),
      'orders': await _find(db, 'orders', 'at >= ? OR paid_at >= ? OR open = 1', [start, start]),
      'lastOrderNumber': await _number(db, "SELECT MAX(amount) FROM records WHERE kind = 'orders'"),
      'cashMoves': [
        ...await _find(db, 'cashMoves', 'at >= ?', [start]),
        {
          'id': 'opening-${dayText(today)}',
          'kind': 'opening',
          'label': 'Left from the last day',
          'amount': await _number(db, "SELECT SUM(amount) FROM records WHERE kind = 'cashMoves' AND at < ?", [start]),
          'time': today.toUtc().toIso8601String(),
        },
      ],
      'expenses': await _find(db, 'expenses', 'at >= ?', [from]),
      'dailySales': _dailySales(await _find(db, 'orders', 'paid_at >= ? AND paid_at < ?', [from, start])),
      'settings': await _get(db, 'settings', 'shop') ?? <String, dynamic>{},
      'gcashQr': (await _get(db, 'files', 'gcash-qr'))?['data'],
    });
  });

  @override
  Future<List<Json>> orders(DateTime from, DateTime to) => _guard((db) {
    final span = [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch];
    return _find(db, 'orders', '(at >= ? AND at < ?) OR (paid_at >= ? AND paid_at < ?)', [...span, ...span]);
  });

  @override
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to) => _guard((db) async {
    final (start, end) = (from.millisecondsSinceEpoch, to.millisecondsSinceEpoch);
    return (
      await _number(db, "SELECT SUM(amount) FROM records WHERE kind = 'cashMoves' AND at < ?", [start]),
      [for (final j in await _find(db, 'cashMoves', 'at >= ? AND at < ?', [start, end])) cashMoveFromJson(j)],
    );
  });

  /// Money received per menu item per day.
  static List<Json> _dailySales(List<Json> orders) {
    final days = <String, Map<String, int>>{};
    for (final o in orders.where((o) => o['void'] == null)) {
      final payment = o['payment'] as Json;
      final lines = (o['lines'] as List).cast<Json>();
      final day = days.putIfAbsent(dayText(DateTime.parse(payment['paidAt'] as String).toLocal()), () => {});
      final paid = afterDiscount([for (final l in lines) l['total'] as int], payment['discount'] as int);
      for (final (i, l) in lines.indexed) {
        day.update(l['itemId'] as String, (v) => v + paid[i], ifAbsent: () => paid[i]);
      }
    }
    return [
      for (final e in days.entries) {'date': e.key, 'items': e.value},
    ];
  }

  @override
  Future<Json> send(Change c) async {
    final reply = await _guard((db) => db.transaction((t) => _apply(t, c)));
    _changed = true;
    // The day was just closed.
    if (c.path == '/cash-moves' && c.body?['kind'] == 'count') unawaited(saveCopy());
    return reply;
  }

  /// True when something was recorded after the newest copy.
  bool _changed = false;
  bool _copying = false;
  Timer? _daily;

  static const _keptCopies = 14;

  /// For when the app goes to the background.
  Future<void> copyIfChanged() async {
    if (_changed) await saveCopy();
  }

  /// Puts a copy of everything in [folder]: one file a day, for two weeks of
  /// use. Never throws; a problem is shown in Settings.
  Future<void> saveCopy() async {
    final folder = this.folder;
    if (folder == null || _copying) return;
    _copying = true;
    _daily?.cancel();
    _changed = false;
    try {
      // Nobody has set up the shop yet.
      if ((await _guard((db) => _find(db, 'staff'))).isEmpty) return;
      final now = DateTime.now();
      final saved = await _guard((db) => _get(db, 'meta', 'copy'));
      // Part of the name, so a reset or restored app never replaces the copies
      // made before that.
      final mark = saved?['mark'] as String? ?? newId().substring(0, 4);
      final day = 'cafe-backup-${dayText(now)}';
      final time = [now.hour, now.minute, now.second].map((n) => '$n'.padLeft(2, '0')).join();
      final name = '$day-$time-$mark.json';
      final path = await folder.save(name, utf8.encode(await backup()));
      await _guard(
        (db) => _put(db, 'meta', {'id': 'copy', 'time': now.toUtc().toIso8601String(), 'path': path, 'mark': mark}),
      );
      copy.value = (time: now, path: path, problem: null);

      // Only once the new one is safe.
      final older = (await folder.names()).where((n) => n.startsWith('cafe-backup-') && n != p.basename(path)).toList()
        ..sort((a, b) => b.compareTo(a));
      final sameDay = older.where((n) => n.startsWith(day) && n.contains('-$mark.')).toSet();
      final rest = older.where((n) => !sameDay.contains(n)).skip(_keptCopies - 1);
      if (sameDay.isNotEmpty || rest.isNotEmpty) await folder.delete([...sameDay, ...rest]);
    } on ApiException catch (e) {
      _changed = true;
      copy.value = (time: copy.value.time, path: copy.value.path, problem: e.message);
    } catch (e) {
      // Not foreseen, but the owner still has to know there is no copy.
      _changed = true;
      copy.value = (time: copy.value.time, path: copy.value.path, problem: 'The copy could not be saved. $e');
    } finally {
      _copying = false;
    }
  }

  static Future<Json> _apply(Transaction t, Change c) async {
    final body = c.body ?? {};
    final [first, ...rest] = c.path.split('/').where((s) => s.isNotEmpty).toList();
    final list = _byId[first];
    if (list != null && rest.length == 1) {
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
        await _put(t, 'orders', body);
        for (final e in (body['stockUsed'] as Map).entries) {
          await _addStock(t, e.key as String, -(e.value as num));
        }
      case ('POST', 'orders', [final id, 'void']):
        final order = await _get(t, 'orders', id);
        if (order == null) throw const ApiException('This order was not saved, so it cannot be voided.');
        if (order['void'] != null) return {};
        await _put(t, 'orders', {...order, 'void': {...body}..remove('stockBack')});
        for (final e in (body['stockBack'] as Map).entries) {
          await _addStock(t, e.key as String, e.value as num);
        }
        if (body['refund'] != 0) {
          await _put(t, 'cashMoves', {
            'id': 'void-$id',
            'kind': 'sale',
            'label': 'Refund for order #${order['number']}',
            'amount': -(body['refund'] as int),
            'time': body['time'],
            'by': body['by'],
          });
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
    final stock = tidy(((i['stock'] as num) + amount).toDouble());
    await _put(t, 'ingredients', {
      ...i,
      'stock': stock,
      // Only a delivery changes what counts as full, as in CafeStore.restock.
      'full': unitCost != null && stock > (i['full'] as num) ? stock : i['full'],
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
      'by': expense['by'],
    });
  }

  /// Everything ever recorded, as the text of a backup file.
  Future<String> backup() => _guard((db) async {
    final rows = await db.query('records', columns: ['kind', 'json'], where: "kind != 'meta'", orderBy: 'seq');
    // Each record is JSON already. Joining them keeps months of orders quick.
    final records = rows.map((r) => '["${r['kind']}",${r['json']}]').join(',');
    return '{"app":"cafe_pos","version":1,"records":[$records]}';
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
    // In case this was the wrong file.
    await saveCopy();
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
  void close() {
    _daily?.cancel();
    _opening?.then((db) => db.close()).ignore();
  }
}
