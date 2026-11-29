import 'package:flutter/services.dart';

/// Markdown list awareness for the source editor: Return continues a list
/// (or keeps a plain line's indent), and Tab / Shift+Tab nest and un-nest
/// list items to where Markdown actually expects them.

/// A list item line, split into its parts. For `  1. [ ] Buy milk`:
/// indent `  `, marker `1.`, gap ` `, task `[ ] `, and [contentStart] is
/// the column where `Buy milk` begins.
class ListLine {
  final String indent;
  final String marker;
  final String gap;
  final String task;

  const ListLine({
    required this.indent,
    required this.marker,
    required this.gap,
    required this.task,
  });

  // Bullet (-, *, +) or ordered (1. or 1)), then at least one space or the
  // end of the line, then an optional task box.
  static final RegExp _pattern = RegExp(
    r'^([ \t]*)([-*+]|\d{1,9}[.)])( +|$)(\[[ xX]\] +)?',
  );

  static ListLine? parse(String line) {
    final m = _pattern.firstMatch(line);
    if (m == null) return null;
    final gap = m.group(3)!;
    // "-" on its own with nothing after it still counts, so an empty item
    // can be recognised; "-foo" (no space) is not a list item.
    return ListLine(
      indent: m.group(1)!,
      marker: m.group(2)!,
      gap: gap.isEmpty ? ' ' : gap,
      task: m.group(4) ?? '',
    );
  }

  bool get isOrdered => !'-*+'.contains(marker);

  /// The number of an ordered item (`3.` gives 3).
  int get number => int.parse(marker.substring(0, marker.length - 1));

  /// Column where the item's text starts. Markdown nests a child item by
  /// indenting it to this column.
  int get contentStart =>
      indent.length + marker.length + gap.length + task.length;

  /// The marker for the next item: same bullet, the next number, and a fresh
  /// unchecked box for task lists.
  String get nextPrefix {
    final nextMarker = isOrdered
        ? '${number + 1}${marker[marker.length - 1]}'
        : marker;
    return '$indent$nextMarker$gap${task.isEmpty ? '' : '[ ] '}';
  }
}

/// Continues lists when Return is pressed in the editor, as most Markdown
/// editors do:
///
/// - On a list item, the new line gets the same indent and the next marker.
/// - On an item that is only a marker, Return ends the list instead: the
///   marker is removed (or a nested item moves out one level).
/// - On any other indented line, the new line keeps the indent.
///
/// It only acts when exactly one newline was typed at a collapsed cursor, so
/// pastes, IME composition and other edits pass through untouched. Inside a
/// fenced code block, only the indent is kept.
class ListContinuationFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final sel = oldValue.selection;
    if (!sel.isValid || !sel.isCollapsed) return newValue;
    if (!oldValue.composing.isCollapsed && oldValue.composing.isValid) {
      return newValue;
    }
    final at = sel.baseOffset;
    final old = oldValue.text;
    if (newValue.text.length != old.length + 1 ||
        newValue.text.codeUnitAt(at) != 0x0A ||
        newValue.text != '${old.substring(0, at)}\n${old.substring(at)}') {
      return newValue;
    }

    final lineStart = at == 0 ? 0 : old.lastIndexOf('\n', at - 1) + 1;
    var lineEnd = old.indexOf('\n', at);
    if (lineEnd == -1) lineEnd = old.length;
    final line = old.substring(lineStart, lineEnd);
    final column = at - lineStart;

    final item = _inCodeFence(old, lineStart) ? null : ListLine.parse(line);

    if (item != null && column >= item.contentStart) {
      final isEmptyItem = line.substring(item.contentStart).trim().isEmpty;
      if (isEmptyItem) {
        // Ending the list: drop the marker, or step out one level when
        // nested. No new line is added.
        final parentIndent = _parentIndent(old, lineStart, item.indent.length);
        final replacement = parentIndent == null
            ? ''
            : '${' ' * parentIndent}${_nextAfterParent(old, lineStart, parentIndent) ?? '${item.marker}${item.gap}'}';
        final text = old.replaceRange(lineStart, lineEnd, replacement);
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(
            offset: lineStart + replacement.length,
          ),
        );
      }
      return _insertAtCursor(old, at, '\n${item.nextPrefix}');
    }

    // Plain line (or cursor inside the marker): keep the leading whitespace.
    final leading = RegExp(r'^[ \t]*').firstMatch(line)!.group(0)!;
    final keep = leading.substring(0, column.clamp(0, leading.length));
    if (keep.isEmpty) return newValue;
    return _insertAtCursor(old, at, '\n$keep');
  }

  static TextEditingValue _insertAtCursor(String text, int at, String insert) =>
      TextEditingValue(
        text: text.replaceRange(at, at, insert),
        selection: TextSelection.collapsed(offset: at + insert.length),
      );

  /// For an empty nested item, the marker of the item it steps out to:
  /// continue the parent's list (`- ` or the next number).
  static String? _nextAfterParent(String text, int lineStart, int indent) {
    final parent = _previousItem(
      text,
      lineStart,
      (i) => i.indent.length == indent,
    );
    if (parent == null) return null;
    final next = parent.nextPrefix;
    return next.substring(parent.indent.length);
  }
}

