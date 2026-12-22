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
    const opts = WindowOptions(
      size: Size(1240, 760),
      minimumSize: Size(860, 540),
      center: true,
      title: 'Sakura Player',
      backgroundColor: Colors.black,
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
    return MaterialApp(
      title: 'Sakura Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE45290),
          brightness: Brightness.dark,
        ),
      ),
      home: PlayerScreen(
        wordStore: wordStore,
        initialFilePath: initialFilePath,
      ),
    );
  }
}
