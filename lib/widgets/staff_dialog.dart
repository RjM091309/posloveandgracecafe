import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../screens/login_screen.dart' show pinLength;
import '../store.dart';
import '../theme.dart';
import 'common.dart';

/// Adds someone who can log in, or edits [staff].
class StaffDialog extends StatefulWidget {
  const StaffDialog({super.key, this.staff});
  final Staff? staff;

  @override
  State<StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<StaffDialog> {
  late final _name = TextEditingController(text: widget.staff?.name);
  final _pin = TextEditingController();
  late Role _role = widget.staff?.role ?? Role.cashier;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final old = widget.staff;
    final name = _name.text.trim();
    final pin = _pin.text;
    final taken = store.staff.any((s) => s.id != old?.id && s.name.toLowerCase() == name.toLowerCase());
    final roleFixed = old != null && store.isLastOwner(old);
    final pinOk = pin.length == pinLength || (old != null && pin.isEmpty);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(old == null ? 'Add staff' : 'Edit ${old.name}'),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Name', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: old == null,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [LengthLimitingTextInputFormatter(20)],
              decoration: InputDecoration(errorText: taken ? 'Someone already has this name' : null),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text('Can open', style: T.strong),
            const SizedBox(height: 8),
            SegmentedButton<Role>(
              showSelectedIcon: false,
              segments: [for (final r in Role.values.reversed) ButtonSegment(value: r, label: Text(r.label))],
              selected: {_role},
              onSelectionChanged: roleFixed ? null : (s) => setState(() => _role = s.first),
            ),
            const SizedBox(height: 6),
            Text(roleFixed ? 'The shop needs at least one owner.' : _role.access, style: T.small),
            const SizedBox(height: 14),
            Text(old == null ? 'PIN, $pinLength numbers' : 'New PIN, or leave empty to keep it', style: T.strong),
            const SizedBox(height: 8),
            TextField(
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(pinLength)],
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: name.isEmpty || taken || !pinOk
              ? null
              : () {
                  store.saveStaff(old, name: name, role: _role, pin: pin.isEmpty ? null : pin);
                  toast(
                    context,
                    old == null
                        ? '$name can now log in'
                        : pin.isEmpty
                        ? '$name updated'
                        : '$name updated, with a new PIN',
                  );
                  Navigator.pop(context);
                },
          child: Text(old == null ? 'Add staff' : 'Save'),
        ),
      ],
    );
  }
}
