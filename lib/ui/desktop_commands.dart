import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/locale_controller.dart';
import '../theme/brand.dart';

/// The keys every main screen (monitor, recording, bus monitor) shares, and that the macOS menu
/// bar shows: ⌘F / Ctrl+F search, ⌘K / Ctrl+K clear, ⌘E / Ctrl+E export. Pause is the space bar
/// while the screen itself has the focus (a space in a field or on a focused button keeps its
/// meaning), so it has no key in the menu.
abstract final class DeskKeys {
  static bool get _apple => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => true,
    _ => false,
  };

  static SingleActivator _command(LogicalKeyboardKey key) => SingleActivator(key, meta: _apple, control: !_apple);

  static SingleActivator get search => _command(LogicalKeyboardKey.keyF);
  static SingleActivator get clear => _command(LogicalKeyboardKey.keyK);
  static SingleActivator get export => _command(LogicalKeyboardKey.keyE);
  static const pause = SingleActivator(LogicalKeyboardKey.space);
}

/// What the screen in front offers to the keyboard and the menu bar; `null` where it has nothing.
@immutable
class DeskActions {
  const DeskActions({this.search, this.pause, this.paused = false, this.clear, this.export});

  final VoidCallback? search;
  final VoidCallback? pause;

  /// Whether [pause] currently resumes (menu label).
  final bool paused;
  final VoidCallback? clear;
  final VoidCallback? export;

  /// What the menu bar shows of these actions: which exist and the pause label. New closures
  /// with the same shape (every rebuild of a screen) change nothing there.
  ({bool search, bool pause, bool paused, bool clear, bool export}) get shape =>
      (search: search != null, pause: pause != null, paused: paused, clear: clear != null, export: export != null);
}

/// The actions of the main screens, newest in front: the menu bar shows those of the screen whose
/// route is the current one.
class DesktopCommands extends ChangeNotifier {
  DesktopCommands._();

  static final instance = DesktopCommands._();

  final _entries = <Object, ({DeskActions actions, bool current})>{};
  var _scheduled = false;

  /// The actions of the screen in front, or none.
  DeskActions get current => _front?.actions ?? const DeskActions();

  ({Object owner, DeskActions actions})? get _front {
    for (final MapEntry(:key, :value) in _entries.entries.toList().reversed) {
      if (value.current) return (owner: key, actions: value.actions);
    }
    return null;
  }

  /// What the menu bar depends on: which screen is in front and the [DeskActions.shape] of its
  /// actions.
  Object? get _menuState => switch (_front) {
    final f? => (f.owner, f.actions.shape),
    null => null,
  };

  /// Registers [actions]. Listeners hear of it only when the menu bar would look different: a
  /// screen rebuilding many times a second (the bus monitor) must not send the menus to the
  /// platform each time. The menu items call [current] when selected, so they always reach the
  /// newest callbacks.
  void _set(Object owner, DeskActions actions, {required bool current}) {
    final before = _menuState;
    _entries.remove(owner);
    _entries[owner] = (actions: actions, current: current);
    if (_menuState != before) _changed();
  }

  void _remove(Object owner) {
    final before = _menuState;
    if (_entries.remove(owner) != null && _menuState != before) _changed();
  }

  /// Notifies after the frame: registration happens while widgets build.
  void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      notifyListeners();
    });
  }
}

/// Gives [actions] to the keyboard (⌘/Ctrl with F, K, E; space for pause while the scope itself
/// has the focus) and, while this screen's route is in front, to the macOS menu bar.
class DeskCommandScope extends StatefulWidget {
  const DeskCommandScope({super.key, required this.actions, this.autofocus = false, required this.child});

  final DeskActions actions;

  /// Takes the focus when shown, so the keys work right away. Off where the screen has its own
  /// focus for the keyboard (the monitor list handles space itself).
  final bool autofocus;
  final Widget child;

  @override
  State<DeskCommandScope> createState() => _DeskCommandScopeState();
}

class _DeskCommandScopeState extends State<DeskCommandScope> {
  final _focus = FocusNode(debugLabel: 'Desk commands', skipTraversal: true);

  void _publish() =>
      DesktopCommands.instance._set(this, widget.actions, current: ModalRoute.isCurrentOf(context) ?? true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depends on the route's status: runs again when a page is pushed on top or popped.
    _publish();
  }

  @override
  void didUpdateWidget(DeskCommandScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _publish();
  }

  @override
  void dispose() {
    DesktopCommands.instance._remove(this);
    _focus.dispose();
    super.dispose();
  }

  /// Space pauses only while the scope itself has the focus, not a field or button inside it.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final pause = widget.actions.pause;
    if (pause == null || !node.hasPrimaryFocus || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!DeskKeys.pause.accepts(event, HardwareKeyboard.instance)) return KeyEventResult.ignored;
    pause();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    return CallbackShortcuts(
      bindings: {DeskKeys.search: ?a.search, DeskKeys.clear: ?a.clear, DeskKeys.export: ?a.export},
      child: Focus(focusNode: _focus, autofocus: widget.autofocus, onKeyEvent: _onKey, child: widget.child),
    );
  }
}

