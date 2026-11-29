import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/starter_categories.dart';
import '../app_scope.dart';

/// The ten starter colours plus two more.
final swatches = [
  for (final c in starterCategories) c.colour,
  '#5C6BC0',
  '#8D6E63',
];

Color colourOf(String hex) =>
    Color(int.parse('FF${hex.substring(1)}', radix: 16));

/// Every category; archived ones under their own heading.
class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  Widget _row(BuildContext context, CategoryRow c) => ListTile(
    leading: CircleAvatar(radius: 8, backgroundColor: colourOf(c.colour)),
    title: Text(c.name),
    onTap: () => _edit(context, c),
  );

  static Future<void> _edit(BuildContext context, [CategoryRow? c]) =>
      showDialog<void>(
        context: context,
        builder: (_) => AppScope(
          services: AppScope.of(context),
          child: _CategoryDialog(category: c),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Categories')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _edit(context),
      icon: const Icon(Icons.add),
      label: const Text('Add category'),
    ),
    body: StreamBuilder(
      stream: AppScope.of(context).categories.watchAll(),
      builder: (context, snap) {
        final all = snap.data ?? const <CategoryRow>[];
        final archived = all.where((c) => c.archived).toList();
        return ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final c in all.where((c) => !c.archived)) _row(context, c),
            if (archived.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Text(
                  'Archived',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              for (final c in archived) _row(context, c),
            ],
          ],
        );
      },
    ),
  );
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.category});
  final CategoryRow? category;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _c = widget.category;
  late final _name = TextEditingController(text: _c?.name ?? '');
  late var _colour = _c?.colour ?? '#7D8491';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = AppScope.of(context).categories;
    final c = _c;
    if (c == null) {
      await repo.create(name: _name.text, colour: _colour);
    } else {
      await repo.update(c.id, name: _name.text, colour: _colour);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _archive() async {
    await AppScope.of(context).categories.setArchived(_c!.id, !_c.archived);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text(
          'Delete this category? Its transactions stay, with no category.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await AppScope.of(context).categories.delete(_c!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return AlertDialog(
      title: Text(c == null ? 'Add category' : 'Edit category'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, hex) in swatches.indexed)
                Semantics(
                  label: 'Colour ${i + 1}',
                  selected: hex == _colour,
                  button: true,
                  child: InkWell(
                    key: Key('swatch-$i'),
                    onTap: () => setState(() => _colour = hex),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: colourOf(hex),
                      child: hex == _colour
                          ? const Icon(Icons.check, color: Color(0xFFFFFFFF))
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        if (c != null) ...[
          TextButton(
            onPressed: _archive,
            child: Text(c.archived ? 'Unarchive' : 'Archive'),
          ),
          TextButton(onPressed: _delete, child: const Text('Delete')),
        ],
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
