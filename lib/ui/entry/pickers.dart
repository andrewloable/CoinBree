import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/app_database.dart';

/// YYYY-MM-DD of [d].
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String todayIso() => isoDate(DateTime.now());

Future<String?> pickAccount(
  BuildContext context,
  List<AccountView> accounts,
  String? selectedId,
) => showModalBottomSheet<String>(
  context: context,
  builder: (context) => ListView(
    shrinkWrap: true,
    children: [
      for (final a in accounts.where((a) => !a.shownArchived))
        ListTile(
          title: Text(a.name),
          subtitle: Text(a.currency),
          selected: a.id == selectedId,
          onTap: () => Navigator.pop(context, a.id),
        ),
    ],
  ),
);

/// Null when dismissed; a record whose id is null for No category.
Future<({String? id})?> pickCategory(
  BuildContext context,
  List<CategoryRow> categories,
  String? selectedId,
) => showModalBottomSheet<({String? id})>(
  context: context,
  builder: (context) => ListView(
    shrinkWrap: true,
    children: [
      ListTile(
        title: const Text('No category'),
        selected: selectedId == null,
        onTap: () => Navigator.pop(context, (id: null)),
      ),
      for (final c in categories.where((c) => !c.archived))
        ListTile(
          leading: CircleAvatar(
            radius: 8,
            backgroundColor: Color(
              int.parse('FF${c.colour.substring(1)}', radix: 16),
            ),
          ),
          title: Text(c.name),
          selected: c.id == selectedId,
          onTap: () => Navigator.pop(context, (id: c.id)),
        ),
    ],
  ),
);

Future<String?> pickDate(BuildContext context, String current) async {
  final d = await showDatePicker(
    context: context,
    initialDate: DateTime.parse(current),
    firstDate: DateTime(1970),
    lastDate: DateTime(2100),
  );
  return d == null ? null : isoDate(d);
}
