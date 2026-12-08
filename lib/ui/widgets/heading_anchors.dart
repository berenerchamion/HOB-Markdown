import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../services/markdown_alerts.dart';
import '../search_style.dart';

/// Where headings sit in the rendered view, so the outline can scroll to
/// them exactly.
///
/// The rendered view's headings, code blocks and images all have different
/// heights, so a heading's line number says little about its scroll offset
/// there. Each top-level heading carries an invisible marker with its source
/// line (the line number the outline uses), and [AnchoredMarkdown] notes
/// which item of its list holds each marked heading. The list builds lazily,
/// so only items near the visible part of the document have a position at
/// any time; the item numbers still say which way a heading is.
class HeadingAnchors {
  /// List item index of the heading on each line.
  final Map<int, int> _itemOfLine = {};

  /// Heading lines by item index, in document order.
  final List<(int, int)> _headingItems = [];

  /// Items currently built, by index.
  final Map<int, BuildContext> _items = {};

  int _itemCount = 0;

  /// Number of items in the rendered view's list.
  int get itemCount => _itemCount;

  /// Matching points between the list and the source, as (item position,
  /// line position) pairs in document order. An item position counts list
  /// items (2.5 is halfway down item 2); a line position counts source lines
  /// from one (3.5 is halfway down line 3). Between two knots both grow
  /// evenly.
  List<(double, double)> _knots = const [];

  /// First line (counting from one) of each block, by block number, when
  /// every block was matched to the list; null otherwise.
  List<int>? _blockStarts;

