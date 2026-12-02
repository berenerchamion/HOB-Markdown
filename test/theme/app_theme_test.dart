import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/theme/app_theme.dart';

void main() {
  test('both themes use the bundled Inter family for all text', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      expect(theme.textTheme.bodyMedium?.fontFamily, AppTheme.uiFontFamily);
      expect(theme.textTheme.titleSmall?.fontFamily, AppTheme.uiFontFamily);
    }
  });

  test('themes are built once and reused', () {
    // Rebuilding them on every controller change cost ~25 ms and made the
    // rendered Markdown re-parse, because a new ThemeData counts as a change.
    expect(identical(AppTheme.lightTheme(), AppTheme.lightTheme()), isTrue);
    expect(identical(AppTheme.darkTheme(), AppTheme.darkTheme()), isTrue);
  });

  test('code style uses the bundled JetBrains Mono family', () {
    expect(AppTheme.codeStyle().fontFamily, AppTheme.codeFontFamily);
  });

  testWidgets('markdown headings are semibold', (tester) async {
    late final MarkdownStyleSheet sheet;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) {
            sheet = AppTheme.markdownStyleSheet(context, scaleFactor: 1);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(sheet.h1?.fontWeight, FontWeight.w600);
    expect(sheet.h2?.fontWeight, FontWeight.w600);
    expect(sheet.code?.fontFamily, AppTheme.codeFontFamily);
  });

  // flutter_markdown_plus fills unset styles from the old Material Theme,
  // which it can't see under material_ui, so it falls back to the default
  // light theme. These styles must come from our theme instead.
  testWidgets('markdown style sheet sets theme-derived styles itself', (
    tester,
  ) async {
    late MarkdownStyleSheet sheet;
    late ColorScheme colorScheme;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) {
            colorScheme = Theme.of(context).colorScheme;
            sheet = AppTheme.markdownStyleSheet(context, scaleFactor: 1);
            return const SizedBox();
          },
        ),
      ),
    );
    final codeblock = sheet.codeblockDecoration;
    expect(codeblock, isA<BoxDecoration>());
    expect((codeblock! as BoxDecoration).color, isNull);
    expect(sheet.codeblockPadding, isNotNull);
    expect(sheet.checkbox?.color, colorScheme.primary);
    expect(sheet.img?.color, isNotNull);
  });
}
