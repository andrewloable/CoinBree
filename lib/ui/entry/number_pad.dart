import 'package:material_ui/material_ui.dart';

/// Keys 1 to 9, ., 0 and backspace for the amount on narrow windows.
class NumberPad extends StatelessWidget {
  const NumberPad({super.key, required this.onKey, required this.onBackspace});

  final void Function(String key) onKey;
  final VoidCallback onBackspace;

  static const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0'];

  Widget _key(String label, VoidCallback onTap, {Widget? child}) => Expanded(
    child: Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      child: InkWell(
        key: Key('pad-$label'),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Center(
            child: child ?? Text(label, style: const TextStyle(fontSize: 24)),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cells = [
      for (final k in keys)
        _key(
          k == '.' ? 'Decimal point' : k,
          () => onKey(k),
          child: k == '.'
              ? const Text('.', style: TextStyle(fontSize: 24))
              : null,
        ),
      _key(
        'Backspace',
        onBackspace,
        child: const Icon(Icons.backspace_outlined),
      ),
    ];
    return Column(
      key: const Key('number-pad'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < 4; r++)
          Row(children: cells.sublist(r * 3, r * 3 + 3)),
      ],
    );
  }
}
