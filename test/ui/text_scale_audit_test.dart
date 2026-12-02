// Every screen at text sizes 1.0, 1.5 and 2.0 on a 390 × 844 phone, with
// real fonts: no overflow, no control label cut short or broken mid-word,
// no segment, chip or bar label on two lines, and no text over other text.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';
import 'support/real_fonts.dart';
import 'support/screens.dart';

const scales = [1.0, 1.5, 2.0];

final phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

bool _isIcon(RenderParagraph p) {
  final t = p.text.toPlainText();
  return t.runes.length == 1 && t.runes.first >= 0xE000;
}

/// On the route in front (or on no route, like the lock screen), on stage.
bool _inFront(Element e) => ModalRoute.of(e)?.isCurrent ?? true;

Rect _rect(RenderBox b) => b.localToGlobal(Offset.zero) & b.size;

/// Inside the screen and inside every scrolling area around it: a row laid
/// out ahead, below the visible part of a list, is not on screen.
bool _visible(Element e, Rect screen) {
  final r = _rect(e.renderObject! as RenderBox).deflate(1);
  bool holds(Rect outer) =>
      outer.contains(r.topLeft) && outer.contains(r.bottomRight);
  if (!holds(screen)) return false;
  var inside = true;
  e.visitAncestorElements((a) {
    final box = a.renderObject;
    if (a.widget is Scrollable && box is RenderBox && !holds(_rect(box))) {
      inside = false;
    }
    return inside;
  });
  return inside;
}

/// The lines [p] was laid out in, laid out again the same way.
List<String> _lines(RenderParagraph p) {
  final text = p.text.toPlainText();
  final painter = TextPainter(
    text: p.text,
    textDirection: p.textDirection,
    textScaler: p.textScaler,
    maxLines: p.maxLines,
    textAlign: p.textAlign,
    ellipsis: p.overflow == TextOverflow.ellipsis ? '…' : null,
  )..layout(maxWidth: p.constraints.maxWidth);
  final lines = <String>[];
  var at = 0;
  while (at < text.length) {
    final range = painter.getLineBoundary(TextPosition(offset: at));
    if (range.end <= at) break;
    lines.add(text.substring(range.start, range.end));
    at = range.end;
  }
  painter.dispose();
  return lines;
}

bool _isUserData(String text) =>
    demoNames.any((n) => text.contains(n) && text.length <= n.length + 5);

