import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/services/file_open_service.dart';
import 'package:hob_markdown_reader/services/file_service.dart';
import 'package:hob_markdown_reader/services/markdown_parser_service.dart';
import 'package:hob_markdown_reader/state/reader_controller.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';
import 'package:hob_markdown_reader/ui/search_style.dart';
import 'package:hob_markdown_reader/ui/reader_screen.dart';
import 'package:hob_markdown_reader/ui/widgets/toc_sidebar.dart';
import 'package:hob_markdown_reader/ui/widgets/empty_state_view.dart';
import 'package:hob_markdown_reader/ui/widgets/help_panel.dart';
import 'package:hob_markdown_reader/ui/widgets/markdown_view.dart';
import 'package:hob_markdown_reader/ui/widgets/raw_markdown_view.dart';
import 'package:hob_markdown_reader/ui/widgets/search_bar_overlay.dart';
import 'package:hob_markdown_reader/ui/widgets/split_view.dart';
import 'package:hob_markdown_reader/ui/widgets/unsaved_changes_dialog.dart';

void main() {
  group('MarkdownParserService Tests', () {
    test('extracts ATX headings correctly and ignores code blocks', () {
      const markdown = '''
# Heading 1
Intro text here.

```python
# This is a python comment, not a markdown heading
def foo():
    pass
```

## Subheading 2
Some more text.

### Nested Subheading 3 ###
Trailing hashes.
''';

      final headings = MarkdownParserService.extractHeadings(markdown);

      expect(headings.length, 3);
      expect(headings[0].level, 1);
      expect(headings[0].title, 'Heading 1');
      expect(headings[1].level, 2);
      expect(headings[1].title, 'Subheading 2');
      expect(headings[2].level, 3);
      expect(headings[2].title, 'Nested Subheading 3');
    });

    test('extracts Setext headings (=== and ---)', () {
      const markdown = '''
Setext Level 1
==============

Setext Level 2
--------------
''';

      final headings = MarkdownParserService.extractHeadings(markdown);

      expect(headings.length, 2);
      expect(headings[0].level, 1);
      expect(headings[0].title, 'Setext Level 1');
      expect(headings[1].level, 2);
      expect(headings[1].title, 'Setext Level 2');
    });

    test('calculates document metrics correctly', () {
      const content =
          'Hello world! This is a simple test document with ten words.';
      final words = MarkdownParserService.countWords(content);
      final chars = MarkdownParserService.countCharacters(content);
      final lines = MarkdownParserService.countLines(content);
      final readTime = MarkdownParserService.calculateReadingTimeMinutes(words);

      expect(words, 11);
      expect(chars, content.length);
      expect(lines, 1);
      expect(readTime, 11 / 200.0);
    });
  });

  group('ReaderController State Tests', () {
    late ReaderController controller;

    setUp(() {
      controller = ReaderController();
    });

    tearDown(() {
      controller.dispose();
    });

    test('initializes with sample guide document', () {
      expect(controller.currentDocument, isNotNull);
      expect(controller.currentDocument!.fileName, 'Welcome Guide.md');
      expect(controller.viewMode, ViewMode.rendered);
      expect(controller.textScaleFactor, 1.0);
      expect(controller.isSidebarOpen, true);
    });

    test('zoomIn, zoomOut, resetZoom update textScaleFactor within bounds', () {
      controller.zoomIn();
      expect(controller.textScaleFactor, closeTo(1.1, 0.001));

      controller.zoomOut();
      expect(controller.textScaleFactor, closeTo(1.0, 0.001));

      controller.zoomOut();
      expect(controller.textScaleFactor, closeTo(0.9, 0.001));

      controller.resetZoom();
      expect(controller.textScaleFactor, 1.0);
    });

    test('toggleTheme cycles through theme modes', () {
      expect(controller.themeMode, ThemeMode.system);
      controller.toggleTheme();
      expect(controller.themeMode, ThemeMode.dark);
      controller.toggleTheme();
      expect(controller.themeMode, ThemeMode.light);
      controller.toggleTheme();
      expect(controller.themeMode, ThemeMode.system);
    });

    test('setViewMode changes viewMode correctly', () {
      controller.setViewMode(ViewMode.split);
      expect(controller.viewMode, ViewMode.split);
      controller.setViewMode(ViewMode.source);
      expect(controller.viewMode, ViewMode.source);
      controller.setViewMode(ViewMode.rendered);
      expect(controller.viewMode, ViewMode.rendered);
    });

    test('clearDocument and loadSampleDocument work correctly', () {
      controller.clearDocument();
      expect(controller.currentDocument, isNull);
      expect(controller.hasDocument, false);

      controller.loadSampleDocument();
      expect(controller.currentDocument, isNotNull);
      expect(controller.hasDocument, true);
    });

    test('newDocument creates untitled document ready for editing', () {
      controller.newDocument();
      expect(controller.currentDocument, isNotNull);
      expect(controller.currentDocument!.fileName, 'Untitled.md');
      expect(controller.currentDocument!.path, isNull);
      expect(controller.isDirty, false);
      expect(controller.viewMode, ViewMode.split);
    });

    test('updateContent recalculates metrics and marks document dirty', () {
      expect(controller.isDirty, false);

      controller.updateContent(
        '# New Edited Heading\n\nThis is new content with six words.',
      );

      expect(controller.isDirty, true);
      expect(controller.currentDocument!.headings.length, 1);
      expect(
        controller.currentDocument!.headings.first.title,
        'New Edited Heading',
      );
      expect(controller.currentDocument!.wordCount, 10);
    });

    test('search query management', () {
      expect(controller.isSearching, false);
      controller.toggleSearching();
      expect(controller.isSearching, true);

      controller.setSearchQuery('Material');
      expect(controller.searchQuery, 'Material');

      controller.clearSearch();
      expect(controller.searchQuery, '');
      expect(controller.isSearching, false);
    });

    test('search steps through matches and wraps round', () {
      controller.updateContent('Cat cat\nnothing\nCAT and dog. cat?');
      controller.toggleSearching();
      controller.setSearchQuery('cat');
      expect(controller.searchMatches, [0, 4, 16, 29]);
      expect(controller.currentSearchMatch, 0);

      controller.nextSearchMatch();
      controller.nextSearchMatch();
      expect(controller.currentSearchMatch, 2);
      controller.nextSearchMatch();
      controller.nextSearchMatch();
      expect(controller.currentSearchMatch, 0, reason: 'wraps to the first');
      controller.previousSearchMatch();
      expect(controller.currentSearchMatch, 3, reason: 'wraps to the last');

      // An edit that removes matches keeps the current one in range.
      controller.updateContent('one cat');
      expect(controller.searchMatches, [4]);
      expect(controller.currentSearchMatch, 0);

      // A new query starts from its first match.
      controller.updateContent('a b a b');
      controller.setSearchQuery('b');
      controller.nextSearchMatch();
      expect(controller.currentSearchMatch, 1);
      controller.setSearchQuery('a');
      expect(controller.currentSearchMatch, 0);

      controller.setSearchQuery('zebra');
      expect(controller.searchMatches, isEmpty);
      expect(controller.currentSearchMatch, -1);
      controller.nextSearchMatch(); // nothing to step to
      expect(controller.currentSearchMatch, -1);
    });

    test('showHelpWindow, hideHelpWindow, and toggleHelpWindow manage help window state', () {
      expect(controller.isHelpWindowOpen, false);
      controller.showHelpWindow();
      expect(controller.isHelpWindowOpen, true);
      controller.hideHelpWindow();
      expect(controller.isHelpWindowOpen, false);
      controller.toggleHelpWindow();
      expect(controller.isHelpWindowOpen, true);
      controller.toggleHelpWindow();
      expect(controller.isHelpWindowOpen, false);
    });

    test('FileService loads welcome guide asset and builds document', () async {
      final fileService = FileService();
      final content = await fileService.loadWelcomeGuideContent();
      expect(content, contains('# ✨ House of Beor Markdown'));
      expect(content, contains('## ⌨️ macOS Keyboard Shortcuts'));

      final doc = fileService.getSampleDocument();
      expect(doc.fileName, 'Welcome Guide.md');
      expect(doc.content, contains('# ✨ House of Beor Markdown'));
      expect(doc.headings.isNotEmpty, true);
    });
  });

  group('Widget UI Tests', () {
    testWidgets('renders ReaderScreen with Material 3 and sample document', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = ReaderController();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Toolbar and Title
      expect(find.text('Welcome Guide.md'), findsOneWidget);
      expect(find.byType(MarkdownView), findsOneWidget);

      // Verify outline sidebar
      expect(find.text('Outline'), findsOneWidget);

      controller.dispose();
    });

    testWidgets('the outline highlights the heading in view as you scroll', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final controller = ReaderController();
      addTearDown(controller.dispose);
      final theme = AppTheme.lightTheme();

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Its own document, so the test doesn't depend on whether an earlier
      // test happened to load the Welcome Guide asset.
      final paragraph = List.filled(120, 'word').join(' ');
      controller.updateContent(
        [
          for (final title in ['Alpha', 'Beta', 'Gamma', 'Delta', 'Epsilon'])
            '## $title\n\n$paragraph\n\n$paragraph\n',
        ].join('\n'),
      );
      await tester.pumpAndSettle();

      final headings = controller.currentDocument!.headings;
      expect(headings.length, 5);
      List<String> highlighted() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(TocSidebar),
              matching: find.byType(Text),
            ),
          )
          .where((t) => t.style?.color == theme.colorScheme.primary)
          .map((t) => t.data!)
          .where((text) => !RegExp(r'^H\d$').hasMatch(text)) // level badges
          .toList();

      // At the top, the first heading is the one in view.
      expect(highlighted(), [headings.first.title]);

      // Scrolled to the end, a later heading takes over.
      await tester.drag(find.byType(MarkdownView), const Offset(0, -100000));
      await tester.pumpAndSettle();
      expect(highlighted(), hasLength(1));
      expect(highlighted().single, isNot(headings.first.title));

      // Picking a heading highlights it straight away.
      final target = headings[1];
      await tester.tap(
        find.descendant(
          of: find.byType(TocSidebar),
          matching: find.text(target.title),
        ),
      );
      await tester.pumpAndSettle();
      expect(highlighted(), [target.title]);
    });

    testWidgets('the outline scrolls the rendered view to the heading itself', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final controller = ReaderController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // One source line of text that wraps to many lines on screen, so a
      // heading's line number badly underestimates where it is rendered. A
      // heading inside a block quote has its own line numbering in the
      // parser and must not be confused with the top-level heading on line 1.
      final longParagraph = List.filled(400, 'word').join(' ');
      controller.updateContent(
        [
          '# Intro',
          '',
          '> # Intro',
          '',
          longParagraph,
          '',
          '## Middle',
          '',
          longParagraph,
          '',
          'Setext target',
          '-------------',
          '',
          'Short text.',
          '',
          '## Last',
          '',
          longParagraph,
          longParagraph,
        ].join('\n'),
      );
      await tester.pumpAndSettle();

      final view = find.byType(MarkdownView);
      Future<void> pick(String title) async {
        await tester.tap(
          find.descendant(
            of: find.byType(TocSidebar),
            matching: find.text(title),
          ),
        );
        await tester.pumpAndSettle();
      }

      double headingTop(String title) =>
          tester
              .getTopLeft(
                find
                    .descendant(
                      of: view,
                      matching: find.text(title, findRichText: true),
                    )
                    .first, // the top-level heading, not the quoted copy
              )
              .dy -
          tester.getTopLeft(view).dy;

      for (final title in ['Setext target', 'Middle', 'Last', 'Intro']) {
        await pick(title);
        expect(
          headingTop(title),
          inInclusiveRange(0, 60),
          reason: '"$title" should be at the top of the view',
        );
      }
    });

    testWidgets('the outline scrolls the source view to the heading itself', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final controller = ReaderController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Long lines wrap in the editor, and a scroll position's share of the
      // document lags a line's share by up to a screen, so neither counting
      // lines nor that share puts a heading at the top.
      final longLine = List.filled(80, 'word').join(' ');
      final lines = <String>[
        '# First',
        for (var i = 0; i < 40; i++) i.isEven ? longLine : 'short',
        '## Second',
        for (var i = 0; i < 40; i++) 'line $i',
        '## Third',
        for (var i = 0; i < 40; i++) 'line $i',
        '## Fourth',
        for (var i = 0; i < 30; i++) 'line $i',
      ];
      controller.updateContent(lines.join('\n'));
      controller.setViewMode(ViewMode.source);
      await tester.pumpAndSettle();

      final view = find.byType(RawMarkdownView);
      final editable = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      double lineTop(String heading) {
        final offset = controller.currentDocument!.content.indexOf(heading);
        final rect = editable.getLocalRectForCaret(
          TextPosition(offset: offset),
        );
        return editable.localToGlobal(rect.topLeft).dy -
            tester.getTopLeft(view).dy;
      }

      for (final title in ['Third', 'Second', 'Fourth', 'First']) {
        await tester.tap(
          find.descendant(
            of: find.byType(TocSidebar),
            matching: find.text(title),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          lineTop('#' * (title == 'First' ? 1 : 2) + ' $title'),
          inInclusiveRange(0, 60),
          reason: '"$title" should be at the top of the view',
        );
      }
    });

    group('search', () {
      // "needle" sits on lines far apart, between long wrapping paragraphs,
      // so every match needs a scroll to be seen.
      final longText = List.filled(90, 'word').join(' ');
      final lines = <String>[
        '# Start',
        for (var i = 0; i < 4; i++) ...[
          '',
          for (var j = 0; j < 6; j++) ...[longText, ''],
          'N$i has a needle in it.',
        ],
        '',
        longText,
      ];
      final content = lines.join('\n');

      Future<ReaderController> openWithSearch(
        WidgetTester tester,
        ViewMode mode,
      ) async {
        tester.view.physicalSize = const Size(1400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final controller = ReaderController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: ReaderScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        controller.updateContent(content);
        controller.setViewMode(mode);
        controller.toggleSearching();
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(SearchBarOverlay),
            matching: find.byType(TextField),
          ),
          'needle',
        );
        await tester.pumpAndSettle();
        return controller;
      }

      Future<void> next(WidgetTester tester) async {
        await tester.tap(find.byTooltip('Next match (⌘G)'));
        await tester.pumpAndSettle();
      }

      Future<void> previous(WidgetTester tester) async {
        await tester.tap(find.byTooltip('Previous match (⇧⌘G)'));
        await tester.pumpAndSettle();
      }

      bool inView(WidgetTester tester, Finder view, double y) {
        final rect = tester.getRect(view);
        return y >= rect.top && y <= rect.bottom - 20;
      }

      double sourceLineY(WidgetTester tester, int match) {
        final offset = content.indexOf('N$match has');
        final editable = tester
            .state<EditableTextState>(
              find.descendant(
                of: find.byType(RawMarkdownView),
                matching: find.byType(EditableText),
              ),
            )
            .renderEditable;
        final rect = editable.getLocalRectForCaret(
          TextPosition(offset: offset),
        );
        return editable.localToGlobal(rect.topLeft).dy;
      }

      double renderedY(WidgetTester tester, int match) => tester
          .getTopLeft(
            find
                .descendant(
                  of: find.byType(MarkdownView),
                  matching: find.textContaining(
                    'N$match has',
                    findRichText: true,
                  ),
                )
                .first,
          )
          .dy;

      testWidgets('source view scrolls to each match', (tester) async {
        await openWithSearch(tester, ViewMode.source);
        final view = find.byType(RawMarkdownView);
        expect(find.text('1 of 4'), findsOneWidget);
        expect(inView(tester, view, sourceLineY(tester, 0)), isTrue);
        await next(tester);
        await next(tester);
        expect(find.text('3 of 4'), findsOneWidget);
        expect(inView(tester, view, sourceLineY(tester, 2)), isTrue);
        await previous(tester);
        expect(inView(tester, view, sourceLineY(tester, 1)), isTrue);
      });

      testWidgets('rendered view scrolls to each match', (tester) async {
        await openWithSearch(tester, ViewMode.rendered);
        final view = find.byType(MarkdownView);
        expect(inView(tester, view, renderedY(tester, 0)), isTrue);
        await next(tester);
        await next(tester);
        await next(tester);
        expect(find.text('4 of 4'), findsOneWidget);
        expect(inView(tester, view, renderedY(tester, 3)), isTrue);
        await next(tester); // wraps round to the first
        expect(find.text('1 of 4'), findsOneWidget);
        expect(inView(tester, view, renderedY(tester, 0)), isTrue);
      });

      testWidgets('split view shows the match in both panes', (tester) async {
        await openWithSearch(tester, ViewMode.split);
        await next(tester);
        await next(tester);
        expect(
          inView(tester, find.byType(RawMarkdownView), sourceLineY(tester, 2)),
          isTrue,
        );
        expect(
          inView(tester, find.byType(MarkdownView), renderedY(tester, 2)),
          isTrue,
        );
      });

      testWidgets('the source view highlights matches, the current one more', (
        tester,
      ) async {
        await openWithSearch(tester, ViewMode.source);
        await next(tester);
        final field = find.descendant(
          of: find.byType(RawMarkdownView),
          matching: find.byType(EditableText),
        );
        Color? backgroundOf(String needleLine) {
          final span = tester
              .widget<EditableText>(field)
              .controller
              .buildTextSpan(
                context: tester.element(field),
                withComposing: false,
              );
          final start = content.indexOf('needle', content.indexOf(needleLine));
          var at = 0;
          Color? found;
          span.visitChildren((child) {
            final text = (child as TextSpan).text ?? '';
            if (start >= at && start < at + text.length) {
              found = child.style?.backgroundColor;
              return false;
            }
            at += text.length;
            return true;
          });
          return found;
        }

        expect(
          backgroundOf('N1 has'),
          searchMatchColor(Brightness.light, current: true),
        );
        expect(
          backgroundOf('N0 has'),
          searchMatchColor(Brightness.light, current: false),
        );

        await tester.tap(find.byTooltip('Close (Esc)'));
        await tester.pumpAndSettle();
        expect(backgroundOf('N1 has'), isNull);
      });

      testWidgets(
        'the rendered view highlights matches, the current one more',
        (tester) async {
          await openWithSearch(tester, ViewMode.rendered);
          await next(tester);
          RenderObject highlighter(String text) => tester.renderObject(
            find
                .ancestor(
                  of: find
                      .descendant(
                        of: find.byType(MarkdownView),
                        matching: find.textContaining(text, findRichText: true),
                      )
                      .first,
                  matching: find.byWidgetPredicate(
                    (w) => w.runtimeType.toString() == '_MatchHighlights',
                  ),
                )
                .first,
          );
          final strong = searchMatchColor(Brightness.light, current: true);
          final normal = searchMatchColor(Brightness.light, current: false);
          expect(highlighter('N1 has'), paints..rect(color: strong));
          expect(highlighter('N1 has'), isNot(paints..rect(color: normal)));

          await previous(tester);
          expect(highlighter('N0 has'), paints..rect(color: strong));
          // N1 is no longer current, and may have scrolled out of the list.
          final n1 = find.descendant(
            of: find.byType(MarkdownView),
            matching: find.textContaining('N1 has', findRichText: true),
          );
          if (n1.evaluate().isNotEmpty) {
            expect(highlighter('N1 has'), isNot(paints..rect(color: strong)));
          }
        },
      );

      testWidgets('Cmd+G and Shift+Cmd+G step through matches', (tester) async {
        final controller = await openWithSearch(tester, ViewMode.source);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
        expect(controller.currentSearchMatch, 1);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
        expect(controller.currentSearchMatch, 0);
      });
    });

    group('split view', () {
      // Blocks of very different heights in the two panes: headings render
      // larger, long paragraphs wrap differently, and code is set smaller.
      // Each block carries a token so it can be found in both panes.
      final longText = List.filled(70, 'word').join(' ');
      final blocks = <List<String>>[
        for (var i = 0; i < 60; i++)
          if (i % 10 == 0)
            ['## B${i.toString().padLeft(3, '0')} Section']
          else if (i == 25)
            [
              '```',
              'B025 code line',
              for (var j = 0; j < 8; j++) 'x = $j',
              '```',
            ]
          else if (i % 3 == 0)
            ['B${i.toString().padLeft(3, '0')} $longText']
          else
            ['B${i.toString().padLeft(3, '0')} short text.'],
      ];
      String token(int block) => 'B${block.toString().padLeft(3, '0')}';
      final content = blocks.map((b) => b.join('\n')).join('\n\n');

      // Zero-based first line of each block.
      final starts = <int>[];
      var lineIndex = 0;
      for (final block in blocks) {
        starts.add(lineIndex);
        lineIndex += block.length + 1;
      }

      Future<ReaderController> openSplit(WidgetTester tester) async {
        tester.view.physicalSize = const Size(1400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final controller = ReaderController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: ReaderScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        controller.updateContent(content);
        controller.setViewMode(ViewMode.split);
        await tester.pumpAndSettle();
        return controller;
      }

      final source = find.byType(RawMarkdownView);
      final rendered = find.byType(MarkdownView);

      RenderEditable editable(WidgetTester tester) => tester
          .state<EditableTextState>(
            find.descendant(of: source, matching: find.byType(EditableText)),
          )
          .renderEditable;

      double sourceLineTop(WidgetTester tester, int line) {
        final offset = content
            .split('\n')
            .take(line)
            .fold<int>(0, (sum, text) => sum + text.length + 1);
        final box = editable(tester);
        final rect = box.getLocalRectForCaret(TextPosition(offset: offset));
        return box.localToGlobal(rect.topLeft).dy;
      }

      Rect renderedBlock(WidgetTester tester, int block) => tester.getRect(
        find
            .descendant(
              of: rendered,
              matching: find.textContaining(token(block), findRichText: true),
            )
            .first,
      );

      // The point both panes line up on: a little below the top, where the
      // outline puts headings.
      const margin = 16.0;

      /// The block (or the gap after it) at the top of the source pane must
      /// be the one at the top of the rendered pane.
      void expectPanesAligned(WidgetTester tester) {
        final sourceY = tester.getTopLeft(source).dy + margin;
        final renderedY = tester.getTopLeft(rendered).dy + margin;
        final lines = content.split('\n');
        var line = 0;
        while (line + 1 < lines.length &&
            sourceLineTop(tester, line + 1) <= sourceY) {
          line++;
        }
        var block = 0;
        while (block + 1 < starts.length && starts[block + 1] <= line) {
          block++;
        }
        final inGap = line >= starts[block] + blocks[block].length;
        final rect = renderedBlock(tester, block);
        if (inGap) {
          final next = renderedBlock(tester, block + 1);
          expect(
            renderedY,
            inInclusiveRange(rect.bottom - 2, next.top + 2),
            reason: 'the gap after ${token(block)} should be at the top',
          );
        } else {
          expect(
            renderedY,
            inInclusiveRange(rect.top - 2, rect.bottom + 2),
            reason: '${token(block)} should be at the top of both panes',
          );
        }
      }

      Future<void> wheel(WidgetTester tester, Finder pane, double dy) async {
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        final at = tester.getCenter(pane);
        await tester.sendEventToBinding(pointer.hover(at));
        await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
        await tester.pumpAndSettle();
      }

      testWidgets('the outline scrolls both panes to the heading', (
        WidgetTester tester,
      ) async {
        await openSplit(tester);
        for (final block in [40, 10, 50, 0]) {
          await tester.tap(
            find.descendant(
              of: find.byType(TocSidebar),
              matching: find.text('${token(block)} Section'),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            sourceLineTop(tester, starts[block]) - tester.getTopLeft(source).dy,
            inInclusiveRange(0, 60),
            reason: '${token(block)} should be at the top of the source pane',
          );
          expect(
            renderedBlock(tester, block).top - tester.getTopLeft(rendered).dy,
            inInclusiveRange(0, 60),
            reason: '${token(block)} should be at the top of the rendered pane',
          );
        }
      });

      testWidgets('the rendered pane follows the source pane', (
        WidgetTester tester,
      ) async {
        await openSplit(tester);
        for (final dy in [900.0, 1300.0, 700.0, -1100.0, 2100.0]) {
          await wheel(tester, source, dy);
          expectPanesAligned(tester);
        }
      });

      testWidgets('the source pane follows the rendered pane', (
        WidgetTester tester,
      ) async {
        await openSplit(tester);
        for (final dy in [900.0, 1700.0, 500.0, -1200.0, 2600.0]) {
          await wheel(tester, rendered, dy);
          expectPanesAligned(tester);
        }
      });

      testWidgets('both panes reach the top and the end together', (
        WidgetTester tester,
      ) async {
        await openSplit(tester);
        ScrollPosition positionIn(Finder pane) => tester
            .state<ScrollableState>(
              find
                  .descendant(of: pane, matching: find.byType(Scrollable))
                  .first,
            )
            .position;

        await wheel(tester, rendered, 100000);
        expect(positionIn(rendered).extentAfter, 0);
        expect(positionIn(source).extentAfter, lessThan(1));

        await wheel(tester, source, -100000);
        expect(positionIn(source).pixels, 0);
        expect(positionIn(rendered).pixels, 0);
      });
    });

    testWidgets('switches to Split and Source views', (
      WidgetTester tester,
    ) async {
      final controller = ReaderController();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Split View
      controller.setViewMode(ViewMode.split);
      await tester.pumpAndSettle();
      expect(find.byType(SplitView), findsOneWidget);

      // Switch to Source View
      controller.setViewMode(ViewMode.source);
      await tester.pumpAndSettle();
      expect(find.byType(RawMarkdownView), findsOneWidget);

      controller.dispose();
    });

    testWidgets('shows EmptyStateView when no document is open', (
      WidgetTester tester,
    ) async {
      final controller = ReaderController();
      controller.clearDocument();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: ReaderScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(EmptyStateView), findsOneWidget);
      expect(find.text('No Markdown File Open'), findsOneWidget);
      expect(find.text('New File'), findsOneWidget);
      expect(find.text('Open File'), findsOneWidget);
      expect(find.text('Welcome Guide'), findsOneWidget);

      controller.dispose();
    });

    testWidgets(
      'shows and closes HelpPanel without replacing active document',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = ReaderController();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: ReaderScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(controller.isHelpWindowOpen, false);

        // Open Help window
        controller.showHelpWindow();
        await tester.pumpAndSettle();

        expect(find.byType(HelpPanel), findsOneWidget);
        expect(find.text('Welcome Guide & Shortcuts'), findsOneWidget);

        // Active document remains open and intact underneath
        expect(controller.currentDocument, isNotNull);
        expect(controller.currentDocument!.fileName, 'Welcome Guide.md');

        // Close help panel via close button
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        expect(controller.isHelpWindowOpen, false);
        expect(controller.currentDocument, isNotNull);

        controller.dispose();
      },
    );
  });

  group('ReaderController File Opening & ViewMode Tests', () {
    late Directory tempDir;
    late File testFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('md_test_');
      testFile = File('${tempDir.path}/sample.md');
      await testFile.writeAsString('# Temp Markdown File\n\nContent here.');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('openFile sets viewMode to rendered even if previously in split or source mode', () async {
      final controller = ReaderController();
      controller.setViewMode(ViewMode.source);
      expect(controller.viewMode, ViewMode.source);

      await controller.openFile(testFile.path);

      expect(controller.currentDocument, isNotNull);
      expect(controller.currentDocument!.fileName, 'sample.md');
      expect(controller.viewMode, ViewMode.rendered);
      controller.dispose();
    });

    test('reloadCurrentFile preserves current viewMode', () async {
      final controller = ReaderController();
      await controller.openFile(testFile.path);
      controller.setViewMode(ViewMode.split);

      await controller.reloadCurrentFile();

      expect(controller.viewMode, ViewMode.split);
      controller.dispose();
    });

    test('initialization with valid initialFilePath loads file in ViewMode.rendered', () async {
      final controller = ReaderController(initialFilePath: testFile.path);

      // Give async openFile time to complete
      var attempts = 0;
      while (controller.isLoading && attempts < 50) {
        await Future.delayed(const Duration(milliseconds: 20));
        attempts++;
      }

      expect(controller.currentDocument, isNotNull);
      expect(controller.currentDocument!.fileName, 'sample.md');
      expect(controller.viewMode, ViewMode.rendered);
      controller.dispose();
    });

    test('initialization with invalid file path falls back to sample document and sets error', () async {
      final controller = ReaderController(
        initialFilePath: '/non/existent/file.md',
      );

      var attempts = 0;
      while (controller.isLoading && attempts < 50) {
        await Future.delayed(const Duration(milliseconds: 20));
        attempts++;
      }

      expect(controller.currentDocument, isNotNull);
      expect(controller.currentDocument!.fileName, 'Welcome Guide.md');
      expect(controller.errorMessage, contains('Failed to load file'));
      controller.dispose();
    });
  });

  group('FileOpenService Platform Channel Tests', () {
    const channel = MethodChannel('com.hob.markdown/file_open');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      FileOpenService.resetListenerForTesting();
    });

    test('getInitialFile returns path from platform channel', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
            if (methodCall.method == 'getInitialFile') {
              return '/path/to/finder/file.md';
            }
            return null;
          });

      final result = await FileOpenService.getInitialFile();
      expect(result, '/path/to/finder/file.md');
    });

    test(
      'getInitialFile returns null when channel returns null or whitespace',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
              return '   ';
            });

        final result = await FileOpenService.getInitialFile();
        expect(result, isNull);
      },
    );

    test(
      'setFileOpenListener triggers callback on onFileOpened method call',
      () async {
        String? openedPath;
        FileOpenService.setFileOpenListener((filePath) {
          openedPath = filePath;
        });

        // Simulate native platform sending onFileOpened
        const codec = StandardMethodCodec();
        final data = codec.encodeMethodCall(
          const MethodCall('onFileOpened', '/users/docs/warm_start.md'),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage('com.hob.markdown/file_open', data, (_) {});

        expect(openedPath, '/users/docs/warm_start.md');
      },
    );
  });

  group('UnsavedChangesDialog Tests', () {
    testWidgets('shows document names and returns appropriate actions', (
      WidgetTester tester,
    ) async {
      UnsavedChangesAction? chosenAction;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    chosenAction = await UnsavedChangesDialog.show(
                      context,
                      currentDocumentName: 'ActiveDoc.md',
                      newDocumentName: 'IncomingDoc.md',
                    );
                  },
                  child: const Text('Trigger Dialog'),
                ),
              );
            },
          ),
        ),
      );

      // Open dialog
      await tester.tap(find.text('Trigger Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Unsaved Changes'), findsOneWidget);
      expect(find.textContaining('ActiveDoc.md'), findsOneWidget);
      expect(find.textContaining('IncomingDoc.md'), findsOneWidget);

      // Tap Cancel
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(chosenAction, UnsavedChangesAction.cancel);

      // Open again and tap Discard Changes
      await tester.tap(find.text('Trigger Dialog'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard Changes'));
      await tester.pumpAndSettle();
      expect(chosenAction, UnsavedChangesAction.discard);

      // Open again and tap Save
      await tester.tap(find.text('Trigger Dialog'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(chosenAction, UnsavedChangesAction.save);
    });
  });
}
