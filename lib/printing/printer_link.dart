import 'package:flutter/services.dart';

/// A printer paired with the tablet.
class PrinterDevice {
  const PrinterDevice(this.name, this.address);
  final String name;
  final String address;
}

class PrinterException implements Exception {
  const PrinterException(this.message);

  /// Shown to the cashier.
  final String message;

  @override
  String toString() => message;
}

/// How bytes reach the receipt printer. Every call may throw [PrinterException].
abstract interface class PrinterLink {
  /// Bluetooth devices the tablet is paired with, not only printers.
  Future<List<PrinterDevice>> paired();

  /// The printer chosen on this tablet, if any.
  Future<PrinterDevice?> chosen();
  Future<void> choose(PrinterDevice device);

  /// Completes once the printer has received everything. It does not answer, so
  /// running out of paper goes unnoticed.
  Future<void> send(PrinterDevice device, Uint8List bytes);

  /// Where a new printer is paired.
  Future<void> openBluetoothSettings();
}

/// Bluetooth on Android, in MainActivity.kt.
class BluetoothPrinter implements PrinterLink {
  static const _channel = MethodChannel('cafe_pos/printer');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw PrinterException(e.message ?? 'The printer did not work. Try again.');
    } on MissingPluginException {
      throw const PrinterException('Printing is not available on this device.');
    }
  }

  static PrinterDevice _device(Map<Object?, Object?> m) => PrinterDevice(m['name'] as String, m['address'] as String);

  @override
  Future<List<PrinterDevice>> paired() async => [
    for (final m in await _call<List<Object?>>('paired') ?? const []) _device(m as Map<Object?, Object?>),
  ];

  @override
  Future<PrinterDevice?> chosen() async {
    final m = await _call<Map<Object?, Object?>>('chosen');
    return m == null ? null : _device(m);
  }

  @override
  Future<void> choose(PrinterDevice d) => _call<void>('choose', {'name': d.name, 'address': d.address});

  @override
  Future<void> send(PrinterDevice d, Uint8List bytes) => _call<void>('send', {'address': d.address, 'bytes': bytes});

  @override
  Future<void> openBluetoothSettings() => _call<void>('settings');
}
