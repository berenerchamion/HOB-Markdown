import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../models/document_model.dart';
import '../models/readability_settings.dart';
import '../services/file_service.dart';
import '../services/markdown_parser_service.dart';
import '../services/print_service.dart';
import '../services/readability_service.dart';
import '../services/settings_service.dart';

enum ViewMode { rendered, split, source }

class ReaderController extends ChangeNotifier {
  final FileService _fileService;
  final PrintService _printService;
  final SettingsService _settingsService;

  AppSettings _settings;
  DocumentModel? _currentDocument;
  ViewMode _viewMode = ViewMode.rendered;
  bool _isLoading = false;
  String? _errorMessage;
  double _textScaleFactor = 1.0;
  bool _isSidebarOpen = true;
  bool _isDraggingOver = false;
  final List<String> _recentFiles = [];
  bool _isSearching = false;
  String _searchQuery = '';
  bool _isDirty = false;
  bool _isHelpWindowOpen = false;

  // Readability review. Off at every launch, on purpose: highlights only
  // appear when someone asks for them, so they never interrupt writing.
  bool _isReviewing = false;
  ReadabilityReport? _report;

  // Getters
  FileService get fileService => _fileService;
  PrintService get printService => _printService;
  AppSettings get settings => _settings;
  DocumentModel? get currentDocument => _currentDocument;
  ViewMode get viewMode => _viewMode;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  double get textScaleFactor => _textScaleFactor;
  bool get isSidebarOpen => _isSidebarOpen;
  ThemeMode get themeMode => _settings.themeMode;
  bool get isDraggingOver => _isDraggingOver;
  bool get autoReloadEnabled => _settings.liveReload;
  List<String> get recentFiles => List.unmodifiable(_recentFiles);
  bool get isSearching => _isSearching;
  String get searchQuery => _searchQuery;

  /// Where the search query occurs in the document, as character offsets,
  /// ignoring case. Cached per query and content.
  List<int> get searchMatches {
    final content = _currentDocument?.content ?? '';
    if (!identical(content, _matchedContent) || _searchQuery != _matchedQuery) {
      _matchedContent = content;
      _matchedQuery = _searchQuery;
      _matches = _searchQuery.trim().isEmpty
          ? const []
          : [
              for (final match in RegExp(
                RegExp.escape(_searchQuery),
                caseSensitive: false,
              ).allMatches(content))
                match.start,
            ];
    }
    return _matches;
  }

  String? _matchedContent;
  String? _matchedQuery;
  List<int> _matches = const [];

  int _searchIndex = 0;

  /// The match the search is on, counting from zero, or -1 if nothing
  /// matches. Stays in range when an edit removes matches.
  int get currentSearchMatch {
    final count = searchMatches.length;
    if (count == 0) return -1;
    return _searchIndex.clamp(0, count - 1);
  }

  /// Moves to the next match, wrapping round to the first.
  void nextSearchMatch() => _stepSearch(1);

  /// Moves to the previous match, wrapping round to the last.
  void previousSearchMatch() => _stepSearch(-1);

  void _stepSearch(int step) {
    final count = searchMatches.length;
    if (count == 0) return;
    _searchIndex = (currentSearchMatch + step) % count;
    notifyListeners();
  }

  bool get isDirty => _isDirty;
  bool get isHelpWindowOpen => _isHelpWindowOpen;
  bool get hasDocument => _currentDocument != null;
  bool get isReviewing => _isReviewing;

  /// The analysis of the current document, or null when review is off.
  /// Worked out on first use and cached until the text or the readability
  /// settings change.
  ReadabilityReport? get readabilityReport {
    final doc = _currentDocument;
    if (!_isReviewing || doc == null) return null;
    final cached = _report;
    if (cached != null &&
        cached.source == doc.content &&
        _reportSettings == _settings.readability) {
      return cached;
    }
    _reportSettings = _settings.readability;
    return _report = ReadabilityService.analyze(
      doc.content,
      _settings.readability,
    );
  }

  ReadabilitySettings? _reportSettings;

  void toggleReview() {
    _isReviewing = !_isReviewing;
    if (!_isReviewing) _report = null;
    notifyListeners();
  }