  /// The list item of the block that holds source [line] (counting from
  /// one), and that block's first line, or null unless every block was
  /// matched to the list.
  (int, int)? blockOfLine(int line) {
    final starts = _blockStarts;
    if (starts == null || starts.isEmpty || line < starts.first) return null;
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= line) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (2 * lo, starts[lo]);
  }

  void _index(List<Widget> items) {
    _itemOfLine.clear();
    _headingItems.clear();
    _itemCount = items.length;
    for (var i = 0; i < items.length; i++) {
      final line = _markerLine(items[i], 0);
      if (line != null) {
        _itemOfLine[line] = i;
        _headingItems.add((i, line));
      }
    }
    _knots = _buildKnots(items, _latestBlocks);
  }

  /// Every block's lines when the parse and the list agree, otherwise just
  /// the headings' lines.
  List<(double, double)> _buildKnots(List<Widget> items, _BlockRecord? record) {
    final knots = <(double, double)>[];
    final blocks = record == null ? null : _blockLines(items, record);
    final lineCount = record?.lines.length;
    _blockStarts = blocks?.map((b) => b.$1 + 1).toList();
    if (blocks != null) {
      for (var k = 0; k < blocks.length; k++) {
        final (start, end) = blocks[k];
        knots
          ..add((2.0 * k, start + 1.0))
          ..add((2.0 * k + 1, end + 1.0));
      }
    } else {
      for (final (item, line) in _headingItems) {
        knots
          ..add((item.toDouble(), line.toDouble()))
          ..add((item + 1.0, line + 1.0));
      }
    }
    if (knots.isEmpty) return const [];
    if (knots.first.$1 > 0 && knots.first.$2 > 1) knots.insert(0, (0, 1));
    final lastLine = lineCount == null ? knots.last.$2 : lineCount + 1.0;
    if (items.length > knots.last.$1 && lastLine > knots.last.$2) {
      knots.add((items.length.toDouble(), lastLine));
    }
    return knots;
  }

  /// The zero-based (first line, end) of each top-level block, where end is
  /// just past its last non-blank line, or null if the blocks the parser
  /// reported don't line up with the list's items.
  List<(int, int)>? _blockLines(List<Widget> items, _BlockRecord record) {
    // The list holds the blocks with a spacer between each pair.
    if (items.isEmpty || items.length.isEven) return null;
    for (var i = 1; i < items.length; i += 2) {
      if (items[i] is! SizedBox) return null;
    }
    final blockCount = (items.length + 1) ~/ 2;
    final starts = [...record.starts];
    final pending = record.pending;
    if (pending != null && !record.lines[pending].isBlankLine) {
      starts.add(pending);
    }
    // A link reference definition at the very end makes no block, and
    // nothing comes after it to say so.
    if (starts.length == blockCount + 1) starts.removeLast();
    if (starts.length != blockCount) return null;

    final blocks = <(int, int)>[];
    for (var k = 0; k < starts.length; k++) {
      final start = starts[k];
      final next = k + 1 < starts.length ? starts[k + 1] : record.lines.length;
      var end = next;
      while (end > start + 1 && record.lines[end - 1].isBlankLine) {
        end--;
      }
      blocks.add((start, end));
    }
    // Every heading has to sit in the block of the same number, or the
    // record belongs to some other parse.
    for (final (item, line) in _headingItems) {
      if (item.isOdd) return null;
      final (start, _) = blocks[item ~/ 2];
      final next = item ~/ 2 + 1 < blocks.length
          ? blocks[item ~/ 2 + 1].$1
          : record.lines.length;
      // Outline lines count from one, except setext headings, which use
      // the underline's zero-based index; either way, inside the block.
      if (line < start || line > next) return null;
    }
    return blocks;
  }

  /// The source line position at [scrollOffset] in the list, from the
  /// items laid out there, or null if the list isn't laid out that far yet
  /// (just after a jump, before the next frame) or the document has no
  /// blocks to match.
  double? lineAt(double scrollOffset) {
    if (_knots.isEmpty) return null;
    final layout = _layout();
    if (layout.isEmpty) return null;
    final (firstIndex, firstOffset, _) = layout.first;
    final (_, lastOffset, lastHeight) = layout.last;
    if (scrollOffset > lastOffset + lastHeight ||
        (scrollOffset < firstOffset && firstIndex > 0)) {
      return null;
    }
    var position = firstIndex.toDouble();
    for (final (index, offset, height) in layout) {
      if (offset > scrollOffset) break;
      final fraction = height <= 0
          ? 0.0
          : ((scrollOffset - offset) / height).clamp(0.0, 1.0);
      position = index + fraction;
    }
    return _interpolate(_knots, position, byItem: true);
  }

  /// The list item that holds source line position [line], for stepping
  /// towards it when it isn't laid out.
  int? itemAtLine(double line) {
    if (_knots.isEmpty || _itemCount == 0) return null;
    final position = _interpolate(_knots, line, byItem: false);
    return position.floor().clamp(0, _itemCount - 1);
  }

  /// The scroll offset of source line position [line] in the list, or null
  /// if the item that holds it isn't laid out right now.
  double? offsetOfLine(double line) {
    if (_knots.isEmpty || _itemCount == 0) return null;
    final position = _interpolate(_knots, line, byItem: false);
    final index = position.floor().clamp(0, _itemCount - 1);
    final context = _items[index];
    if (context == null) return null;
    final offset = _offsetOf(context);
    final height = _heightOf(context);
    if (offset == null || height == null) return null;
    return offset + (position - index).clamp(0.0, 1.0) * height;
  }

  /// Reads the piecewise-linear match between items and lines from either
  /// side.
  static double _interpolate(
    List<(double, double)> knots,
    double value, {
    required bool byItem,
  }) {
    double from((double, double) k) => byItem ? k.$1 : k.$2;
    double to((double, double) k) => byItem ? k.$2 : k.$1;
    if (value <= from(knots.first)) return to(knots.first);
    if (value >= from(knots.last)) return to(knots.last);
    var lo = 0;
    var hi = knots.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (from(knots[mid]) <= value) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = knots[lo];
    final b = knots[hi];
    final span = from(b) - from(a);
    if (span <= 0) return to(b);
    return to(a) + (value - from(a)) / span * (to(b) - to(a));
  }

  void _register(int index, BuildContext context) => _items[index] = context;

  void _unregister(int index, BuildContext context) {
    if (identical(_items[index], context)) _items.remove(index);
  }

  /// The list item that holds the heading on [line], or null if no rendered
  /// heading starts on that line.
  int? itemOfLine(int line) => _itemOfLine[line];

  /// The scroll offset that puts the top of the heading on [line] at the top
  /// of the view, or null if that heading isn't laid out right now.
  double? offsetOf(int line) {
    final index = _itemOfLine[line];
    if (index == null) return null;
    final context = _items[index];
    return context == null ? null : _offsetOf(context);
  }

  /// The items that are laid out right now, as (index, offset) pairs in
  /// document order.
  List<(int, double)> laidOut() {
    final result = <(int, double)>[];
    for (final MapEntry(key: index, value: context) in _items.entries) {
      final offset = _offsetOf(context);
      if (offset != null) result.add((index, offset));
    }
    result.sort((a, b) => a.$1.compareTo(b.$1));
    return result;
  }

  /// The line of the last heading at or before list item [index], or null if
  /// the item comes before the first heading.
  int? headingLineAtItem(int index) {
    int? line;
    for (final (item, headingLine) in _headingItems) {
      if (item > index) break;
      line = headingLine;
    }
    return line;
  }

  /// The items laid out right now, as (index, offset, height) in document
  /// order.
  List<(int, double, double)> _layout() {
    final result = <(int, double, double)>[];
    for (final MapEntry(key: index, value: context) in _items.entries) {
      final offset = _offsetOf(context);
      final height = _heightOf(context);
      if (offset != null && height != null) {
        result.add((index, offset, height));
      }
    }
    result.sort((a, b) => a.$1.compareTo(b.$1));
    return result;
  }

  static double? _heightOf(BuildContext context) {
    if (!context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.size.height;
  }

  static double? _offsetOf(BuildContext context) {
    if (!context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    return viewport.getOffsetToReveal(box, 0).offset;
  }

  /// The line of the [HeadingMarker] that starts [widget], if any. A
  /// heading's item is a Column whose first child is the heading's row (a
  /// Wrap, sometimes inside a Padding), which starts with the marker, so
  /// only first children need looking at.
  static int? _markerLine(Widget widget, int depth) {
    if (widget is HeadingMarker) return widget.line;
    if (depth > 4) return null;
    final Widget? first = switch (widget) {
      MultiChildRenderObjectWidget(:final children) =>
        children.isEmpty ? null : children.first,
      SingleChildRenderObjectWidget(:final child) => child,
      ProxyWidget(:final child) => child,
      _ => null,
    };
    return first == null ? null : _markerLine(first, depth + 1);
  }
}

/// A [Markdown] whose list notes where its headings are, for
/// [HeadingAnchors]. Builds exactly like [Markdown] otherwise.
class AnchoredMarkdown extends Markdown {
  const AnchoredMarkdown({
    super.key,
    required super.data,
    required this.anchors,
    super.selectable,
    super.styleSheet,
    super.onTapLink,
    super.builders,
    super.padding,
    super.controller,
    this.searchQuery = '',
    this.currentMatch,
  }) : super(blockSyntaxes: anchoredBlockSyntaxes);

  final HeadingAnchors anchors;

  /// Text to highlight wherever it shows, ignoring case; empty for none.
  final String searchQuery;

  /// The current match as (list item, which match within the item counting
  /// from zero), highlighted more strongly.
  final (int, int)? currentMatch;

  @override
  Map<String, MarkdownElementBuilder> get builders => {
    ...super.builders,
    headingMarkerTag: _HeadingMarkerBuilder(),
  };

  @override
  Widget build(BuildContext context, List<Widget>? children) {
    final items = children ?? const <Widget>[];
    anchors._index(items);
    return ListView(
      padding: padding,
      controller: controller,
      physics: physics,
      shrinkWrap: shrinkWrap,
      children: [
        for (var i = 0; i < items.length; i++)
          _ItemSlot(
            index: i,
            anchors: anchors,
            child: _MatchHighlights(
              query: searchQuery,
              current: currentMatch?.$1 == i ? currentMatch!.$2 : null,
              brightness: Theme.of(context).brightness,
              child: items[i],
            ),
          ),
      ],
    );
  }
}

/// Registers a list item with [HeadingAnchors] while it is built.
class _ItemSlot extends StatefulWidget {
  const _ItemSlot({
    required this.index,
    required this.anchors,
    required this.child,
  });

  final int index;
  final HeadingAnchors anchors;
  final Widget child;

  @override
  State<_ItemSlot> createState() => _ItemSlotState();
}

class _ItemSlotState extends State<_ItemSlot> {
  @override
  void initState() {
    super.initState();
    widget.anchors._register(widget.index, context);
  }

  @override
  void didUpdateWidget(_ItemSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index ||
        oldWidget.anchors != widget.anchors) {
      oldWidget.anchors._unregister(oldWidget.index, context);
      widget.anchors._register(widget.index, context);
    }
  }

  @override
  void dispose() {
    widget.anchors._unregister(widget.index, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Highlights search matches in an item's text by painting over where the
/// text is laid out, the way a browser's find does. The markdown isn't
/// parsed again for each query, and matches show in code, tables and links
/// alike. Always in the tree, so starting a search doesn't rebuild items.
class _MatchHighlights extends SingleChildRenderObjectWidget {
  const _MatchHighlights({
    required this.query,
    required this.current,
    required this.brightness,
    required super.child,
  });

  final String query;
  final int? current;
  final Brightness brightness;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMatchHighlights(query, current, brightness);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMatchHighlights renderObject,
  ) {
    renderObject
      ..query = query
      ..current = current
      ..brightness = brightness;
  }
}

class _RenderMatchHighlights extends RenderProxyBox {
  _RenderMatchHighlights(this._query, this._current, this._brightness);

  String _query;
  set query(String value) {
    if (value == _query) return;
    _query = value;
    markNeedsPaint();
  }

  int? _current;
  set current(int? value) {
    if (value == _current) return;
    _current = value;
    markNeedsPaint();
  }

  Brightness _brightness;
  set brightness(Brightness value) {
    if (value == _brightness) return;
    _brightness = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final root = child;
    if (root == null || _query.trim().isEmpty) return;
    final canvas = context.canvas;
    final normal = Paint()
      ..color = searchMatchColor(_brightness, current: false);
    final strong = Paint()
      ..color = searchMatchColor(_brightness, current: true);
    var count = 0;
    void visit(RenderObject node) {
      if (node is RenderParagraph) {
        if (!node.attached || !node.hasSize) return;
        final text = node.text.toPlainText(includeSemanticsLabels: false);
        final transform = node.getTransformTo(this);
        for (final (start, end) in searchMatchRanges(text, _query)) {
          final paint = count == _current ? strong : normal;
          count++;
          final boxes = node.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          );
          for (final box in boxes) {
            final rect = MatrixUtils.transformRect(transform, box.toRect());
            canvas.drawRect(rect.shift(offset), paint);
          }
        }
        return;
      }
      node.visitChildren(visit);
    }

    visit(root);
  }
}

/// An invisible, zero-size marker at the start of a heading, carrying the
/// heading's source line.
class HeadingMarker extends StatelessWidget {
  const HeadingMarker({super.key, required this.line});

  final int line;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The inline tag the markers use in the parsed document. Not valid markdown
/// or HTML, so it can't clash with anything in a document.
const String headingMarkerTag = 'hob-heading';

class _HeadingMarkerBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final line = int.tryParse(element.attributes['line'] ?? '');
    return line == null ? null : HeadingMarker(line: line);
  }
}

