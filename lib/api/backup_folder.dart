import 'package:flutter/services.dart';

import 'cafe_api.dart';

/// A folder outside the app, where copies of the records stay even when the app
/// is removed. Every call may throw [ApiException].
abstract interface class BackupFolder {
  /// Writes a new file and returns its full path.
  Future<String> save(String name, Uint8List bytes);

  /// Names of the files this app put there.
  Future<List<String>> names();
  Future<void> delete(List<String> names);
}

/// Documents/Love and Grace Cafe on the tablet, in MainActivity.kt.
class TabletFolder implements BackupFolder {
  static const _channel = MethodChannel('cafe_pos/backup');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw ApiException(e.message ?? 'The copy could not be saved.');
    } on MissingPluginException {
      throw const ApiException('This device cannot keep copies.');
    }
  }

  @override
  Future<String> save(String name, Uint8List bytes) async =>
      (await _call<String>('save', {'name': name, 'bytes': bytes}))!;

  @override
  Future<List<String>> names() async => (await _call<List<Object?>>('names') ?? const []).cast<String>();

  @override
  Future<void> delete(List<String> names) => _call<void>('delete', names);
}