/// The menu bar on macOS. [PlatformMenuBar] replaces the whole main menu of the app, so it brings
/// the standard menus back itself: the app menu the system provides, "Edit" (undo, cut, copy,
/// paste, select all for the text field or selection in focus), "Monitor" with the commands of the
/// screen in front (greyed out where it has none), "View" (full screen), "Window" and "Help".
/// Elsewhere just [child].
class AppMenuBar extends StatelessWidget {
  const AppMenuBar({super.key, required this.child});

  final Widget child;

  static final _site = Uri.parse('https://busclear.de/');
  static final _siteEn = Uri.parse('https://busclear.de/en/');

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([DesktopCommands.instance, LocaleController.instance]),
      builder: (context, child) => PlatformMenuBar(menus: appMenus(), child: child!),
      child: child,
    );
  }

  /// The menus for the current state of [DesktopCommands] (public for tests).
  @visibleForTesting
  static List<PlatformMenuItem> appMenus() {
    final a = DesktopCommands.instance.current;
    // Selected later than built: always reaches the newest callbacks of the screen in front.
    VoidCallback? call(VoidCallback? Function(DeskActions) pick) =>
        pick(a) == null ? null : () => pick(DesktopCommands.instance.current)?.call();
    return [
      PlatformMenu(
        label: appName,
        menus: [
          _system([PlatformProvidedMenuItemType.about]),
          _system([PlatformProvidedMenuItemType.servicesSubmenu]),
          _system([
            PlatformProvidedMenuItemType.hide,
            PlatformProvidedMenuItemType.hideOtherApplications,
            PlatformProvidedMenuItemType.showAllApplications,
          ]),
          _system([PlatformProvidedMenuItemType.quit]),
        ],
      ),
      PlatformMenu(
        label: s.deskMenuEdit,
        menus: [
          PlatformMenuItemGroup(
            members: [
              _edit(s.deskUndo, const UndoTextIntent(SelectionChangedCause.keyboard), LogicalKeyboardKey.keyZ),
              _edit(
                s.deskRedo,
                const RedoTextIntent(SelectionChangedCause.keyboard),
                LogicalKeyboardKey.keyZ,
                shift: true,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              _edit(
                s.deskCut,
                const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
                LogicalKeyboardKey.keyX,
              ),
              _edit(s.deskCopy, CopySelectionTextIntent.copy, LogicalKeyboardKey.keyC),
              _edit(s.deskPaste, const PasteTextIntent(SelectionChangedCause.keyboard), LogicalKeyboardKey.keyV),
              _edit(
                s.deskSelectAll,
                const SelectAllTextIntent(SelectionChangedCause.keyboard),
                LogicalKeyboardKey.keyA,
              ),
            ],
          ),
          if (_provided(PlatformProvidedMenuItemType.startSpeaking))
            PlatformMenuItemGroup(
              members: [
                PlatformMenu(
                  label: s.deskSpeech,
                  menus: [
                    _system([PlatformProvidedMenuItemType.startSpeaking, PlatformProvidedMenuItemType.stopSpeaking]),
                  ],
                ),
              ],
            ),
        ],
      ),
      PlatformMenu(
        label: s.deskMenuMonitor,
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(label: s.deskSearch, shortcut: DeskKeys.search, onSelected: call((a) => a.search)),
              PlatformMenuItem(label: a.paused ? s.monitorResume : s.monitorPause, onSelected: call((a) => a.pause)),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(label: s.monitorClear, shortcut: DeskKeys.clear, onSelected: call((a) => a.clear)),
              PlatformMenuItem(label: s.deskExport, shortcut: DeskKeys.export, onSelected: call((a) => a.export)),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: s.deskMenuView,
        menus: [
          _system([PlatformProvidedMenuItemType.toggleFullScreen]),
        ],
      ),
      PlatformMenu(
        label: s.deskMenuWindow,
        menus: [
          _system([PlatformProvidedMenuItemType.minimizeWindow, PlatformProvidedMenuItemType.zoomWindow]),
          _system([PlatformProvidedMenuItemType.arrangeWindowsInFront]),
        ],
      ),
      PlatformMenu(
        label: s.deskMenuHelp,
        menus: [
          PlatformMenuItem(
            label: s.deskWebsite,
            onSelected: () => unawaited(
              launchUrl(
                LocaleController.instance.locale.languageCode == 'de' ? _site : _siteEn,
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  static bool _provided(PlatformProvidedMenuItemType type) => PlatformProvidedMenuItem.hasMenu(type);

  static PlatformMenuItemGroup _system(List<PlatformProvidedMenuItemType> types) => PlatformMenuItemGroup(
    members: [
      for (final t in types)
        if (_provided(t)) PlatformProvidedMenuItem(type: t),
    ],
  );

  /// An edit command with its usual key (⌘ + [key]): sends [intent] to the widget in focus, as the
  /// same keys do there. The native menu may take the key before Flutter sees it, so the item has
  /// to reach the text field or selection itself; where nothing handles [intent], nothing happens.
  static PlatformMenuItem _edit(String label, Intent intent, LogicalKeyboardKey key, {bool shift = false}) =>
      PlatformMenuItem(
        label: label,
        shortcut: SingleActivator(key, meta: true, shift: shift),
        onSelected: () => invokeOnFocus(intent),
      );
}

/// Sends [intent] to the widget with the primary focus (menu bar "Edit"); nothing without focus
/// or where no action handles it.
@visibleForTesting
void invokeOnFocus(Intent intent) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused != null) Actions.maybeInvoke(focused, intent);
}
