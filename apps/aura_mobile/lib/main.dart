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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final network = AuraNetworkService(
    platform: 'android',
    deviceName: 'Android Phone',
  );
  await network.start();

  final updater = AuraUpdater();
  // Automatic update check on launch (silent unless an update exists).
  updater.check(platform: 'android');

  runApp(AuraMobileApp(network: network, updater: updater));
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
