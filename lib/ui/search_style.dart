import 'package:material_ui/material_ui.dart';

/// The highlight behind a search match, shared by the source editor and the
/// rendered view. Orange, so it can't be mistaken for the yellow of the
/// long-sentence review highlight; the current match is stronger.
Color searchMatchColor(Brightness brightness, {required bool current}) {
  final dark = brightness == Brightness.dark;
  if (current) {
    return dark ? const Color(0x99FFB74D) : const Color(0x99FF9800);
  }
  return dark ? const Color(0x44FFB74D) : const Color(0x55FFB74D);
}

/// Where [query] occurs in [text], ignoring case, as (start, end) pairs.
/// Empty for a blank query.
Iterable<(int, int)> searchMatchRanges(String text, String query) {
  if (query.trim().isEmpty) return const [];
  return RegExp(
    RegExp.escape(query),
    caseSensitive: false,
  ).allMatches(text).map((m) => (m.start, m.end));
}