  ReaderController({
    String? initialFilePath,
    FileService? fileService,
    PrintService? printService,
    SettingsService? settingsService,
    AppSettings initialSettings = const AppSettings(),
  }) : _fileService = fileService ?? FileService(),
       _printService = printService ?? const PrintService(),
       _settingsService = settingsService ?? SettingsService(),
       _settings = initialSettings {
    if (initialFilePath != null) {
      openFile(initialFilePath);
    } else {
      // Initialise with sample guide document
      _currentDocument = _fileService.getSampleDocument();
    }
  }

  void updateContent(String newContent) {
    if (_currentDocument == null || _currentDocument!.content == newContent) {
      return;
    }

    final headings = MarkdownParserService.extractHeadings(newContent);
    final wordCount = MarkdownParserService.countWords(newContent);
    final charCount = MarkdownParserService.countCharacters(newContent);
    final lineCount = MarkdownParserService.countLines(newContent);
    final readingTime = MarkdownParserService.calculateReadingTimeMinutes(
      wordCount,
    );

    _currentDocument = _currentDocument!.copyWith(
      content: newContent,
      headings: headings,
      wordCount: wordCount,
      charCount: charCount,
      lineCount: lineCount,
      readingTimeMinutes: readingTime,
      byteSize: newContent.length,
    );
    _isDirty = true;
    notifyListeners();
  }

  Future<bool> saveCurrentFile() async {
    if (_currentDocument == null) return false;

    if (_currentDocument!.path == null) {
      return await saveFileAs();
    }

    try {
      final savedDoc = await _fileService.saveFile(
        _currentDocument!.path!,
        _currentDocument!.content,
      );
      _currentDocument = savedDoc;
      _isDirty = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Failed to save file: ${e.toString()}';
      debugPrint('HOB Markdown: Failed to save file: $e');
      notifyListeners();
      return false;
    }
  }

  Future<bool> saveFileAs() async {
    if (_currentDocument == null) return false;

    try {
      final suggested = _currentDocument!.fileName.endsWith('.md')
          ? _currentDocument!.fileName
          : '${_currentDocument!.fileName}.md';
      final path = await _fileService.pickSavePath(
        suggestedName: suggested,
        content: _currentDocument!.content,
      );
      if (path != null) {
        final savedDoc = await _fileService.buildDocumentModelFromDisk(
          path,
          _currentDocument!.content,
        );
        _currentDocument = savedDoc;
        _isDirty = false;

        // Add to recent files
        _recentFiles.remove(path);
        _recentFiles.insert(0, path);

        if (autoReloadEnabled) {
          _setupFileWatcher(path);
        }

        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      _errorMessage = 'Failed to save file as: ${e.toString()}';
      debugPrint('HOB Markdown: Failed to save file as: $e');
      notifyListeners();
      return false;
    }
  }

  void setDragging(bool isDragging) {
    if (_isDraggingOver != isDragging) {
      _isDraggingOver = isDragging;
      notifyListeners();
    }
  }

  void toggleSidebar() {
    _isSidebarOpen = !_isSidebarOpen;
    notifyListeners();
  }

  void setSidebarOpen(bool isOpen) {
    if (_isSidebarOpen != isOpen) {
      _isSidebarOpen = isOpen;
      notifyListeners();
    }
  }

  void setViewMode(ViewMode mode) {
    if (_viewMode != mode) {
      _viewMode = mode;
      notifyListeners();
    }
  }

  /// Applies [next] and saves it. Every persistent preference goes through
  /// here, so the menu, toolbar and settings dialog all stay in step.
  void updateSettings(AppSettings next) {
    if (next == _settings) return;
    final liveReloadChanged = next.liveReload != _settings.liveReload;
    _settings = next;
    if (liveReloadChanged) {
      if (next.liveReload && _currentDocument?.path != null) {
        _setupFileWatcher(_currentDocument!.path!);
      } else {
        _fileService.stopWatchingFile();
      }
    }
    notifyListeners();
    _settingsService.save(next);
  }

  void toggleTheme() {
    final next = switch (themeMode) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    };
    setThemeMode(next);
  }

  void setThemeMode(ThemeMode mode) {
    updateSettings(_settings.copyWith(themeMode: mode));
  }

  void zoomIn() {
    if (_textScaleFactor < 2.0) {
      _textScaleFactor = (_textScaleFactor + 0.1).clamp(0.7, 2.0);
      notifyListeners();
    }
  }

  void zoomOut() {
    if (_textScaleFactor > 0.7) {
      _textScaleFactor = (_textScaleFactor - 0.1).clamp(0.7, 2.0);
      notifyListeners();
    }
  }