/// Block syntaxes for the on-screen view: the usual ones, plus headings that
/// carry a marker. Printing keeps using [extraBlockSyntaxes], so the markers
/// never reach the print HTML.
const List<md.BlockSyntax> anchoredBlockSyntaxes = [
  _BlockStartProbe(),
  _AnchoredHeaderSyntax(),
  _AnchoredSetextHeaderSyntax(),
  ...extraBlockSyntaxes,
];

// The markdown package gives syntaxes the parser but not the line number, and
// nested parsers (block quotes, list items, alerts) number their own lines
// from zero. Markers only go on headings from the top-level parser, which is
// the first parser to ask the first syntax whether it can parse a line. Those
// are also the only headings the outline lists.
final Expando<md.BlockParser> _topLevelParser = Expando();
final Expando<int> _searchFrom = Expando();

bool _isTopLevel(md.BlockParser parser) =>
    identical(_topLevelParser[parser.document] ??= parser, parser);

/// The zero-based index of the parser's current line.
int? _currentLineIndex(md.BlockParser parser) {
  final lines = parser.lines;
  final current = parser.current;
  // Headings come in document order, so start where the last one was found.
  final start = _searchFrom[parser] ?? 0;
  for (var i = start; i < lines.length; i++) {
    if (identical(lines[i], current)) return _searchFrom[parser] = i;
  }
  for (var i = 0; i < start && i < lines.length; i++) {
    if (identical(lines[i], current)) return _searchFrom[parser] = i;
  }
  return null;
}

