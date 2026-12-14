import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'item_dialogs.dart';

/// Makes any picture small enough to keep with the records. Android cannot read
/// back a record of more than 2 MB. Throws when [bytes] is not a picture.
Future<Uint8List> smallPng(Uint8List bytes, {int most = 800 * 1000}) async {
  for (var side = 1000; ; side = side * 2 ~/ 3) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = math.min(1.0, side / math.max(w, h));
        return ui.TargetImageSize(width: math.max(1, (w * scale).round()), height: math.max(1, (h * scale).round()));
      },
    );
    final image = (await codec.getNextFrame()).image;
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    image.dispose();
    codec.dispose();
    if (png.length <= most || side < 300) return png;
  }
}

/// The shop's QR at payment. Tapping it fills the screen, for a customer who
/// cannot get close.
class GcashQr extends StatelessWidget {
  const GcashQr(this.png, {super.key, this.height = 240});
  final Uint8List png;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Show the GCash QR bigger',
    child: InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: InkWell(
            onTap: () => Navigator.pop(context),
            child: Padding(
              padding: const EdgeInsets.all(16),
              // As big as the screen allows, also when the picture is small.
              child: Image.memory(
                png,
                width: MediaQuery.sizeOf(context).width,
                height: MediaQuery.sizeOf(context).height,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      ),
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(8),
        child: Image.memory(png, height: height, fit: BoxFit.contain, gaplessPlayback: true),
      ),
    ),
  );
}

/// In Settings: adds, changes or removes the picture.
class GcashQrSetting extends StatefulWidget {
  const GcashQrSetting({super.key});

  @override
  State<GcashQrSetting> createState() => _GcashQrSettingState();
}

class _GcashQrSettingState extends State<GcashQrSetting> {
  bool _busy = false;

  Future<void> _choose() async {
    final store = Cafe.of(context);
    setState(() => _busy = true);
    var text = 'GCash QR saved. Scan it once with your phone to check it.';
    var bad = false;
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) {
        text = '';
      } else {
        store.setGcashQr(await smallPng(await file.xFile.readAsBytes()));
      }
    } catch (_) {
      text = 'That file could not be opened as a picture.';
      bad = true;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (text.isNotEmpty) toast(context, text, bad: bad);
  }

  Future<void> _remove() async {
    final store = Cafe.of(context);
    if (!await confirmRemove(context, 'the GCash QR', 'It will no longer show at payment.')) return;
    store.setGcashQr(null);
    if (mounted) toast(context, 'GCash QR removed');
  }

  @override
  Widget build(BuildContext context) {
    final png = Cafe.of(context).gcashQr;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (png == null)
            Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(color: C.sunken, borderRadius: BorderRadius.circular(4)),
              child: const Icon(Icons.qr_code_2, size: 40, color: C.muted),
            )
          else
            SizedBox(width: 92, child: GcashQr(png, height: 76)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Your GCash QR', style: T.body),
                const Text(
                  'A picture of the QR from your GCash app, cut down to just the code. Customers scan it at payment.',
                  style: T.small,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : _choose,
                      child: Text(png == null ? 'Add picture' : 'Change picture'),
                    ),
                    if (png != null)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: C.red, minimumSize: const Size(48, 48)),
                        onPressed: _busy ? null : _remove,
                        child: const Text('Remove'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