/// What is wrong on the screen now, one line per problem.
List<String> problems(WidgetTester tester) {
  final found = <String>[];
  final screen = Offset.zero & tester.view.physicalSize / 3;

  bool control(Widget w) =>
      w is SegmentedButton ||
      w is RawChip ||
      w is ButtonStyleButton ||
      w is NavigationDestination;
  bool oneLine(Widget w) =>
      w is SegmentedButton || w is RawChip || w is NavigationDestination;

  // A control cut off by its parent, or covered: its top and bottom edges
  // do not reach it.
  // A bar whose bottom part needs more room than it asked for squeezes its
  // toolbar, then cuts off what is below.
  for (final e in find.byType(NavigationToolbar).evaluate()) {
    final box = e.renderObject;
    if (_inFront(e) &&
        box is RenderBox &&
        box.size.height < kToolbarHeight - 0.5) {
      found.add(
        'a toolbar is squeezed to ${box.size.height.toStringAsFixed(0)} pt',
      );
    }
  }

  final inAppBar = find.descendant(
    of: find.byType(AppBar),
    matching: find.byType(RichText),
  );
  for (final e in [
    ...find.byWidgetPredicate(control).evaluate(),
    ...inAppBar.evaluate(),
  ]) {
    final box = e.renderObject;
    if (!_inFront(e) || box is! RenderBox || !box.hasSize) continue;
    // A hint or label sits under its field, which takes the touch.
    if (e.widget is RichText &&
        find
            .ancestor(
              of: find.byElementPredicate((x) => x == e),
              matching: find.byType(InputDecorator),
            )
            .evaluate()
            .isNotEmpty) {
      continue;
    }
    final r = _rect(box);
    if (!_visible(e, screen) || r.height < 8) continue;
    for (final y in [r.top + 3, r.bottom - 3]) {
      final hit = HitTestResult();
      tester.binding.hitTestInView(
        hit,
        Offset(r.center.dx, y),
        tester.view.viewId,
      );
      if (!hit.path.any((h) => h.target == box)) {
        final label = e.widget is RichText
            ? (e.widget as RichText).text.toPlainText()
            : find
                  .descendant(
                    of: find.byElementPredicate((x) => x == e),
                    matching: find.byType(Text),
                  )
                  .evaluate()
                  .map((t) => (t.widget as Text).data)
                  .join(' ');
        found.add('the control "$label" is cut off or covered');
        break;
      }
    }
  }

  final labels = find.descendant(
    of: find.byWidgetPredicate(control),
    matching: find.byType(RichText),
  );
  for (final e in labels.evaluate()) {
    final p = e.renderObject! as RenderParagraph;
    if (_isIcon(p) || !_inFront(e)) continue;
    final text = p.text.toPlainText();
    if (_isUserData(text)) continue;
    if (p.didExceedMaxLines) found.add('"$text" is cut short');
    final lines = _lines(p);
    for (var i = 0; i + 1 < lines.length; i++) {
      final end = lines[i], next = lines[i + 1];
      if (end.isNotEmpty &&
          next.isNotEmpty &&
          end.trimRight() == end &&
          next.trimLeft() == next &&
          !end.endsWith('-')) {
        found.add('"$text" is broken mid-word: ${lines.join(' / ')}');
      }
    }
    // A segment's label sits in a button inside the segmented button, so
    // look past the nearest control.
    var single = false;
    e.visitAncestorElements((a) {
      if (oneLine(a.widget)) single = true;
      return !single && a.widget is! Route && a.widget is! Scaffold;
    });
    if (single && lines.length > 1) {
      found.add('"$text" takes ${lines.length} lines');
    }
  }

  final list = [
    for (final e in find.byType(RichText).evaluate())
      if (_inFront(e) &&
          !_isIcon(e.renderObject! as RenderParagraph) &&
          _visible(e, screen))
        (
          text: (e.renderObject! as RenderParagraph).text.toPlainText(),
          rect: _rect(e.renderObject! as RenderBox),
        ),
  ].where((t) => t.text.trim().isNotEmpty).toList();
  for (var i = 0; i < list.length; i++) {
    for (var j = i + 1; j < list.length; j++) {
      final a = list[i].rect.deflate(1), b = list[j].rect.deflate(1);
      if (a.overlaps(b)) {
        found.add('"${list[i].text}" overlaps "${list[j].text}"');
      }
    }
  }
  return found;
}

void main() {
  for (final screen in auditScreens) {
    testWidgets('${screen.name} at every text size', variant: phones, (
      tester,
    ) async {
      if (!(await tester.runAsync(loadRealFonts) ?? false)) return;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final s = await openAuditScreen(tester, screen);
      final all = <String>[];
      for (final scale in scales) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        final error = tester.takeException();
        if (error != null) all.add('${scale}x: $error');
        all.addAll([for (final p in problems(tester)) '${scale}x: $p']);
      }
      await closeApp(tester, s);
      expect(all, isEmpty, reason: all.join('\n'));
    });
  }

  for (final (name, keys) in [
    ('entry sheet', ['pick-account', 'pick-date', 'pick-category']),
    ('transfer entry', ['pick-account', 'pick-to', 'pick-date']),
  ]) {
    testWidgets(
      '$name: the detail chips share one row at the normal size',
      variant: phones,
      (tester) async {
        if (!(await tester.runAsync(loadRealFonts) ?? false)) return;
        final s = await openAuditScreen(
          tester,
          auditScreens.firstWhere((x) => x.name == name),
        );
        final tops = {
          for (final k in keys) tester.getRect(find.byKey(Key(k))).top,
        };
        await closeApp(tester, s);
        expect(tops, hasLength(1));
      },
    );
  }
}
