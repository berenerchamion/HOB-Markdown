import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hob_markdown_reader/ui/widgets/editor_lists.dart';

/// Text with a `|` marking the cursor.
TextEditingValue at(String marked) {
  final i = marked.indexOf('|');
  return TextEditingValue(
    text: marked.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: i),
  );
}

/// The result as text with a `|` at the cursor, for readable expectations.
String show(TextEditingValue v) =>
    v.text.replaceRange(v.selection.baseOffset, v.selection.baseOffset, '|');

/// Presses Return: what the text field would produce, run through the
/// formatter.
String enter(String marked) {
  final old = at(marked);
  final o = old.selection.baseOffset;
  final typed = TextEditingValue(
    text: old.text.replaceRange(o, o, '\n'),
    selection: TextSelection.collapsed(offset: o + 1),
  );
  return show(ListContinuationFormatter().formatEditUpdate(old, typed));
}

String? tab(String marked) {
  final r = indentListItem(at(marked));
  return r == null ? null : show(r);
}

String? shiftTab(String marked) {
  final r = outdentListItem(at(marked));
  return r == null ? null : show(r);
}

void main() {
  group('Return', () {
    test('continues a bullet list', () {
      expect(enter('- one|'), '- one\n- |');
      expect(enter('* one|'), '* one\n* |');
      expect(enter('+ one|'), '+ one\n+ |');
    });

    test('numbers the next ordered item', () {
      expect(enter('1. one|'), '1. one\n2. |');
      expect(enter('9) nine|'), '9) nine\n10) |');
    });

    test('keeps the indent of a nested item', () {
      expect(enter('- a\n  - b|'), '- a\n  - b\n  - |');
      expect(enter('1. a\n   - b|'), '1. a\n   - b\n   - |');
    });

    test('starts task items unchecked', () {
      expect(enter('- [x] done|'), '- [x] done\n- [ ] |');
      expect(enter('- [ ] todo|'), '- [ ] todo\n- [ ] |');
    });

    test('splits an item when the cursor is mid-line', () {
      expect(enter('- one|two'), '- one\n- |two');
    });

    test('ends the list on an empty top-level item', () {
      expect(enter('- one\n- |'), '- one\n|');
      expect(enter('1. one\n2. |'), '1. one\n|');
    });

    test('an empty nested item steps out one level', () {
      expect(enter('- a\n  - b\n  - |'), '- a\n  - b\n- |');
      expect(enter('1. a\n   - b\n   - |'), '1. a\n   - b\n2. |');
    });

    test('keeps the indent of a plain indented line', () {
      expect(enter('    code|'), '    code\n    |');
      expect(enter('plain|'), 'plain\n|');
    });

    test('a cursor before the marker just adds a newline', () {
      expect(enter('|- one'), '\n|- one');
    });

    test('inside a code fence, keeps indent but not markers', () {
      expect(enter('```\n- not a list|'), '```\n- not a list\n|');
      expect(enter('```\n  - x|'), '```\n  - x\n  |');
      expect(
        enter('```\nx\n```\n- back in a list|'),
        '```\nx\n```\n- back in a list\n- |',
      );
    });

    test('leaves pastes and other edits alone', () {
      final old = at('- one|');
      final pasted = const TextEditingValue(
        text: '- one\nmore\n',
        selection: TextSelection.collapsed(offset: 11),
      );
      expect(ListContinuationFormatter().formatEditUpdate(old, pasted), pasted);
    });

    test('does not treat "-text" or a hyphenated word as a list', () {
      expect(enter('-text|'), '-text\n|');
      expect(enter('well-known|'), 'well-known\n|');
    });
  });

  group('Tab on a list line', () {
    test('nests under the item above, at its text column', () {
      expect(tab('- a\n- b|'), '- a\n  - b|');
      expect(tab('1. a\n2. b|'), '1. a\n   1. b|');
      expect(tab('10. a\n11. b|'), '10. a\n    1. b|');
    });

    test('works with the cursor anywhere on the line', () {
      expect(tab('- a\n- |b'), '- a\n  - |b');
    });

    test('numbered items restart at 1 when nested, then count on', () {
      expect(tab('1. a\n2. b|'), '1. a\n   1. b|');
      expect(tab('1. a\n   1. b\n3. c|'), '1. a\n   1. b\n   2. c|');
      expect(tab('1) a\n2) b|'), '1) a\n   1) b|');
    });

    test('nests under the nearest sibling, skipping its children', () {
      expect(tab('- a\n  - a1\n- b|'), '- a\n  - a1\n  - b|');
    });

    test('is not used off list lines', () {
      expect(tab('plain|'), isNull);
      expect(tab('```\n- x|'), isNull);
    });
  });

  group('Shift+Tab on a list line', () {
    test("moves the item out to its parent's level", () {
      expect(shiftTab('- a\n  - b|'), '- a\n- b|');
      expect(shiftTab('1. a\n   - b|'), '1. a\n- b|');
      expect(shiftTab('- a\n  - b\n    - c|'), '- a\n  - b\n  - c|');
    });

    test('numbered items continue the parent list when moved out', () {
      expect(shiftTab('1. a\n   1. b|'), '1. a\n2. b|');
      expect(shiftTab('3. a\n   1. x\n   2. y|'), '3. a\n   1. x\n4. y|');
    });

    test('bullets nested under numbers stay bullets', () {
      expect(tab('1. a\n- b|'), '1. a\n   - b|');
    });

    test('does nothing at the top level', () {
      expect(shiftTab('- a|'), '- a|');
    });

    test('is not used off list lines', () {
      expect(shiftTab('  plain|'), isNull);
    });
  });
}
