import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/services/file_open_service.dart';
import 'package:hob_markdown_reader/services/file_service.dart';
import 'package:hob_markdown_reader/services/markdown_parser_service.dart';
import 'package:hob_markdown_reader/state/reader_controller.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';
import 'package:hob_markdown_reader/ui/reader_screen.dart';
import 'package:hob_markdown_reader/ui/widgets/toc_sidebar.dart';
import 'package:hob_markdown_reader/ui/widgets/empty_state_view.dart';
import 'package:hob_markdown_reader/ui/widgets/help_panel.dart';
import 'package:hob_markdown_reader/ui/widgets/markdown_view.dart';
import 'package:hob_markdown_reader/ui/widgets/raw_markdown_view.dart';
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

      final headings = controller.currentDocument!.headings;
      expect(headings.length, greaterThan(2));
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
