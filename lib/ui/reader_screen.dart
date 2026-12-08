import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/document_model.dart';
import '../models/toc_item.dart';
import '../state/reader_controller.dart';
import 'widgets/app_toolbar.dart';
import 'widgets/document_status_bar.dart';
import 'widgets/drop_target_zone.dart';
import 'widgets/empty_state_view.dart';
import 'widgets/heading_anchors.dart';
import 'widgets/help_panel.dart';
import 'widgets/markdown_view.dart';
import 'widgets/readability_panel.dart';
import 'widgets/raw_markdown_view.dart';
import 'widgets/search_bar_overlay.dart';
import 'widgets/settings_dialog.dart';
import 'widgets/split_view.dart';
import 'widgets/toc_sidebar.dart';

class ReaderScreen extends StatefulWidget {
  final ReaderController controller;

  const ReaderScreen({super.key, required this.controller});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// The heading at the top of the view, highlighted in the outline.
  final ValueNotifier<TocItem?> _activeHeading = ValueNotifier(null);

  /// True while scrolling to a heading picked in the outline, so the picked
  /// heading stays highlighted even if the scroll position can't reach it
  /// (headings near the end of a document).
  bool _navigating = false;

  /// Counts outline picks, so a pick that is still refining its position
  /// stops when a newer one starts.
  int _navigation = 0;

  /// Where the rendered view's headings are laid out.
  final HeadingAnchors _headingAnchors = HeadingAnchors();

  /// Where the source view's lines are laid out.
  final SourceLineOffsets _sourceLines = SourceLineOffsets();

  /// Space left above a heading the outline scrolls to.
  static const double _headingMargin = 16;

  /// Scrolls split view's source pane. The rendered pane uses
  /// [_scrollController].
  final ScrollController _sourceScrollController = ScrollController();

  /// Which split view pane the other follows: the one the pointer last
  /// scrolled, dragged or clicked in, or the source pane while typing.
  bool _sourceLeads = false;

  /// Counts moves of the rendered pane to follow the source pane, so one
  /// still stepping through the lazily built list stops when a newer one
  /// starts.
  int _follow = 0;

