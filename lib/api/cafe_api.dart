import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'shop_data.dart';

/// One write on its way to the server.
class Change {
  Change(this.method, this.path, this.body, this.label, {this.onReply});
  final String method;
  final String path;
  final Json? body;

  /// What the user calls it, such as "Order #1045".
  final String label;
  final void Function(Json reply)? onReply;
}

class ApiException implements Exception {
  const ApiException(this.message, {this.temporary = false});
  final String message;

  /// Worth sending again: no connection, or the server is down or busy.
  final bool temporary;

  @override
  String toString() => message;
}

/// Where the shop's records are kept: on a server, or on this tablet.
abstract interface class ShopApi {
  /// Everything the app needs to start, for the day that [now] falls on.
  Future<ShopData> load(DateTime now);
  Future<Json> send(Change c);

  /// Cash moves from [from] up to, not including, [to], and the vault total
  /// just before them.
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to);

  /// Orders placed or paid from [from] up to, not including, [to], as saved.
  Future<List<Json>> orders(DateTime from, DateTime to);
  void close();
}

/// Talks to the server described in docs/api.md.
class CafeApi implements ShopApi {
  CafeApi(String address, {http.Client? client, this.headers = const {}})
    : address = address.replaceFirst(RegExp(r'/+$'), ''),
      _client = client ?? http.Client();

  final String address;

  /// Sent with every request. A login token goes here once there is a login.
  final Map<String, String> headers;
  final http.Client _client;

  static const _timeout = Duration(seconds: 15);

  @override
  Future<ShopData> load(DateTime now) async {
    final date = dayText(now);
    final reply = await _call('GET', '/bootstrap?date=$date&utcOffset=${now.timeZoneOffset.inMinutes}', null);
    try {
      return ShopData.fromJson(reply);
    } catch (e) {
      throw ApiException('The server sent data the app cannot read. $e');
    }
  }

  @override
  Future<Json> send(Change c) => _call(c.method, c.path, c.body);

  static String _span(DateTime from, DateTime to) =>
      'from=${from.toUtc().toIso8601String()}&to=${to.toUtc().toIso8601String()}';

  @override
  Future<List<Json>> orders(DateTime from, DateTime to) async {
    final reply = await _call('GET', '/orders?${_span(from, to)}', null);
    return (reply['orders'] as List? ?? const []).cast<Json>();
  }

  @override
  Future<(int, List<CashMove>)> cashHistory(DateTime from, DateTime to) async {
    final reply = await _call('GET', '/cash-moves?${_span(from, to)}', null);
    try {
      return (
        (reply['before'] as num).toInt(),
        [for (final m in reply['cashMoves'] as List) cashMoveFromJson(m as Json)],
      );
    } catch (e) {
      throw ApiException('The server sent data the app cannot read. $e');
    }
  }

  Future<Json> _call(String method, String path, Json? body) async {
    final http.Response response;
    try {
      final request = http.Request(method, Uri.parse('$address/api/v1$path'))
        ..headers.addAll({'Accept': 'application/json', ...headers});
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      response = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException('The server took too long to answer.', temporary: true);
    } on http.ClientException {
      throw const ApiException('Cannot reach the server.', temporary: true);
    }
    Object? reply;
    try {
      reply = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      reply = null;
    }
    final code = response.statusCode;
    if (code >= 200 && code < 300) return reply is Json ? reply : {};
    final reason = reply is Json ? reply['message'] : null;
    throw ApiException(
      reason is String && reason.isNotEmpty ? reason : 'The server answered with error $code.',
      temporary: code >= 500 || const [401, 408, 429].contains(code),
    );
  }

  @override
  void close() => _client.close();
}

/// Sends changes one at a time, in the order they were made, and keeps trying
/// while the server cannot be reached. Held in memory only.
class Outbox {
  Outbox(this._send, this._onChange);
  final Future<Json> Function(Change c) _send;
  final void Function() _onChange;

  final waiting = <Change>[];

  /// Changes that were refused or went wrong, with the reason.
  final refused = <(Change, String)>[];

  /// Why the last try failed, or null while things are going through.
  String? error;

  bool _busy = false;
  bool _closed = false;
  int _tries = 0;
  Timer? _retry;

  void add(Change c) {
    // A newer edit or removal replaces a refused one, so trying again cannot
    // undo it. What only the refused edit said, such as counted stock, stays.
    bool replaced((Change, String) r) =>
        r.$1.path == c.path &&
        const ['PUT', 'DELETE'].contains(c.method) &&
        const ['PUT', 'DELETE'].contains(r.$1.method);
    final before = {for (final r in refused.where(replaced)) ...?r.$1.body};
    if (c.method == 'PUT' && before.isNotEmpty) c = Change('PUT', c.path, {...before, ...?c.body}, c.label);
    refused.removeWhere(replaced);
    final last = waiting.lastOrNull;
    final lastIsOnItsWay = _busy && waiting.length == 1;
    if (last != null && !lastIsOnItsWay && c.method == 'PUT' && last.method == 'PUT' && last.path == c.path) {
      // Quick edits to the same thing go out as one.
      waiting.last = Change('PUT', c.path, {...?last.body, ...?c.body}, c.label);
    } else {
      waiting.add(c);
    }
    _run();
  }

  /// Tries at once, including what was refused before.
  void retry() {
    waiting.addAll([for (final (c, _) in refused) c]);
    refused.clear();
    _retry?.cancel();
    _retry = null;
    _run();
  }

  Future<void> _run() async {
    if (_busy || _retry != null) return;
    _busy = true;
    while (waiting.isNotEmpty && !_closed) {
      final c = waiting.first;
      try {
        final reply = await _send(c);
        if (_closed) return;
        // Before it leaves the list: when this fails, only this one is set aside.
        c.onReply?.call(reply);
        waiting.removeAt(0);
        error = null;
        _tries = 0;
      } on ApiException catch (e) {
        if (_closed) return;
        if (e.temporary) {
          error = e.message;
          _retry = Timer(Duration(seconds: (5 << _tries).clamp(5, 60)), () {
            _retry = null;
            _run();
          });
          if (_tries < 4) _tries++;
          break;
        }
        // It was refused, but it did arrive.
        error = null;
        _tries = 0;
        waiting.removeAt(0);
        refused.add((c, e.message));
      } catch (e) {
        // Not foreseen. Set it aside, or nothing after it would ever be saved.
        if (_closed) return;
        waiting.removeAt(0);
        refused.add((c, 'Something went wrong while saving this. $e'));
      }
      _onChange();
    }
    _busy = false;
    _onChange();
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
