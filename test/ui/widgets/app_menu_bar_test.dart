import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/models/document_model.dart';
import 'package:hob_markdown_reader/state/reader_controller.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';
import 'package:hob_markdown_reader/ui/widgets/app_menu_bar.dart';
import 'package:hob_markdown_reader/ui/widgets/markdown_view.dart';
import 'package:hob_markdown_reader/ui/widgets/raw_markdown_view.dart';

void main() {
  group('Edit menu', () {
    String? clipboard;

    setUp(() {
      clipboard = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            switch (call.method) {
              case 'Clipboard.setData':
                clipboard = (call.arguments as Map)['text'] as String?;
                return null;
              case 'Clipboard.getData':
                return clipboard == null ? null : {'text': clipboard};
              case 'Clipboard.hasStrings':
                return {'value': clipboard != null};
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    DocumentModel doc(String content) => DocumentModel(
      fileName: 'edit.md',
      content: content,
      byteSize: content.length,
      headings: const [],
      wordCount: 0,
      charCount: content.length,
      lineCount: 1,
      readingTimeMinutes: 0,
    );

    Future<ReaderController> pumpWith(WidgetTester tester, Widget body) async {
      final controller = ReaderController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: AppMenuBar(
            controller: controller,
            child: Scaffold(body: body),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    PlatformMenuItem item(WidgetTester tester, String label) {
      final bar = tester.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
      final edit = bar.menus.whereType<PlatformMenu>().firstWhere(
        (m) => m.label == 'Edit',
      );
      Iterable<PlatformMenuItem> flatten(List<PlatformMenuItem> items) => items
          .expand((i) => i is PlatformMenuItemGroup ? flatten(i.members) : [i]);
      return flatten(edit.menus).firstWhere((i) => i.label == label);
    }

    Future<void> choose(WidgetTester tester, String label) async {
      item(tester, label).onSelected!();
      await tester.pumpAndSettle();
    }

    testWidgets('has the standard items and macOS shortcuts', (tester) async {
      await pumpWith(tester, const SizedBox());
      for (final (label, key, shift) in [
        ('Undo', LogicalKeyboardKey.keyZ, false),
        ('Redo', LogicalKeyboardKey.keyZ, true),
        ('Cut', LogicalKeyboardKey.keyX, false),
        ('Copy', LogicalKeyboardKey.keyC, false),
        ('Paste', LogicalKeyboardKey.keyV, false),
        ('Select All', LogicalKeyboardKey.keyA, false),
      ]) {
        final shortcut = item(tester, label).shortcut as SingleActivator;
        expect(shortcut.trigger, key, reason: label);
        expect(shortcut.meta, isTrue, reason: label);
        expect(shortcut.shift, shift, reason: label);
      }
    });

    testWidgets('works on the source editor', (tester) async {
      final edits = <String>[];
      await pumpWith(
        tester,
        RawMarkdownView(
          document: doc('Hello world'),
          scaleFactor: 1,
          onChanged: edits.add,
        ),
      );
      await tester.tap(find.byType(EditableText));
      await tester.pumpAndSettle();
      final field = tester.state<EditableTextState>(find.byType(EditableText));
      String text() => field.textEditingValue.text;

      await choose(tester, 'Select All');
      expect(field.textEditingValue.selection.textInside(text()), text());

      await choose(tester, 'Copy');
      expect(clipboard, 'Hello world');

      await choose(tester, 'Cut');
      expect(clipboard, 'Hello world');
      expect(text(), '');

      await choose(tester, 'Paste');
      await choose(tester, 'Paste');
      expect(text(), 'Hello worldHello world');

      // Typing history is grouped over a short delay before undo sees it.
      await tester.pump(const Duration(seconds: 1));
      await choose(tester, 'Undo');
      expect(text(), isNot('Hello worldHello world'));
      await choose(tester, 'Redo');
      expect(text(), 'Hello worldHello world');
    });

    testWidgets('Select All and Copy work on the rendered view', (
      tester,
    ) async {
      await pumpWith(
        tester,
        MarkdownView(
          document: doc('# Title\n\nSome rendered text.'),
          scaleFactor: 1,
          scrollController: ScrollController(),
        ),
      );
      // Clicking the text gives the selection area keyboard focus.
      await tester.tap(
        find.textContaining('Some rendered', findRichText: true),
      );
      await tester.pumpAndSettle();

      await choose(tester, 'Select All');
      await choose(tester, 'Copy');
      expect(clipboard, contains('Title'));
      expect(clipboard, contains('Some rendered text.'));
    });

    testWidgets('does nothing when nothing has focus', (tester) async {
      await pumpWith(tester, const SizedBox());
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await choose(tester, 'Copy');
      await choose(tester, 'Paste');
      expect(clipboard, isNull);
    });
  });
}