/// Where the top-level blocks of one parse start, so split view can line
/// the source up with the rendered list block by block.
class _BlockRecord {
  _BlockRecord(this.lines);

  final List<md.Line> lines;

  /// Zero-based first line of each block that made a node.
  final List<int> starts = [];

  /// The block being parsed now; whether it makes a node is only known
  /// when the next one starts.
  int? pending;

  int searchFrom = 0;

  int? indexOf(md.Line line) {
    for (var i = searchFrom; i < lines.length; i++) {
      if (identical(lines[i], line)) return searchFrom = i;
    }
    for (var i = 0; i < searchFrom && i < lines.length; i++) {
      if (identical(lines[i], line)) return searchFrom = i;
    }
    return null;
  }
}

final Expando<_BlockRecord> _blockRecords = Expando();

/// The record of the latest on-screen parse. Only one anchored view shows
/// at a time, and [HeadingAnchors] checks the record against its headings
/// before trusting it.
_BlockRecord? _latestBlocks;

final RegExp _neverMatches = RegExp(r'(?!)');

/// Never parses anything. As the first syntax, the parser asks it about
/// every block before any other syntax does, which is the one moment the
/// block's first line is known.
class _BlockStartProbe extends md.BlockSyntax {
  const _BlockStartProbe();

  @override
  RegExp get pattern => _neverMatches;

