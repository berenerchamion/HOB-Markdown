import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'models/app_settings.dart';
import 'services/file_open_service.dart';
import 'services/settings_service.dart';
import 'services/window_service.dart';
import 'state/reader_controller.dart';
import 'theme/app_theme.dart';
import 'ui/reader_screen.dart';
import 'ui/widgets/app_menu_bar.dart';
import 'ui/widgets/unsaved_changes_dialog.dart';
import 'services/file_service.dart';
import 'app_info.dart';

void main(List<String> args) async {
  FlutterError.onError = (details) {
    FlutterError.presentError(details); // keep the normal console output
    debugPrint('Unhandled Flutter error: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Unhandled async error: $error\n$stack');
    return true; // handled, so the app keeps running
  };

  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/LICENSE-2.0.txt');
    yield LicenseEntryWithLineBreaks(['House of Beor Markdown'], license);
  });

  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Open Font License'], license);
  });

  // Bundled UI and code fonts, both SIL Open Font License 1.1.
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/OFL-Inter.txt');
    yield LicenseEntryWithLineBreaks(['Inter font'], license);
  });

  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/OFL-JetBrainsMono.txt');
    yield LicenseEntryWithLineBreaks(['JetBrains Mono font'], license);
  });

  // Load app info before starting the app
  // - especially the app version number to use across the app
  AppInfo.load();

  String? initialFilePath;
  try {
    initialFilePath = await FileOpenService.getInitialFile();
  } catch (_) {
    // Ignore channel errors on unsupported platforms
  }

  if (initialFilePath == null && args.isNotEmpty) {
    for (final arg in args) {
      if (!arg.startsWith('-')) {
        initialFilePath = arg;
        break;
      }
    }
  }
  await FileService.preloadWelcomeGuide();

  // Loaded before the first frame so the app opens in the saved theme.
  final settingsService = SettingsService(
    store: SharedPreferencesSettingsStore(),
  );
  final settings = await settingsService.load();

  runApp(
    MarkdownReaderApp(
      initialFilePath: initialFilePath,
      settingsService: settingsService,
      initialSettings: settings,
    ),
  );
}

class MarkdownReaderApp extends StatefulWidget {
  final String? initialFilePath;

  /// Defaults to an in-memory store, so tests never write real preferences.
  final SettingsService? settingsService;
  final AppSettings initialSettings;

  const MarkdownReaderApp({
    super.key,
    this.initialFilePath,
    this.settingsService,
    this.initialSettings = const AppSettings(),
  });

  @override
  State<MarkdownReaderApp> createState() => _MarkdownReaderAppState();
}

class _MarkdownReaderAppState extends State<MarkdownReaderApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final ReaderController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ReaderController(
      initialFilePath: widget.initialFilePath,
      settingsService: widget.settingsService,
      initialSettings: widget.initialSettings,
    );

    FileOpenService.setFileOpenListener((filePath) async {
      await _handleIncomingFile(filePath);
    });

    WindowService.init();
    _controller.addListener(_syncWindow);
    _syncWindow();
  }

  /// The macOS title bar is hidden, so the window title and the edited dot
  /// are set natively; macOS shows them in Mission Control, the Dock and the
  /// close button.
  void _syncWindow() {
    final doc = _controller.currentDocument;
    WindowService.setDocument(
      title: _windowTitle,
      path: doc?.path,
      edited: _controller.isDirty,
    );
  }

  String get _windowTitle {
    final fileName = _controller.currentDocument?.fileName;
    return fileName != null ? '$fileName — HOB Markdown' : 'HOB Markdown';
  }

  Future<void> _handleIncomingFile(String filePath) async {
    debugPrint(
      'HOB Markdown: _handleIncomingFile $filePath mounted=$mounted dirty=${_controller.isDirty}',
    );

    if (!mounted) return;

    if (_controller.isDirty) {
      final context = _navigatorKey.currentContext;
      if (context != null) {
        final action = await UnsavedChangesDialog.show(
          context,
          currentDocumentName:
              _controller.currentDocument?.fileName ?? 'Untitled',
          newDocumentName: p.basename(filePath),
        );

        if (action == UnsavedChangesAction.save) {
          final saved = await _controller.saveCurrentFile();
          if (saved) {
            await _controller.openFile(filePath);
          }
        } else if (action == UnsavedChangesAction.discard) {
          await _controller.openFile(filePath);
        }
        // If cancel or dismissed, keep existing document & edits
        return;
      }
    }

    await _controller.openFile(filePath);
  }

  @override
  void dispose() {
    _controller.removeListener(_syncWindow);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: _windowTitle,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: _controller.themeMode,
          home: AppMenuBar(
            controller: _controller,
            child: ReaderScreen(controller: _controller),
          ),
        );
      },
    );
  }
}
