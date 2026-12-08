import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';
import 'package:hob_markdown_reader/ui/widgets/search_bar_overlay.dart';

void main() {
  group('SearchBarOverlay Widget Tests', () {
    Future<void> pumpBar(
      WidgetTester tester, {
      int matchCount = 4,
      int currentMatch = 2,
      ValueChanged<String>? onSearchChanged,
      VoidCallback? onNext,
      VoidCallback? onPrevious,
      VoidCallback? onClose,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: SearchBarOverlay(
              matchCount: matchCount,
              currentMatch: currentMatch,
              onSearchChanged: onSearchChanged ?? (_) {},
              onNext: onNext,
              onPrevious: onPrevious,
              onClose: onClose ?? () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows which match is current once there is a query', (
      WidgetTester tester,
    ) async {
      String currentQuery = '';
      await pumpBar(tester, onSearchChanged: (q) => currentQuery = q);

      expect(find.text('3 of 4'), findsNothing); // hidden until text entered
      await tester.enterText(find.byType(TextField), 'Markdown');
      await tester.pumpAndSettle();
      expect(currentQuery, 'Markdown');
      expect(find.text('3 of 4'), findsOneWidget);
      // The old clear button is gone; close is the only way out.
      expect(find.byTooltip('Clear search'), findsNothing);
    });

    testWidgets('says when nothing matches and disables the arrows', (
      WidgetTester tester,
    ) async {
      var steps = 0;
      await pumpBar(
        tester,
        matchCount: 0,
        currentMatch: -1,
        onNext: () => steps++,
        onPrevious: () => steps++,
      );
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      await tester.tap(find.byTooltip('Next match (⌘G)'));
      await tester.tap(find.byTooltip('Previous match (⇧⌘G)'));
      expect(steps, 0);
    });

    testWidgets('arrows, Return and Shift+Return step through matches', (
      WidgetTester tester,
    ) async {
      var next = 0;
      var previous = 0;
      var closed = false;
      await pumpBar(
        tester,
        onNext: () => next++,
        onPrevious: () => previous++,
        onClose: () => closed = true,
      );
      await tester.enterText(find.byType(TextField), 'Markdown');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Next match (⌘G)'));
      await tester.tap(find.byTooltip('Previous match (⇧⌘G)'));
      expect((next, previous), (1, 1));

      await tester.showKeyboard(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((next, previous), (2, 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect((next, previous), (2, 2));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(closed, isTrue);
      closed = false;
      await tester.tap(find.byTooltip('Close (Esc)'));
      expect(closed, isTrue);
    });
  });
}