  @override
  md.Node? parse(md.BlockParser parser) => null;

  @override
  bool canParse(md.BlockParser parser) {
    if (!_isTopLevel(parser)) return false;
    final record = _blockRecords[parser] ??= _latestBlocks = _BlockRecord(
      parser.lines,
    );
    // The parser keeps the start of the block it is working on; paragraphs
    // also ask every syntax on each of their lines, with the same start.
    final start = record.indexOf(parser.linesToConsume.first);
    if (start == null || start == record.pending) return false;
    final previous = record.pending;
    // Blank lines and link reference definitions make no node, and the
    // rendered view leaves HTML blocks out.
    final made = parser.currentSyntax;
    if (previous != null &&
        made is! md.EmptyBlockSyntax &&
        made is! md.LinkReferenceDefinitionSyntax &&
        made is! md.HtmlBlockSyntax) {
      record.starts.add(previous);
    }
    record.pending = start;
    return false;
  }
}

md.Element _marker(int line) =>
    md.Element.empty(headingMarkerTag)..attributes['line'] = '$line';

/// `# Heading`. The outline numbers it by its own line, counting from one.
class _AnchoredHeaderSyntax extends md.HeaderSyntax {
  const _AnchoredHeaderSyntax();

  @override
  bool canParse(md.BlockParser parser) {
    _isTopLevel(parser); // records the top-level parser on its first line
    return super.canParse(parser);
  }

  @override
  md.Node parse(md.BlockParser parser) {
    final index = _isTopLevel(parser) ? _currentLineIndex(parser) : null;
    final node = super.parse(parser);
    if (index != null && node is md.Element) {
      node.children?.insert(0, _marker(index + 1));
    }
    return node;
  }
}

/// `Heading` underlined with `===` or `---`. The parser reaches it on the
/// underline, and the outline numbers it by the line just above the
/// underline: the underline's zero-based index.
class _AnchoredSetextHeaderSyntax extends md.SetextHeaderSyntax {
  const _AnchoredSetextHeaderSyntax();

  @override
  md.Node? parse(md.BlockParser parser) {
    final index = _isTopLevel(parser) ? _currentLineIndex(parser) : null;
    final node = super.parse(parser);
    if (index != null && node is md.Element) {
      node.children?.insert(0, _marker(index));
    }
    return node;
  }
}
