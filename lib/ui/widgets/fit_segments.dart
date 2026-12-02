import 'package:material_ui/material_ui.dart';

/// Holds a SegmentedButton: it fills the width while its labels fit on one
/// line, and scrolls sideways when they do not (with a large system text
/// size), so a label never wraps or breaks mid-word.
class FitSegments extends StatelessWidget {
  const FitSegments({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: c.maxWidth),
        child: child,
      ),
    ),
  );
}
