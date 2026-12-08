import 'package:material_ui/material_ui.dart';

import '../../models/document_model.dart';
import '../../models/toc_item.dart';
import '../../services/readability_service.dart';
import 'heading_anchors.dart';
import 'markdown_view.dart';
import 'raw_markdown_view.dart';

class SplitView extends StatelessWidget {
  final DocumentModel document;
  final double scaleFactor;
  final ScrollController scrollController;
  final ValueChanged<TocItem>? onNavigateToHeading;
  final ValueChanged<String>? onContentChanged;
  final ReadabilityReport? review;
  final HeadingAnchors? headingAnchors;

  /// Scrolls the source pane, so it can follow the rendered one.
  final ScrollController? sourceScrollController;

  /// Where the source pane's lines are laid out.
  final SourceLineOffsets? sourceLines;

  /// Called when the pointer scrolls, drags or clicks in the source pane,
  /// which makes it the pane the other one follows.
  final VoidCallback? onSourceActivity;

  /// Called when the pointer scrolls, drags or clicks in the rendered pane.
  final VoidCallback? onRenderedActivity;

  /// Text to highlight in both panes; empty for none.
  final String searchQuery;

  /// The current match: where it starts in the source, and as (list item,
  /// which match within it) in the rendered pane.
  final int? currentSearchOffset;
  final (int, int)? currentRenderedMatch;

  const SplitView({
    super.key,
    required this.document,
    required this.scaleFactor,
    required this.scrollController,
    this.onNavigateToHeading,
    this.onContentChanged,
    this.review,
    this.headingAnchors,
    this.sourceScrollController,
    this.sourceLines,
    this.onSourceActivity,
    this.onRenderedActivity,
    this.searchQuery = '',
    this.currentSearchOffset,
    this.currentRenderedMatch,
  });

  /// Notices the pointer at work in a pane without taking part in it.
  static Widget _watch(VoidCallback? onActivity, Widget child) {
    if (onActivity == null) return child;
    return Listener(
      onPointerDown: (_) => onActivity(),
      onPointerSignal: (_) => onActivity(),
      onPointerPanZoomStart: (_) => onActivity(),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Raw Source View on Left
        Expanded(
          flex: 1,
          child: _watch(
            onSourceActivity,
            Container(
              color: colorScheme.surfaceContainerLowest,
              child: RawMarkdownView(
                document: document,
                scaleFactor: scaleFactor,
                scrollController: sourceScrollController,
                onChanged: onContentChanged,
                review: review,
                lineOffsets: sourceLines,
                searchQuery: searchQuery,
                currentSearchOffset: currentSearchOffset,
              ),
            ),
          ),
        ),

        // Vertical Divider
        VerticalDivider(
          width: 1,
          thickness: 1,
          color: colorScheme.outlineVariant,
        ),

        // Rendered Markdown View on Right
        Expanded(
          flex: 1,
          child: _watch(
            onRenderedActivity,
            Container(
              color: theme.scaffoldBackgroundColor,
              child: MarkdownView(
                document: document,
                scaleFactor: scaleFactor,
                scrollController: scrollController,
                onNavigateToHeading: onNavigateToHeading,
                headingAnchors: headingAnchors,
                searchQuery: searchQuery,
                currentSearchMatch: currentRenderedMatch,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