  void resetZoom() {
    if (_textScaleFactor != 1.0) {
      _textScaleFactor = 1.0;
      notifyListeners();
    }
  }

  void toggleAutoReload() {
    updateSettings(_settings.copyWith(liveReload: !_settings.liveReload));
  }

  void toggleSearching() {
    _isSearching = !_isSearching;
    if (!_isSearching) {
      _searchQuery = '';
    }
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _searchIndex = 0;
    notifyListeners();
  }

  void clearSearch() {
    _searchQuery = '';
    _isSearching = false;
    notifyListeners();
  }

  Future<void> openFile(String filePath) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final doc = await _fileService.loadFile(filePath);
      _currentDocument = doc;
      _viewMode = ViewMode.rendered;
      _isLoading = false;
      _isDirty = false;

      // Update recent files
      _recentFiles.remove(filePath);
      _recentFiles.insert(0, filePath);
      if (_recentFiles.length > 10) {
        _recentFiles.removeLast();
      }

      if (autoReloadEnabled) {
        _setupFileWatcher(filePath);
      }

      notifyListeners();
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Failed to load file: ${e.toString()}';
      debugPrint('HOB Markdown: Failed to open file: $e');
      _currentDocument ??= _fileService.getSampleDocument();
      notifyListeners();
    }
  }

  Future<void> openFilePicker() async {
    try {
      final path = await _fileService.pickMarkdownFile();
      if (path != null) await openFile(path);
    } catch (e) {
      debugPrint('HOB Markdown: file picker failed: $e');
      _errorMessage = 'Could not open the file picker: $e';
      notifyListeners();
    }
  }

  Future<void> reloadCurrentFile() async {
    if (_currentDocument?.path != null) {
      final currentMode = _viewMode;
      await openFile(_currentDocument!.path!);
      _viewMode = currentMode;
      notifyListeners();
    }
  }

  void newDocument() {
    _fileService.stopWatchingFile();
    _errorMessage = null;
    _isDirty = false;
    const initialContent =
        '# Untitled Document\n\nStart typing your markdown here...\n';
    final headings = MarkdownParserService.extractHeadings(initialContent);
    final wordCount = MarkdownParserService.countWords(initialContent);
    final charCount = MarkdownParserService.countCharacters(initialContent);
    final lineCount = MarkdownParserService.countLines(initialContent);
    final readingTime = MarkdownParserService.calculateReadingTimeMinutes(
      wordCount,
    );

    _currentDocument = DocumentModel(
      path: null,
      fileName: 'Untitled.md',
      content: initialContent,
      byteSize: initialContent.length,
      headings: headings,
      wordCount: wordCount,
      charCount: charCount,
      lineCount: lineCount,
      readingTimeMinutes: readingTime,
      lastModified: DateTime.now(),
    );
    if (_viewMode == ViewMode.rendered) {
      _viewMode = ViewMode.split;
    }
    notifyListeners();
  }

  void loadSampleDocument() {
    _fileService.stopWatchingFile();
    _errorMessage = null;
    _isDirty = false;
    _currentDocument = _fileService.getSampleDocument();
    notifyListeners();
  }

  void showHelpWindow() {
    if (!_isHelpWindowOpen) {
      _isHelpWindowOpen = true;
      notifyListeners();
    }
  }

  void hideHelpWindow() {
    if (_isHelpWindowOpen) {
      _isHelpWindowOpen = false;
      notifyListeners();
    }
  }

  void toggleHelpWindow() {
    _isHelpWindowOpen = !_isHelpWindowOpen;
    notifyListeners();
  }

  /// Prints the rendered Markdown document using the operating system's
  /// native print function.
  Future<void> printDocument() async {
    final doc = _currentDocument;
    if (doc == null) return;

    try {
      await _printService.printDocument(doc);
    } catch (e) {
      _errorMessage = 'Failed to print document: $e';
      debugPrint('HOB Markdown: Failed to print the document: $e');
      notifyListeners();
    }
  }

  void clearDocument() {
    _fileService.stopWatchingFile();
    _currentDocument = null;
    _errorMessage = null;
    _isDirty = false;
    notifyListeners();
  }

  void removeRecentFile(String path) {
    _recentFiles.remove(path);
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void _setupFileWatcher(String filePath) {
    _fileService.startWatchingFile(filePath, () {
      reloadCurrentFile();
    });
  }

  @override
  void dispose() {
    _fileService.dispose();
    super.dispose();
  }
}
