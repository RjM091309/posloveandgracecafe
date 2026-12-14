import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';

const pinLength = 4;
const _codeLength = 8;

enum _Step { pick, pin, recovery, name, newPin, repeatPin, writeDown }

/// Choose who you are, then type your PIN. On a tablet with no staff yet it
/// sets up the owner instead.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  _Step _step = _Step.pick;
  Staff? _who;
  String _typed = '';
  String _pin = '';
  String _recoveryCode = '';
  String? _error;

  /// Runs out a moment after the last number, so the last dot is seen filled.
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _go(_Step step, {String? error}) => setState(() {
    _step = step;
    _typed = '';
    _error = error;
  });

  void _add(String digit, int length) {
    if (_typed.length >= length) return;
    setState(() {
      _typed += digit;
      _error = null;
    });
    if (_typed.length == length) {
      _wait = Timer(const Duration(milliseconds: 200), () {
        if (mounted) _submit();
      });
    }
  }

  void _erase() {
    _wait?.cancel();
    if (_typed.isNotEmpty) setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  void _submit() {
    final store = Cafe.of(context);
    String wrong(String text) => store.lockedFor > 0 ? 'Too many wrong tries. Wait ${store.lockedFor} seconds.' : text;
    switch (_step) {
      case _Step.pin:
        if (!store.logIn(_who!, _typed)) _go(_Step.pin, error: wrong('Wrong PIN. Try again.'));
      case _Step.recovery:
        store.checkRecovery(_who!, _typed)
            ? _go(_Step.newPin)
            : _go(_Step.recovery, error: wrong('Wrong code. Try again.'));
      case _Step.newPin:
        _pin = _typed;
        _go(_Step.repeatPin);
      case _Step.repeatPin:
        if (_typed != _pin) {
          _go(_Step.newPin, error: 'The two PINs are different. Choose again.');
        } else if (_who != null) {
          store.logIn(store.saveStaff(_who, name: _who!.name, role: _who!.role, pin: _pin), _pin);
        } else {
          final random = Random.secure();
          _recoveryCode = [for (var i = 0; i < _codeLength; i++) random.nextInt(10)].join();
          _go(_Step.writeDown);
        }
      case _Step.pick || _Step.name || _Step.writeDown:
        break;
    }
  }

  void _finishSetup() {
    final store = Cafe.of(context);
    final owner = store.saveStaff(
      null,
      name: _name.text.trim(),
      role: Role.owner,
      pin: _pin,
      recoveryCode: _recoveryCode,
    );
    store.logIn(owner, _pin);
  }

  List<Widget> _heading(String title, [String? note]) => [
    Text(title, style: T.title, textAlign: TextAlign.center),
    if (note != null) ...[const SizedBox(height: 4), Text(note, style: T.small, textAlign: TextAlign.center)],
    const SizedBox(height: 20),
  ];

  List<Widget> _pad(String title, {String? note, int length = pinLength}) => [
    ..._heading(title, note),
    PinPad(entered: _typed.length, length: length, error: _error, onDigit: (d) => _add(d, length), onErase: _erase),
  ];

  @override
  Widget build(BuildContext context) {
    final store = Cafe.of(context);
    final setup = store.staff.isEmpty;
    final step = setup && _step == _Step.pick ? _Step.name : _step;
    final back = TextButton(
      onPressed: () {
        _who = null;
        _go(_Step.pick);
      },
      child: const Text('Back'),
    );

    final content = switch (step) {
      _Step.pick => [
        ..._heading('Who is using the tablet?'),
        for (final s in store.staff)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RaisedCard(
              onTap: () {
                _who = s;
                _go(_Step.pin);
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      color: C.pineSoft,
                      alignment: Alignment.center,
                      child: Text(
                        s.name.characters.first.toUpperCase(),
                        style: T.heading.copyWith(color: C.pine, fontSize: 18),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.name, style: T.heading),
                          Text(s.role.label, style: T.small),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: C.muted),
                  ],
                ),
              ),
            ),
          ),
        if (store.api == null)
          const Text(
            'Preview PINs: 1234 for the owner, 1111 for the cashier.',
            style: T.small,
            textAlign: TextAlign.center,
          ),
      ],
      _Step.pin => [
        ..._pad('Hello, ${_who!.name}', note: 'Enter your PIN'),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            back,
            TextButton(
              onPressed: () => _who!.recoveryHash == null
                  ? setState(() => _error = 'Ask the owner to set a new PIN in Settings, under Staff.')
                  : _go(_Step.recovery),
              child: const Text('Forgot PIN?'),
            ),
          ],
        ),
      ],
      _Step.recovery => [
        ..._pad('Recovery code', note: 'The 8 numbers you wrote down during setup', length: _codeLength),
        const SizedBox(height: 8),
        back,
      ],
      _Step.name => [
        ..._heading('Set up the owner', 'The owner can open everything and add other staff.'),
        Panel(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Your name', style: T.strong),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                inputFormatters: [LengthLimitingTextInputFormatter(20)],
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _name.text.trim().isEmpty ? null : () => _go(_Step.newPin),
                child: const Text('Next'),
              ),
            ],
          ),
        ),
      ],
      _Step.newPin => _pad('Choose a PIN', note: '4 numbers that are easy for you to remember'),
      _Step.repeatPin => _pad('Enter the PIN again'),
      _Step.writeDown => [
        ..._heading('Write this down'),
        Panel(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_recoveryCode.substring(0, 4)} ${_recoveryCode.substring(4)}',
                textAlign: TextAlign.center,
                style: T.bigMoney,
              ),
              const SizedBox(height: 12),
              const Text(
                'If you forget your PIN, this code is the only way back in. Keep it on paper, away from the tablet.',
                style: T.body,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _finishSetup, child: const Text('I wrote it down')),
            ],
          ),
        ),
      ],
    };

    final form = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: content),
        ),
      ),
    );
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 760;
    final brand = ColoredBox(
      color: C.pine,
      child: SafeArea(
        child: Center(
          child: wide
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset('assets/logo.png', width: 240, height: 240),
                    const SizedBox(height: 16),
                    Text(store.printer.shopName, style: T.title.copyWith(color: Colors.white, letterSpacing: 1)),
                    const SizedBox(height: 4),
                    Text(store.printer.address, style: T.body.copyWith(color: const Color(0xFFCFE3D8))),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset('assets/logo.png', width: 72, height: 72),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(store.printer.shopName, style: T.heading.copyWith(color: Colors.white)),
                    ),
                  ],
                ),
        ),
      ),
    );
    return Scaffold(
      body: Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          wide ? Expanded(flex: 2, child: brand) : SizedBox(height: 96, child: brand),
          Expanded(
            flex: 3,
            child: SafeArea(top: wide, child: form),
          ),
        ],
      ),
    );
  }
}

