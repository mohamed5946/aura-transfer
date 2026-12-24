import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/mobile_shell.dart';
import 'widgets/dynamic_island.dart';

/// Entry point for Level 2 System Overlay Dynamic Island (runs outside Aura).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: OverlayDynamicIslandWidget(),
  ));
}

void main() {
  // Defensive startup (v1.0.1): nothing may crash before the first frame.
  // Every error is captured into the diagnostics log instead of killing
  // the app, and the network engine starts after the UI is on screen.
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    FlutterError.onError = (details) {
      AuraLog.instance.error('Flutter error: ${details.exception}');
      FlutterError.presentError(details);
    };

    final network = AuraNetworkService(
      platform: 'android',
      deviceName: 'Android Phone',
    );
    final updater = AuraUpdater();

    runApp(AuraMobileApp(network: network, updater: updater));

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } catch (e) {
        AuraLog.instance.error('System UI mode failed: $e');
      }
      try {
        await network.start();
      } catch (e) {
        AuraLog.instance.error('Network start failed: $e');
      }
      // Automatic update check on launch (silent unless an update exists).
      try {
        await updater.check(platform: 'android');
      } catch (e) {
        AuraLog.instance.error('Update check failed: $e');
      }
    });
  }, (error, stack) {
    AuraLog.instance.error('Uncaught startup error: $error');
  });
}

class AuraMobileApp extends StatefulWidget {
  final AuraNetworkService network;
  final AuraUpdater updater;
  const AuraMobileApp(
      {super.key, required this.network, required this.updater});

  @override
  State<AuraMobileApp> createState() => _AuraMobileAppState();
}

class _AuraMobileAppState extends State<AuraMobileApp> {
  ThemeMode _themeMode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Aura',
      theme: buildAuraTheme(Brightness.light),
      darkTheme: buildAuraTheme(Brightness.dark),
      themeMode: _themeMode,
      home: MobileShell(
        network: widget.network,
        updater: widget.updater,
        isDark: _themeMode == ThemeMode.dark,
        onToggleTheme: () => setState(() {
          _themeMode =
              _themeMode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
        }),
      ),
    );
  }
}
