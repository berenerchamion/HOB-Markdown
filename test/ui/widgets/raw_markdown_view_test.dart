import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/models/document_model.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';
import 'package:hob_markdown_reader/ui/widgets/raw_markdown_view.dart';

/// The line-number gutter is painted on a canvas (a CustomPaint), not built
/// from Text widgets, so `find.text('1')` can't see it. Instead, check what the
/// gutter actually paints: one label per logical line.
void expectGutterLabels(WidgetTester tester, int count) {
  final gutter = tester.renderObject(
    find.byKey(const ValueKey('line-number-gutter')),
  );
  expect(gutter, paintsExactlyCountTimes(#drawParagraph, count));
}

void main() {
  group('RawMarkdownView Widget Tests', () {
    testWidgets('Tab indents and Shift+Tab outdents instead of moving focus', (
      WidgetTester tester,
    ) async {
      final doc = DocumentModel(
        path: '/test/tab.md',
        fileName: 'tab.md',
        content: 'ab',
        byteSize: 2,
        headings: const [],
        wordCount: 1,
        charCount: 2,
        lineCount: 1,
        readingTimeMinutes: 0.1,
      );
      String? changed;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(
              document: doc,
              scaleFactor: 1.0,
              onChanged: (text) => changed = text,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(TextField));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      field.controller!.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(
        const Duration(milliseconds: 200),
      ); // onChanged debounce

      expect(field.controller!.text, 'a  b');
      expect(field.controller!.selection.baseOffset, 3);
      expect(field.focusNode!.hasFocus, isTrue);
      expect(changed, 'a  b');

      // Shift+Tab takes the indent back off and keeps focus.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(field.controller!.text, 'a  b'); // not at the line start
      field.controller!.text = '  ab';
      field.controller!.selection = const TextSelection.collapsed(offset: 2);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(field.controller!.text, 'ab');
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.pump(const Duration(seconds: 6)); // review resume timer
    });

    testWidgets('Return continues a list and Tab nests it in the editor', (
      WidgetTester tester,
    ) async {
      final doc = DocumentModel(
        path: '/test/list.md',
        fileName: 'list.md',
        content: '- one',
        byteSize: 5,
        headings: const [],
        wordCount: 1,
        charCount: 5,
        lineCount: 1,
        readingTimeMinutes: 0.1,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(document: doc, scaleFactor: 1.0),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      final controller = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      controller.selection = const TextSelection.collapsed(offset: 5);
      await tester.pump();

      // The text field reports a typed newline; the editor turns it into a
      // new list item.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '- one\n',
          selection: TextSelection.collapsed(offset: 6),
        ),
      );
      await tester.pump();
      expect(controller.text, '- one\n- ');

      // Tab on the new item nests it under "one".
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(controller.text, '- one\n  - ');
      expect(controller.selection.baseOffset, controller.text.length);

      // Shift+Tab brings it back out.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(controller.text, '- one\n- ');
      await tester.pump(const Duration(seconds: 6)); // review resume timer
    });

    testWidgets('renders line numbers gutter and text editor', (
      WidgetTester tester,
    ) async {
      final doc = DocumentModel(
        path: '/test/lines.md',
        fileName: 'lines.md',
        content: 'Line 1\nLine 2\nLine 3',
        byteSize: 20,
        headings: const [],
        wordCount: 6,
        charCount: 20,
        lineCount: 3,
        readingTimeMinutes: 0.1,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(document: doc, scaleFactor: 1.0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectGutterLabels(tester, 3);
      expect(find.text('Line 1\nLine 2\nLine 3'), findsOneWidget);
    });

    testWidgets('a wrapped line still gets exactly one number', (
      WidgetTester tester,
    ) async {
      // Narrow window so the long line below has to wrap onto several rows.
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final longLine = List.filled(60, 'word').join(' ');
      final doc = DocumentModel(
        path: '/test/wrap.md',
        fileName: 'wrap.md',
        content: 'short\n$longLine\nend',
        byteSize: 300,
        headings: const [],
        wordCount: 62,
        charCount: 300,
        lineCount: 3,
        readingTimeMinutes: 0.1,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(document: doc, scaleFactor: 1.0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Three logical lines, however many visual rows the middle one takes.
      expectGutterLabels(tester, 3);
    });

    testWidgets('editing text calls onChanged after debounce', (
      WidgetTester tester,
    ) async {
      final doc = DocumentModel(
        path: '/test/edit.md',
        fileName: 'edit.md',
        content: '# Original',
        byteSize: 10,
        headings: const [],
        wordCount: 2,
        charCount: 10,
        lineCount: 1,
        readingTimeMinutes: 0.1,
      );

      String? lastChangedText;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(
              document: doc,
              scaleFactor: 1.0,
              onChanged: (text) => lastChangedText = text,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter new text
      await tester.enterText(find.byType(TextField), '# New Text');

      // Before debounce fires
      expect(lastChangedText, isNull);

      // Advance debounce timer (150ms)
      await tester.pump(const Duration(milliseconds: 200));

      expect(lastChangedText, '# New Text');
    });

    testWidgets('Copy All copies text to clipboard and toggles button label', (
      WidgetTester tester,
    ) async {
      String? copiedClipboardText;

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall methodCall) async {
          if (methodCall.method == 'Clipboard.setData') {
            final Map<dynamic, dynamic> args =
                methodCall.arguments as Map<dynamic, dynamic>;
            copiedClipboardText = args['text'] as String?;
            return null;
          }
          return null;
        },
      );

      final doc = DocumentModel(
        path: '/test/copy.md',
        fileName: 'copy.md',
        content: '# Copy Me',
        byteSize: 9,
        headings: const [],
        wordCount: 2,
        charCount: 9,
        lineCount: 1,
        readingTimeMinutes: 0.1,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: RawMarkdownView(document: doc, scaleFactor: 1.0),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final copyAllButton = find.text('Copy All');
      expect(copyAllButton, findsOneWidget);

      await tester.tap(copyAllButton);
      await tester.pumpAndSettle();

      expect(find.text('Copied'), findsOneWidget);
      expect(copiedClipboardText, '# Copy Me');

      // Advance timer for 2 seconds
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Copied'), findsNothing);
      expect(find.text('Copy All'), findsOneWidget);
    });

    testWidgets(
      'didUpdateWidget updates text when document changes with a new path',
      (WidgetTester tester) async {
        final doc1 = DocumentModel(
          path: '/test/file1.md',
          fileName: 'file1.md',
          content: 'Content 1',
          byteSize: 9,
          headings: const [],
          wordCount: 2,
          charCount: 9,
          lineCount: 1,
          readingTimeMinutes: 0.1,
        );

        final doc2 = DocumentModel(
          path: '/test/file2.md',
          fileName: 'file2.md',
          content: 'Line A\nLine B',
          byteSize: 13,
          headings: const [],
          wordCount: 4,
          charCount: 13,
          lineCount: 2,
          readingTimeMinutes: 0.1,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: RawMarkdownView(document: doc1, scaleFactor: 1.0),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Content 1'), findsOneWidget);
        expectGutterLabels(tester, 1);

        // Rebuild with doc2
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: RawMarkdownView(document: doc2, scaleFactor: 1.0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Line A\nLine B'), findsOneWidget);
        expectGutterLabels(tester, 2);
      },
    );
  });
}