/// Dots for what was typed, and a number pad. A keyboard works too.
class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.entered,
    required this.length,
    required this.onDigit,
    required this.onErase,
    this.error,
  });
  final int entered;
  final int length;
  final ValueChanged<String> onDigit;
  final VoidCallback onErase;
  final String? error;

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      onErase();
    } else if (RegExp(r'^\d$').hasMatch(e.character ?? '')) {
      onDigit(e.character!);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String label) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: switch (label) {
          '' => const SizedBox(height: 60),
          '<' => Semantics(
            label: 'Erase',
            button: true,
            child: RaisedCard(
              onTap: onErase,
              child: const SizedBox(height: 60, child: Icon(Icons.backspace_outlined, color: C.muted)),
            ),
          ),
          _ => RaisedCard(
            onTap: () => onDigit(label),
            child: SizedBox(
              height: 60,
              child: Center(child: Text(label, style: T.title)),
            ),
          ),
        },
      ),
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Column(
        children: [
          Semantics(
            label: '$entered of $length numbers entered',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < length; i++)
                  Container(
                    width: 16,
                    height: 16,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < entered ? C.pine : C.surface,
                      border: Border.all(color: i < entered ? C.pine : C.muted, width: 1.5),
                    ),
                  ),
              ],
            ),
          ),
          // Room for the message is always there, so the keys never jump.
          SizedBox(
            height: 48,
            child: Center(
              child: Text(
                error ?? '',
                textAlign: TextAlign.center,
                style: T.small.copyWith(color: C.red),
              ),
            ),
          ),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['', '0', '<'],
          ])
            Row(children: [for (final label in row) key(label)]),
        ],
      ),
    );
  }
}
