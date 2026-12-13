import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../state/reader_controller.dart';
import 'about_dialog.dart';
import 'settings_dialog.dart';
import '../../app_info.dart';

class AppMenuBar extends StatelessWidget {
  final ReaderController controller;
  final Widget child;

  const AppMenuBar({super.key, required this.controller, required this.child});

  /// Sends a standard editing command to whatever has keyboard focus: the
  /// source editor, the search field, or the rendered view's selection.
  /// Each handles the same intents its own keyboard shortcuts use, so the
  /// menu item and the key always do the same thing, and nothing happens
  /// where the command doesn't apply.
  static void invokeOnFocus(Intent intent) {
    final context = primaryFocus?.context;
    if (context == null) return;
    Actions.maybeInvoke(context, intent);
  }

  static PlatformMenuItem _editItem(
    String label,
    LogicalKeyboardKey key,
    Intent intent, {
    bool shift = false,
  }) => PlatformMenuItem(
    label: label,
    shortcut: SingleActivator(key, meta: true, shift: shift),
    onSelected: () => invokeOnFocus(intent),
  );

  @override
  Widget build(BuildContext context) {
    return PlatformMenuBar(
      menus: <PlatformMenuItem>[
        // Application Menu (HOB Markdown)
        PlatformMenu(
          label: 'HOB Markdown',
          menus: <PlatformMenuItem>[
            PlatformMenuItem(
              label: 'About HOB Markdown',
              onSelected: () {
                showAboutDialog(
                  context: context,
                  applicationName: 'House of Beor Markdown',
                  applicationVersion: AppInfo.version,
                  applicationIcon: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Image.asset(
                      'assets/icon/about_icon.png',
                      width: 32,
                      height: 32,
                      fit: BoxFit.cover,
                    ),
                  ),
                  applicationLegalese:
                      '© 2026 House of Beor. All rights reserved.',
                  children: const [
                    SizedBox(height: 16),
                    Text(
                      'A modern Markdown viewer and editor built with Material Design 3 and Flutter.',
                    ),
                  ],
                );
              },
            ),
            PlatformMenuItem(
              label: "HOB Markdown License",
              onSelected: () {
                showAppAboutDialog(context);
              },
            ),
            PlatformMenuItem(
              label: 'Settings…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.comma,
                meta: true,
              ),
              onSelected: () => showSettingsDialog(context, controller),
            ),
            // Standard macOS app-menu items. Hide owns ⌘H on every Mac app,
            // so no app shortcut may use it.
            if (PlatformProvidedMenuItem.hasMenu(
              PlatformProvidedMenuItemType.hide,
            ))
              const PlatformMenuItemGroup(
                members: [
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hide,
                  ),
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hideOtherApplications,
                  ),
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.showAllApplications,
                  ),
                ],
              ),
            if (PlatformProvidedMenuItem.hasMenu(
              PlatformProvidedMenuItemType.quit,
            ))
              const PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.quit,
              ),
          ],
        ),

        // File Menu
        PlatformMenu(
          label: 'File',
          menus: <PlatformMenuItem>[
            PlatformMenuItem(
              label: 'New Document',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyN,
                meta: true,
              ),
              onSelected: () => controller.newDocument(),
            ),
            PlatformMenuItem(
              label: 'Open…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyO,
                meta: true,
              ),
              onSelected: () => controller.openFilePicker(),
            ),
            PlatformMenuItem(
              label: 'Save',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyS,
                meta: true,
              ),
              onSelected: controller.hasDocument
                  ? () => controller.saveCurrentFile()
                  : null,
            ),
            PlatformMenuItem(
              label: 'Save As…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyS,
                meta: true,
                shift: true,
              ),
              onSelected: controller.hasDocument
                  ? () => controller.saveFileAs()
                  : null,
            ),
            PlatformMenuItem(
              label: 'Reload File',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyR,
                meta: true,
              ),
              onSelected: controller.currentDocument?.path != null
                  ? () => controller.reloadCurrentFile()
                  : null,
            ),
            PlatformMenuItem(
              label: 'Close Document',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyW,
                meta: true,
              ),
              onSelected: controller.hasDocument
                  ? () => controller.clearDocument()
                  : null,
            ),
          ],
        ),

        // Edit Menu: the standard macOS items and shortcuts.
        PlatformMenu(
          label: 'Edit',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: [
                _editItem(
                  'Undo',
                  LogicalKeyboardKey.keyZ,
                  const UndoTextIntent(SelectionChangedCause.keyboard),
                ),
                _editItem(
                  'Redo',
                  LogicalKeyboardKey.keyZ,
                  const RedoTextIntent(SelectionChangedCause.keyboard),
                  shift: true,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: [
                _editItem(
                  'Cut',
                  LogicalKeyboardKey.keyX,
                  const CopySelectionTextIntent.cut(
                    SelectionChangedCause.keyboard,
                  ),
                ),
                _editItem(
                  'Copy',
                  LogicalKeyboardKey.keyC,
                  CopySelectionTextIntent.copy,
                ),
                _editItem(
                  'Paste',
                  LogicalKeyboardKey.keyV,
                  const PasteTextIntent(SelectionChangedCause.keyboard),
                ),
                _editItem(
                  'Select All',
                  LogicalKeyboardKey.keyA,
                  const SelectAllTextIntent(SelectionChangedCause.keyboard),
                ),
              ],
            ),
            PlatformMenuItem(
              label: 'Find in Document…',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyF,
                meta: true,
              ),
              onSelected: controller.hasDocument
                  ? () => controller.toggleSearching()
                  : null,
            ),
          ],
        ),

        // View Menu
        PlatformMenu(
          label: 'View',
          menus: <PlatformMenuItem>[
            PlatformMenuItem(
              label: 'Rendered View',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.digit1,
                meta: true,
              ),
              onSelected: () => controller.setViewMode(ViewMode.rendered),
            ),
            PlatformMenuItem(
              label: 'Split View',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.digit2,
                meta: true,
              ),
              onSelected: () => controller.setViewMode(ViewMode.split),
            ),
            PlatformMenuItem(
              label: 'Source View',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.digit3,
                meta: true,
              ),
              onSelected: () => controller.setViewMode(ViewMode.source),
            ),
            PlatformMenuItem(
              label: 'Zoom In',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.equal,
                meta: true,
              ),
              onSelected: () => controller.zoomIn(),
            ),
            PlatformMenuItem(
              label: 'Zoom Out',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.minus,
                meta: true,
              ),
              onSelected: () => controller.zoomOut(),
            ),
            PlatformMenuItem(
              label: 'Actual Size (Reset Zoom)',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.digit0,
                meta: true,
              ),
              onSelected: () => controller.resetZoom(),
            ),
            PlatformMenuItem(
              label: 'Toggle Outline Sidebar',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyB,
                meta: true,
              ),
              onSelected: () => controller.toggleSidebar(),
            ),
            PlatformMenuItem(
              label: controller.isReviewing
                  ? 'Hide Readability Review'
                  : 'Readability Review',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyR,
                meta: true,
                shift: true,
              ),
              onSelected: controller.hasDocument
                  ? controller.toggleReview
                  : null,
            ),
            PlatformMenuItem(
              label: 'Toggle Theme (Light / Dark)',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyT,
                meta: true,
              ),
              onSelected: () => controller.toggleTheme(),
            ),
          ],
        ),

        // Help Menu
        PlatformMenu(
          label: 'Help',
          menus: <PlatformMenuItem>[
            PlatformMenuItem(
              label: 'Welcome Guide & Shortcuts',
              // No shortcut: macOS reserves ⇧⌘/ (⌘?) system-wide for
              // "Show Help menu", so an app shortcut there never fires.
              onSelected: () => controller.showHelpWindow(),
            ),
          ],
        ),
      ],
      child: child,
    );
  }
}
