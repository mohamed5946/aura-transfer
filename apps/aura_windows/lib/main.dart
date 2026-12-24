import 'dart:io';
import 'package:aura_core/aura_core.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'screens/windows_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  const windowOptions = WindowOptions(
    size: Size(980, 660),
    minimumSize: Size(800, 560),
    center: true,
    backgroundColor: Colors.transparent,
    titleBarStyle: TitleBarStyle.hidden,
    title: 'Aura',
  );
  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  final network = AuraNetworkService(
    platform: 'windows',
    deviceName: Platform.localHostname.isEmpty
        ? 'Windows PC'
        : Platform.localHostname,
  );
  await network.start();

  final updater = AuraUpdater();
  // Automatic update check on launch (silent unless an update exists).
  updater.check(platform: 'windows');

  runApp(AuraWindowsApp(network: network, updater: updater));
}

class AuraWindowsApp extends StatefulWidget {
  final AuraNetworkService network;
  final AuraUpdater updater;
  const AuraWindowsApp(
      {super.key, required this.network, required this.updater});

  @override
  State<AuraWindowsApp> createState() => _AuraWindowsAppState();
}

class _AuraWindowsAppState extends State<AuraWindowsApp> {
  ThemeMode _themeMode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Aura',
      theme: buildAuraTheme(Brightness.light),
      darkTheme: buildAuraTheme(Brightness.dark),
      themeMode: _themeMode,
      home: WindowsShell(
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