/// Tab on a list line: nests the item under the item above it, by moving it
/// to that item's text column (2 spaces under `- `, 3 under `1. `). Returns
/// null when the cursor isn't on a list line, so the editor falls back to
/// its plain indent. Only for a cursor or a selection within one line.
TextEditingValue? indentListItem(TextEditingValue value) {
  final ctx = _listContext(value);
  if (ctx == null) return null;
  final (:text, :lineStart, :item) = ctx;

  // Nest under the nearest earlier item at the same level.
  final sibling = _previousItem(
    text,
    lineStart,
    (i) => i.indent.length == item.indent.length,
    stopBelow: item.indent.length,
  );
  final target =
      sibling?.contentStart ??
      item.indent.length + item.marker.length + item.gap.length;
  return _setIndent(value, lineStart, item, target);
}

/// Shift+Tab on a list line: moves the item out to its parent's level.
/// Returns null when the cursor isn't on a list line.
TextEditingValue? outdentListItem(TextEditingValue value) {
  final ctx = _listContext(value);
  if (ctx == null) return null;
  final (:text, :lineStart, :item) = ctx;
  if (item.indent.isEmpty) return value; // already at the top level
  final parentIndent = _parentIndent(text, lineStart, item.indent.length) ?? 0;
  return _setIndent(value, lineStart, item, parentIndent);
}

({String text, int lineStart, ListLine item})? _listContext(
  TextEditingValue value,
) {
  final sel = value.selection;
  if (!sel.isValid) return null;
  final text = value.text;
  if (sel.textInside(text).contains('\n')) return null;
  final lineStart = sel.start == 0
      ? 0
      : text.lastIndexOf('\n', sel.start - 1) + 1;
  if (_inCodeFence(text, lineStart)) return null;
  var lineEnd = text.indexOf('\n', lineStart);
  if (lineEnd == -1) lineEnd = text.length;
  final item = ListLine.parse(text.substring(lineStart, lineEnd));
  if (item == null) return null;
  return (text: text, lineStart: lineStart, item: item);
}

/// Moves a list item to [target] indent. An ordered item is renumbered for
/// its new place: it continues the numbering of the item before it at that
/// level, or starts again at 1 when it is the first item there. So nesting
/// `2.` under `1.` gives `1.`, and moving it back out gives `2.`.
TextEditingValue _setIndent(
  TextEditingValue value,
  int lineStart,
  ListLine item,
  int target,
) {
  if (target == item.indent.length) return value;
  final text = value.text;
  final marker = item.isOrdered
      ? _orderedMarkerAt(text, lineStart, item, target)
      : item.marker;

  final oldEnd = lineStart + item.indent.length + item.marker.length;
  final replacement = '${' ' * target}$marker';
  final delta = replacement.length - (oldEnd - lineStart);
  int shift(int offset) {
    if (offset <= lineStart) return offset;
    // A caret in the old indent lands before the marker, one in the old
    // marker lands after it.
    if (offset < lineStart + item.indent.length) return lineStart + target;
    if (offset < oldEnd) return lineStart + replacement.length;
    return offset + delta;
  }

  return TextEditingValue(
    text: text.replaceRange(lineStart, oldEnd, replacement),
    selection: TextSelection(
      baseOffset: shift(value.selection.baseOffset),
      extentOffset: shift(value.selection.extentOffset),
    ),
  );
}

String _orderedMarkerAt(String text, int lineStart, ListLine item, int target) {
  final delimiter = item.marker[item.marker.length - 1];
  final previous = _previousItem(
    text,
    lineStart,
    (i) => i.indent.length == target,
    stopBelow: target,
  );
  final number = previous != null && previous.isOrdered
      ? previous.number + 1
      : 1;
  return '$number$delimiter';
}

/// Indent of the nearest earlier list item that is less indented than
/// [indent], i.e. this item's parent. Null at the top level.
int? _parentIndent(String text, int lineStart, int indent) {
  if (indent == 0) return null;
  final parent = _previousItem(
    text,
    lineStart,
    (i) => i.indent.length < indent,
  );
  return parent?.indent.length;
}

/// Walks back from the line before [lineStart] to find a list item matching
/// [test]. Stops at a blank line (end of the list), or at an item less
/// indented than [stopBelow] (left the current list level).
ListLine? _previousItem(
  String text,
  int lineStart,
  bool Function(ListLine) test, {
  int? stopBelow,
}) {
  var end = lineStart - 1; // the newline ending the previous line
  while (end > 0) {
    final start = text.lastIndexOf('\n', end - 1) + 1;
    final line = text.substring(start, end);
    if (line.trim().isEmpty) return null;
    final item = ListLine.parse(line);
    if (item != null) {
      if (test(item)) return item;
      if (stopBelow != null && item.indent.length < stopBelow) return null;
    }
    end = start - 1;
  }
  return null;
}

/// Whether [lineStart] is inside a ``` or ~~~ fenced code block, where list
/// syntax is just text.
bool _inCodeFence(String text, int lineStart) {
  var inFence = false;
  var pos = 0;
  while (pos < lineStart) {
    var end = text.indexOf('\n', pos);
    if (end == -1 || end > lineStart) break;
    final trimmed = text.substring(pos, end).trimLeft();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      inFence = !inFence;
    }
    pos = end + 1;
  }
  return inFence;
}
