import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/document_model.dart';
import '../../models/toc_item.dart';
import '../../services/markdown_alerts.dart';
import '../../theme/app_theme.dart';
import 'code_block_builder.dart';
import 'heading_anchors.dart';

class MarkdownView extends StatelessWidget {
  final DocumentModel document;
  final double scaleFactor;
  final ScrollController scrollController;
  final ValueChanged<TocItem>? onNavigateToHeading;

  /// Collects where headings are laid out, so the outline can scroll to them
  /// exactly. Null leaves the headings unmarked.
  final HeadingAnchors? headingAnchors;

  /// Text to highlight wherever it shows, ignoring case; empty for none.
  /// Needs [headingAnchors].
  final String searchQuery;

  /// The current search match as (list item, which match within it).
  final (int, int)? currentSearchMatch;

  const MarkdownView({
    super.key,
    required this.document,
    required this.scaleFactor,
    required this.scrollController,
    this.onNavigateToHeading,
    this.headingAnchors,
    this.searchQuery = '',
    this.currentSearchMatch,
  });

  Future<void> _handleLinkTap(String? url) async {
    if (url == null || url.isEmpty) return;

    // Handle local in-document heading links (e.g. #key-features)
    if (url.startsWith('#') && onNavigateToHeading != null) {
      final anchor = url.substring(1).toLowerCase();
      final match = document.headings.firstWhere(
        (h) => h.anchor == anchor,
        orElse: () => document.headings.firstWhere(
          (h) => h.title.toLowerCase().replaceAll(' ', '-') == anchor,
          orElse: () =>
              const TocItem(level: 1, title: '', lineNumber: 0, anchor: ''),
        ),
      );
      if (match.title.isNotEmpty) {
        onNavigateToHeading!(match);
        return;
      }
    }

    final uri = Uri.tryParse(url);
    if (uri != null) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (e) {
        debugPrint('Could not launch url: $url, error: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final styleSheet = AppTheme.markdownStyleSheet(
      context,
      scaleFactor: scaleFactor,
    );

    final builders = {
      'code': CodeBlockBuilder(context: context, scaleFactor: scaleFactor),
    };
    const padding = EdgeInsets.symmetric(horizontal: 32, vertical: 28);
    final anchors = headingAnchors;

    return SelectionArea(
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 880),
          // Selection is handled by the outer SelectionArea, so the markdown
          // itself isn't selectable.
          child: anchors == null
              ? Markdown(
                  controller: scrollController,
                  data: document.content,
                  selectable: false,
                  styleSheet: styleSheet,
                  blockSyntaxes: extraBlockSyntaxes,
                  onTapLink: (text, href, title) => _handleLinkTap(href),
                  builders: builders,
                  padding: padding,
                )
              : AnchoredMarkdown(
                  anchors: anchors,
                  controller: scrollController,
                  data: document.content,
                  selectable: false,
                  styleSheet: styleSheet,
                  onTapLink: (text, href, title) => _handleLinkTap(href),
                  builders: builders,
                  padding: padding,
                  searchQuery: searchQuery,
                  currentMatch: currentSearchMatch,
                ),
        ),
      ),
    );
  }
}
