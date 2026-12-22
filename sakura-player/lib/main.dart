import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';
import 'services/word_store.dart';
import 'ui/player_screen.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  try {
    await windowManager.ensureInitialized();
    final opts = WindowOptions(
      size: const Size(1220, 740),
      minimumSize: const Size(820, 500),
      center: true,
      title: 'Sakura Player',
      // On macOS, MainFlutterWindow.swift configures the transparent full-bleed titlebar natively
      // while keeping NSWindow.isOpaque = true (window_manager's setTitleBarStyle forces isOpaque=false,
      // which breaks Impeller Metal + libmpv CVPixelBuffer rendering!). Only hide titlebar via
      // window_manager on Windows/Linux.
      titleBarStyle: Platform.isMacOS ? null : TitleBarStyle.hidden,
      windowButtonVisibility: Platform.isMacOS ? null : false,
    );
    windowManager.waitUntilReadyToShow(opts, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  } catch (_) {}

  final wordStore = WordStore();
  await wordStore.init();

  final initialPath = args.isNotEmpty ? args.first : null;
  runApp(SakuraPlayerApp(wordStore: wordStore, initialFilePath: initialPath));
}

class SakuraPlayerApp extends StatelessWidget {
  final WordStore wordStore;
  final String? initialFilePath;

  const SakuraPlayerApp({
    super.key,
    required this.wordStore,
    this.initialFilePath,
  });

  @override
  Widget build(BuildContext context) {
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFD94A7A),
      brightness: Brightness.light,
      surface: const Color(0xFFF5F5F7),
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFF27CA4),
      brightness: Brightness.dark,
      surface: const Color(0xFF141416),
    );

    return MaterialApp(
      title: 'Sakura Player',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: lightScheme,
        scaffoldBackgroundColor: const Color(0xFFF5F5F7),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF141416),
      ),
      home: PlayerScreen(
        wordStore: wordStore,
        initialFilePath: initialFilePath,
      ),
    );
  }
}