  ViewMode? _viewMode;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerStateChanged);
    _scrollController.addListener(_onRenderedScroll);
    _sourceScrollController.addListener(_onSourceScroll);
    _viewMode = widget.controller.viewMode;
    // The first document may already be loaded, so there's no change to
    // react to: work out its active heading once it has been laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateActiveHeading();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerStateChanged);
    _scrollController.removeListener(_onRenderedScroll);
    _sourceScrollController.removeListener(_onSourceScroll);
    _activeHeading.dispose();
    _scrollController.dispose();
    _sourceScrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onControllerStateChanged() {
    final viewMode = widget.controller.viewMode;
    final enteredSplit = viewMode != _viewMode && viewMode == ViewMode.split;
    _viewMode = viewMode;
    // A new split view starts with the source pane following the rendered
    // one, which keeps the reading position.
    if (enteredSplit) _sourceLeads = false;
    // A newly opened or edited document needs its active heading worked out
    // without waiting for a scroll, and split view's panes lined up again.
    if (enteredSplit ||
        !identical(widget.controller.currentDocument, _countedDoc)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _updateActiveHeading();
        _realignSplit();
      });
    }
    final error = widget.controller.errorMessage;
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      widget.controller.clearError();
    }
  }

  void _toggleSidebar(bool isWideScreen) {
    if (isWideScreen) {
      widget.controller.toggleSidebar();
    } else {
      if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
        _scaffoldKey.currentState?.closeDrawer();
      } else {
        _scaffoldKey.currentState?.openDrawer();
      }
    }
  }

  void _scrollToHeading(TocItem item) {
    final doc = widget.controller.currentDocument;
    if (doc == null || !_scrollController.hasClients) return;

    final totalLines = _lineCount(doc);
    if (totalLines <= 0) return;

    final maxScroll = _scrollController.position.maxScrollExtent;
    final targetFraction = (item.lineNumber / totalLines).clamp(0.0, 1.0);
    final estimate = (maxScroll * targetFraction).clamp(0.0, maxScroll);

    _activeHeading.value = item;
    _navigating = true;
    final navigation = ++_navigation;

    // Split view moves both panes, each to where the heading really is.
    if (_isSplit) {
      _renderedTakesLead();
      final exact = _sourceLines.offsetOf(item.lineNumber);
      if (exact != null && _sourceScrollController.hasClients) {
        final position = _sourceScrollController.position;
        _sourceScrollController.animateTo(
          (exact - _headingMargin).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOutCubic,
        );
      }
    }

    // The source view lays out every line, so it knows where each one is.
    if (widget.controller.viewMode == ViewMode.source) {
      final exact = _sourceLines.offsetOf(item.lineNumber);
      final target = exact == null
          ? estimate
          : (exact - _headingMargin).clamp(0.0, maxScroll);
      _scrollController
          .animateTo(
            target,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOutCubic,
          )
          .whenComplete(() => _endNavigation(navigation));
      return;
    }
    _scrollToRenderedHeading(item.lineNumber, estimate, navigation);
  }

  /// The rendered view's headings, code blocks and images have different
  /// heights, so the line's share of the document only gets near the
  /// heading. Scroll there first if the heading isn't laid out yet, then to
  /// where the heading actually is.
  Future<void> _scrollToRenderedHeading(
    int line,
    double estimate,
    int navigation,
  ) async {
    try {
      var exact = _headingOffset(line);
      if (exact == null) {
        await _scrollController.animateTo(
          estimate,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOutCubic,
        );
        exact = await _findHeading(line, navigation);
      }
      if (exact == null || navigation != _navigation || !mounted) return;
      if (!_scrollController.hasClients) return;
      await _scrollController.animateTo(
        exact,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } finally {
      _endNavigation(navigation);
    }
  }

  /// Steps towards a heading that isn't laid out, using the nearest heading
  /// that is as a reference point. Usually one or two steps.
  Future<double?> _findHeading(int line, int navigation) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      // Let the list lay out what is now in view.
      await WidgetsBinding.instance.endOfFrame;
      if (navigation != _navigation || !mounted) return null;
      if (!_scrollController.hasClients) return null;

      final exact = _headingOffset(line);
      if (exact != null) return exact;

      final target = _headingAnchors.itemOfLine(line);
      if (target == null || !_stepTowardsItem(target)) return null;
    }
    return null;
  }

  /// Jumps the rendered view towards list item [target], which isn't laid
  /// out, measuring from the laid-out item nearest it. The item numbers
  /// always say which way it is. False if there's nowhere to go.
  bool _stepTowardsItem(int target) {
    final laidOut = _headingAnchors.laidOut();
    if (laidOut.isEmpty || _headingAnchors.itemCount == 0) return false;
    final (nearItem, nearOffset) = laidOut.reduce(
      (a, b) => (a.$1 - target).abs() <= (b.$1 - target).abs() ? a : b,
    );
    final position = _scrollController.position;
    final perItem =
        (position.maxScrollExtent + position.viewportDimension) /
        _headingAnchors.itemCount;
    final next = (nearOffset + (target - nearItem) * perItem).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if ((next - position.pixels).abs() < 1) return false;
    _scrollController.jumpTo(next);
    return true;
  }

  bool get _isSplit => widget.controller.viewMode == ViewMode.split;

  void _onRenderedScroll() {
    _updateActiveHeading();
    if (_isSplit && !_sourceLeads && !_navigating) _sourceFollowsRendered();
  }

  void _onSourceScroll() {
    if (!_isSplit) return;
    _updateActiveHeading();
    if (_sourceLeads && !_navigating) _renderedFollowsSource();
  }

  void _sourceTakesLead() => _sourceLeads = true;

  void _renderedTakesLead() {
    if (!_sourceLeads) return;
    _sourceLeads = false;
    _follow++; // the rendered pane stops following
  }

  /// Puts the following pane back in line with the leading one, after an
  /// edit, a newly opened document or a switch to split view.
  void _realignSplit() {
    if (!_isSplit || _navigating) return;
    if (_sourceLeads) {
      _renderedFollowsSource();
    } else {
      _sourceFollowsRendered();
    }
  }

  // Split view keeps the same part of the document at the top of both
  // panes: the leading pane's top is a line position (block by block in
  // the rendered pane), and the following pane scrolls that position to its
  // own top. Both measure [_headingMargin] below the top, where the outline
  // puts headings, so the two agree.

  /// Moves the following pane the last stretch to its end over the leading
  /// pane's last screen, so both reach the end together instead of the
  /// follower jumping there. At the very top, both sit at the top.
  static double _towardsEnd(
    double target,
    ScrollPosition leader,
    ScrollPosition follower,
  ) {
    if (leader.pixels <= leader.minScrollExtent) {
      return follower.minScrollExtent;
    }
    final clamped = target.clamp(
      follower.minScrollExtent,
      follower.maxScrollExtent,
    );
    final remaining = leader.maxScrollExtent - leader.pixels;
    final window = leader.viewportDimension;
    if (window <= 0 || remaining >= window) return clamped;
    final share = 1 - (remaining / window).clamp(0.0, 1.0);
    return clamped + (follower.maxScrollExtent - clamped) * share;
  }

  bool _sourceFollowPending = false;

  void _sourceFollowsRendered() {
    if (!_scrollController.hasClients || !_sourceScrollController.hasClients) {
      return;
    }
    final leader = _scrollController.position;
    final follower = _sourceScrollController.position;
    final line = _headingAnchors.lineAt(leader.pixels + _headingMargin);
    if (line == null) {
      // The list lays out its new position in the coming frame.
      if (!_sourceFollowPending) {
        _sourceFollowPending = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _sourceFollowPending = false;
          if (mounted && _isSplit && !_sourceLeads && !_navigating) {
            _sourceFollowsRendered();
          }
        });
      }
      return;
    }
    final offset = _sourceLines.offsetOfLinePosition(line);
    if (offset == null) return;
    final target = _towardsEnd(offset - _headingMargin, leader, follower);
    if ((target - follower.pixels).abs() >= 0.5) {
      _sourceScrollController.jumpTo(target);
    }
  }

  void _renderedFollowsSource() {
    if (!_scrollController.hasClients || !_sourceScrollController.hasClients) {
      return;
    }
    final leader = _sourceScrollController.position;
    final line = _sourceLines.linePositionAt(leader.pixels + _headingMargin);
    if (line == null) return;
    _placeRendered(line, ++_follow);
  }

  /// Scrolls the rendered pane so source line position [line] is at its
  /// top. The block holding it may not be laid out yet, so this may step
  /// towards it over a few frames first.
  Future<void> _placeRendered(double line, int follow) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      if (follow != _follow || !mounted) return;
      if (!_scrollController.hasClients ||
          !_sourceScrollController.hasClients) {
        return;
      }
      final follower = _scrollController.position;
      final exact = _headingAnchors.offsetOfLine(line);
      if (exact != null) {
        final target = _towardsEnd(
          exact - _headingMargin,
          _sourceScrollController.position,
          follower,
        );
        if ((target - follower.pixels).abs() >= 0.5) {
          _scrollController.jumpTo(target);
        }
        return;
      }
      final item = _headingAnchors.itemAtLine(line);
      if (item == null || !_stepTowardsItem(item)) return;
      // Let the list lay out what is now in view.
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  double? _headingOffset(int line) {
    final offset = _headingAnchors.offsetOf(line);
    if (offset == null) return null;
    final maxScroll = _scrollController.position.maxScrollExtent;
    return (offset - _headingMargin).clamp(0.0, maxScroll);
  }

  void _endNavigation(int navigation) {
    if (navigation == _navigation) _navigating = false;
  }

  // Splitting a long document on every scroll event would be wasteful, so
  // the line count is cached per document.
  DocumentModel? _countedDoc;
  int _countedLines = 0;

  int _lineCount(DocumentModel doc) {
    if (!identical(doc, _countedDoc)) {
      _countedDoc = doc;
      _countedLines = doc.content.split('\n').length;
    }
    return _countedLines;
  }

  /// Works out which heading is in view, from where headings are actually
  /// laid out. Until the view is laid out, it falls back to inverting the
  /// estimate [_scrollToHeading] starts from (scroll position as a fraction
  /// of the document's lines).
  void _updateActiveHeading() {
    if (_navigating || !_scrollController.hasClients) return;
    final doc = widget.controller.currentDocument;
    if (doc == null || doc.headings.isEmpty) {
      _activeHeading.value = null;
      return;
    }
    final measured = switch (widget.controller.viewMode) {
      ViewMode.source => _sourceActiveHeading(doc, _scrollController),
      ViewMode.split when _sourceLeads && _sourceScrollController.hasClients =>
        _sourceActiveHeading(doc, _sourceScrollController),
      _ => _renderedActiveHeading(doc),
    };
    if (measured != null) {
      _activeHeading.value = measured;
      return;
    }
    final position = _scrollController.position;
    final maxScroll = position.maxScrollExtent;
    final totalLines = _lineCount(doc);
    final fraction = maxScroll <= 0 ? 0.0 : position.pixels / maxScroll;
    // Half a line of slack absorbs rounding from the forward estimate.
    final line = fraction * totalLines + 0.5;

    var active = doc.headings.first;
    for (final heading in doc.headings) {
      if (heading.lineNumber <= line) {
        active = heading;
      } else {
        break;
      }
    }
    _activeHeading.value = active;
  }

  /// The heading whose section is at the top of the source view, or null if
  /// the editor isn't laid out.
  TocItem? _sourceActiveHeading(
    DocumentModel doc,
    ScrollController controller,
  ) {
    // A heading the outline scrolled to sits [_headingMargin] below the top.
    final line = _sourceLines.lineAt(
      controller.position.pixels + _headingMargin + 8,
    );
    if (line == null) return null;
    var active = doc.headings.first;
    for (final heading in doc.headings) {
      if (heading.lineNumber > line) break;
      active = heading;
    }
    return active;
  }

  /// The heading whose section is at the top of the rendered view, or null
  /// if nothing is laid out.
  TocItem? _renderedActiveHeading(DocumentModel doc) {
    final laidOut = _headingAnchors.laidOut();
    if (laidOut.isEmpty) return null;
    // A heading the outline scrolled to sits [_headingMargin] below the top.
    final top = _scrollController.position.pixels + _headingMargin + 8;
    var topItem = laidOut.first.$1 - 1;
    for (final (item, offset) in laidOut) {
      if (offset > top) break;
      topItem = item;
    }
    final line = _headingAnchors.headingLineAtItem(topItem);
    if (line == null) return doc.headings.first;
    var active = doc.headings.first;
    for (final heading in doc.headings) {
      if (heading.lineNumber > line) break;
      active = heading;
    }
    return active;
  }

  void _nextSearchMatch() {
    if (!widget.controller.isSearching) return;
    widget.controller.nextSearchMatch();
    _scrollToSearchMatch();
  }

  void _previousSearchMatch() {
    if (!widget.controller.isSearching) return;
    widget.controller.previousSearchMatch();
    _scrollToSearchMatch();
  }

  /// Where a search match is put: a third of the way down the view, so the
  /// lines around it show too.
  static const double _matchShare = 1 / 3;

  /// Scrolls to the line holding the current search match. Split view
  /// scrolls the source pane and lets the rendered pane follow.
  void _scrollToSearchMatch() {
    final doc = widget.controller.currentDocument;
    final index = widget.controller.currentSearchMatch;
    if (doc == null || index < 0) return;
    final line = _lineOf(doc.content, widget.controller.searchMatches[index]);

    _navigation++; // stops an outline pick still settling
    _navigating = false;
    switch (widget.controller.viewMode) {
      case ViewMode.source:
        _revealSourceLine(_scrollController, line);
      case ViewMode.split:
        _sourceTakesLead();
        _revealSourceLine(_sourceScrollController, line);
      case ViewMode.rendered:
        _revealRenderedLine(line.toDouble(), ++_follow);
    }
  }

  void _revealSourceLine(ScrollController controller, int line) {
    if (!controller.hasClients) return;
    final exact = _sourceLines.offsetOf(line);
    if (exact == null) return;
    final position = controller.position;
    controller.animateTo(
      (exact - position.viewportDimension * _matchShare).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOutCubic,
    );
  }

  /// Scrolls the rendered view to source line [line], matched block by
  /// block, stepping through the lazily built list first if its block isn't
  /// laid out yet.
  Future<void> _revealRenderedLine(double line, int follow) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      if (follow != _follow || !mounted || !_scrollController.hasClients) {
        return;
      }
      final exact = _headingAnchors.offsetOfLine(line);
      if (exact != null) {
        final position = _scrollController.position;
        await _scrollController.animateTo(
          (exact - position.viewportDimension * _matchShare).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOutCubic,
        );
        return;
      }
      final item = _headingAnchors.itemAtLine(line);
      if (item == null) {
        // Nothing to match blocks by: go by the line's share of the
        // document instead.
        final doc = widget.controller.currentDocument;
        final total = doc == null ? 0 : _lineCount(doc);
        if (attempt == 0 && total > 0) {
          final position = _scrollController.position;
          await _scrollController.animateTo(
            (position.maxScrollExtent * (line - 1) / total).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOutCubic,
          );
        }
        return;
      }
      if (!_stepTowardsItem(item)) return;
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWideScreen = constraints.maxWidth >= 840;
            final doc = widget.controller.currentDocument;

            return CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                // New File: Cmd+N / Ctrl+N
                const SingleActivator(
                  LogicalKeyboardKey.keyN,
                  meta: true,
                ): () =>
                    widget.controller.newDocument(),
                const SingleActivator(
                  LogicalKeyboardKey.keyN,
                  control: true,
                ): () =>
                    widget.controller.newDocument(),

                // Open File: Cmd+O / Ctrl+O
                const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  meta: true,
                ): () =>
                    widget.controller.openFilePicker(),
                const SingleActivator(
                  LogicalKeyboardKey.keyO,
                  control: true,
                ): () =>
                    widget.controller.openFilePicker(),

                // Save File: Cmd+S / Ctrl+S
                const SingleActivator(
                  LogicalKeyboardKey.keyS,
                  meta: true,
                ): () =>
                    widget.controller.saveCurrentFile(),
                const SingleActivator(
                  LogicalKeyboardKey.keyS,
                  control: true,
                ): () =>
                    widget.controller.saveCurrentFile(),

                // Print Document: Cmd+P / Ctrl+P
                const SingleActivator(
                  LogicalKeyboardKey.keyP,
                  meta: true,
                ): () =>
                    widget.controller.printDocument(),
                const SingleActivator(
                  LogicalKeyboardKey.keyP,
                  control: true,
                ): () =>
                    widget.controller.printDocument(),

                // Reload: Cmd+R / Ctrl+R
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  meta: true,
                ): () =>
                    widget.controller.reloadCurrentFile(),
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  control: true,
                ): () =>
                    widget.controller.reloadCurrentFile(),

                // Readability review: Shift+Cmd+R / Shift+Ctrl+R
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  meta: true,
                  shift: true,
                ): () =>
                    widget.controller.toggleReview(),
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  control: true,
                  shift: true,
                ): () =>
                    widget.controller.toggleReview(),

                // Toggle Sidebar: Cmd+B / Ctrl+B
                const SingleActivator(
                  LogicalKeyboardKey.keyB,
                  meta: true,
                ): () =>
                    _toggleSidebar(isWideScreen),
                const SingleActivator(
                  LogicalKeyboardKey.keyB,
                  control: true,
                ): () =>
                    _toggleSidebar(isWideScreen),

                // Search: Cmd+F / Ctrl+F
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  meta: true,
                ): () =>
                    widget.controller.toggleSearching(),
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  control: true,
                ): () =>
                    widget.controller.toggleSearching(),

                // Next and previous search match: Cmd+G / Shift+Cmd+G
                const SingleActivator(LogicalKeyboardKey.keyG, meta: true):
                    _nextSearchMatch,
                const SingleActivator(
                  LogicalKeyboardKey.keyG,
                  meta: true,
                  shift: true,
                ): _previousSearchMatch,
                const SingleActivator(LogicalKeyboardKey.keyG, control: true):
                    _nextSearchMatch,
                const SingleActivator(
                  LogicalKeyboardKey.keyG,
                  control: true,
                  shift: true,
                ): _previousSearchMatch,

                // Settings: Ctrl+, (on macOS, Cmd+, comes from the app menu)
                const SingleActivator(
                  LogicalKeyboardKey.comma,
                  control: true,
                ): () =>
                    showSettingsDialog(context, widget.controller),

                // Zoom In: Cmd + / Cmd =
                const SingleActivator(
                  LogicalKeyboardKey.equal,
                  meta: true,
                ): () =>
                    widget.controller.zoomIn(),
                const SingleActivator(
                  LogicalKeyboardKey.equal,
                  control: true,
                ): () =>
                    widget.controller.zoomIn(),

                // Zoom Out: Cmd -
                const SingleActivator(
                  LogicalKeyboardKey.minus,
                  meta: true,
                ): () =>
                    widget.controller.zoomOut(),
                const SingleActivator(
                  LogicalKeyboardKey.minus,
                  control: true,
                ): () =>
                    widget.controller.zoomOut(),

                // Reset Zoom: Cmd 0
                const SingleActivator(
                  LogicalKeyboardKey.digit0,
                  meta: true,
                ): () =>
                    widget.controller.resetZoom(),
                const SingleActivator(
                  LogicalKeyboardKey.digit0,
                  control: true,
                ): () =>
                    widget.controller.resetZoom(),

                // Theme Toggle: Cmd + T / Ctrl + T
                const SingleActivator(
                  LogicalKeyboardKey.keyT,
                  meta: true,
                ): () =>
                    widget.controller.toggleTheme(),
                const SingleActivator(
                  LogicalKeyboardKey.keyT,
                  control: true,
                ): () =>
                    widget.controller.toggleTheme(),

                // Help: F1 on Windows and Linux (Mac keyboards need fn+F1)
                const SingleActivator(LogicalKeyboardKey.f1): () =>
                    widget.controller.showHelpWindow(),

                // View Modes: Cmd + 1/2/3
                const SingleActivator(
                  LogicalKeyboardKey.digit1,
                  meta: true,
                ): () =>
                    widget.controller.setViewMode(ViewMode.rendered),
                const SingleActivator(
                  LogicalKeyboardKey.digit2,
                  meta: true,
                ): () =>
                    widget.controller.setViewMode(ViewMode.split),
                const SingleActivator(
                  LogicalKeyboardKey.digit3,
                  meta: true,
                ): () =>
                    widget.controller.setViewMode(ViewMode.source),
              },
              child: Focus(
                focusNode: _focusNode,
                autofocus: true,
                child: DropTargetZone(
                  onFileDropped: (path) => widget.controller.openFile(path),
                  onDraggingChanged: (isDragging) =>
                      widget.controller.setDragging(isDragging),
                  child: Scaffold(
                    key: _scaffoldKey,
                    appBar: AppToolbar(
                      controller: widget.controller,
                      isCompact: !isWideScreen,
                      onToggleSidebar: () => _toggleSidebar(isWideScreen),
                    ),
                    drawer: (!isWideScreen && doc != null)
                        ? Drawer(
                            child: SafeArea(
                              child: TocSidebar(
                                headings: doc.headings,
                                onHeadingSelected: (item) {
                                  Navigator.of(context).pop();
                                  _scrollToHeading(item);
                                },
                                onClose: () => Navigator.of(context).pop(),
                              ),
                            ),
                          )
                        : null,
                    body: Stack(
                      children: [
                        Column(
                          children: [
                            // Main Content Area (Sidebar + Document)
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Desktop Table of Contents Sidebar
                                  if (isWideScreen &&
                                      widget.controller.isSidebarOpen &&
                                      doc != null)
                                    TocSidebar(
                                      headings: doc.headings,
                                      onHeadingSelected: _scrollToHeading,
                                      activeHeading: _activeHeading,
                                    ),

                                  // Document Area or Empty State, with the
                                  // status bar under the document only, so
                                  // the sidebar runs the full window height.
                                  Expanded(
                                    child: Column(
                                      children: [
                                        Expanded(
                                          child: widget.controller.isLoading
                                              ? const Center(
                                                  child:
                                                      CircularProgressIndicator(),
                                                )
                                              : doc != null
                                              ? _buildDocumentView(doc)
                                              : EmptyStateView(
                                                  controller: widget.controller,
                                                ),
                                        ),
                                        if (doc != null)
                                          DocumentStatusBar(
                                            document: doc,
                                            controller: widget.controller,
                                          ),
                                      ],
                                    ),
                                  ),

                                  // Readability review results
                                  if (widget.controller.isReviewing &&
                                      doc != null)
                                    ReadabilityPanel(
                                      controller: widget.controller,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // Search Bar Overlay
                        if (widget.controller.isSearching && doc != null)
                          Positioned(
                            top: 12,
                            right: 24,
                            child: SearchBarOverlay(
                              matchCount:
                                  widget.controller.searchMatches.length,
                              currentMatch:
                                  widget.controller.currentSearchMatch,
                              onSearchChanged: (query) {
                                widget.controller.setSearchQuery(query);
                                _scrollToSearchMatch();
                              },
                              onNext: _nextSearchMatch,
                              onPrevious: _previousSearchMatch,
                              onClose: () => widget.controller.clearSearch(),
                            ),
                          ),

                        // Slide-over Help Panel Overlay
                        Positioned.fill(
                          child: HelpPanel(
                            controller: widget.controller,
                            isOpen: widget.controller.isHelpWindowOpen,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// The query to highlight: only while the search bar is open.
  String get _highlightQuery =>
      widget.controller.isSearching ? widget.controller.searchQuery : '';

  /// Where the current search match starts in the source, or null.
  int? get _currentMatchOffset {
    final index = widget.controller.currentSearchMatch;
    if (!widget.controller.isSearching || index < 0) return null;
    return widget.controller.searchMatches[index];
  }

  /// The current search match in the rendered view: the list item of the
  /// block that holds it, and which match it is within that block. Null if
  /// the blocks couldn't be matched to the source.
  (int, int)? _currentRenderedMatch(DocumentModel doc) {
    final offset = _currentMatchOffset;
    if (offset == null) return null;
    final block = _headingAnchors.blockOfLine(_lineOf(doc.content, offset));
    if (block == null) return null;
    final (item, startLine) = block;
    var blockStart = 0;
    for (var line = 1; line < startLine; line++) {
      blockStart = doc.content.indexOf('\n', blockStart) + 1;
    }
    final before = widget.controller.searchMatches
        .where((m) => m >= blockStart && m < offset)
        .length;
    return (item, before);
  }

  /// The line (counting from one) that holds character [offset].
  static int _lineOf(String content, int offset) {
    var line = 1;
    for (
      var i = content.indexOf('\n');
      i >= 0 && i < offset;
      i = content.indexOf('\n', i + 1)
    ) {
      line++;
    }
    return line;
  }

  Widget _buildDocumentView(dynamic doc) {
    switch (widget.controller.viewMode) {
      case ViewMode.rendered:
        return MarkdownView(
          document: doc,
          scaleFactor: widget.controller.textScaleFactor,
          scrollController: _scrollController,
          onNavigateToHeading: _scrollToHeading,
          headingAnchors: _headingAnchors,
          searchQuery: _highlightQuery,
          currentSearchMatch: _currentRenderedMatch(doc),
        );
      case ViewMode.split:
        return SplitView(
          document: doc,
          scaleFactor: widget.controller.textScaleFactor,
          scrollController: _scrollController,
          onNavigateToHeading: _scrollToHeading,
          headingAnchors: _headingAnchors,
          sourceScrollController: _sourceScrollController,
          sourceLines: _sourceLines,
          onSourceActivity: _sourceTakesLead,
          onRenderedActivity: _renderedTakesLead,
          searchQuery: _highlightQuery,
          currentSearchOffset: _currentMatchOffset,
          currentRenderedMatch: _currentRenderedMatch(doc),
          onContentChanged: (text) {
            // Typing scrolls the source pane to the cursor, so it leads.
            _sourceTakesLead();
            widget.controller.updateContent(text);
          },
          review: widget.controller.readabilityReport,
        );
      case ViewMode.source:
        return RawMarkdownView(
          document: doc,
          scaleFactor: widget.controller.textScaleFactor,
          scrollController: _scrollController,
          onChanged: (text) => widget.controller.updateContent(text),
          review: widget.controller.readabilityReport,
          lineOffsets: _sourceLines,
          searchQuery: _highlightQuery,
          currentSearchOffset: _currentMatchOffset,
        );
    }
  }
}
