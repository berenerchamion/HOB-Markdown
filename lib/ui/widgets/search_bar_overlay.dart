import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class SearchBarOverlay extends StatefulWidget {
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClose;
  final int matchCount;

  /// The match the document is scrolled to, counting from zero, or -1.
  final int currentMatch;

  /// Go to the next or previous match. Return and Shift+Return in the
  /// field do the same.
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  const SearchBarOverlay({
    super.key,
    required this.onSearchChanged,
    required this.onClose,
    this.matchCount = 0,
    this.currentMatch = -1,
    this.onNext,
    this.onPrevious,
  });

  @override
  State<SearchBarOverlay> createState() => _SearchBarOverlayState();
}

class _SearchBarOverlayState extends State<SearchBarOverlay> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  void _onTextChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: 360,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): () =>
                    widget.onNext?.call(),
                const SingleActivator(
                  LogicalKeyboardKey.enter,
                  shift: true,
                ): () =>
                    widget.onPrevious?.call(),
                const SingleActivator(LogicalKeyboardKey.escape):
                    widget.onClose,
              },
              child: _field(theme, colorScheme),
            ),
          ),
          if (_textController.text.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                widget.matchCount == 0
                    ? 'No matches'
                    : '${widget.currentMatch + 1} of ${widget.matchCount}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
            tooltip: 'Previous match (⇧⌘G)',
            onPressed: widget.matchCount == 0 ? null : widget.onPrevious,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            tooltip: 'Next match (⌘G)',
            onPressed: widget.matchCount == 0 ? null : widget.onNext,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Close (Esc)',
            onPressed: widget.onClose,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _field(ThemeData theme, ColorScheme colorScheme) => TextField(
    controller: _textController,
    focusNode: _focusNode,
    onChanged: widget.onSearchChanged,
    style: theme.textTheme.bodyMedium,
    decoration: InputDecoration(
      hintText: 'Search in document...',
      hintStyle: theme.textTheme.bodySmall?.copyWith(
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
      ),
      isDense: true,
      border: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
    ),
  );
}
