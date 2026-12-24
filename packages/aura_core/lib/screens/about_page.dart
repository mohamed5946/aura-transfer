import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/aura_updater.dart';
import '../theme/aura_theme.dart';
import '../widgets/glass_surface.dart';
import 'diagnostics_page.dart';
import 'updates_page.dart';

/// About / app-info page, identical in both versions.
class AboutPage extends StatelessWidget {
  final AuraUpdater updater;
  final String platform;
  final Future<void> Function(String path) onInstall;
  const AboutPage({
    super.key,
    required this.updater,
    required this.platform,
    required this.onInstall,
  });

  static const String developerName = 'Mohamed El Sayed';
  static const String contactUrl = 'https://mohamed5946.github.io/portfolio/';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About Aura')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: const LinearGradient(
                      colors: [AuraColors.cobalt, AuraColors.cyan],
                    ),
                  ),
                  child: const Icon(Icons.radar_rounded,
                      color: Colors.white, size: 42),
                ),
                const SizedBox(height: 14),
                Text('Aura',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text('Version ${AuraUpdater.currentVersion}',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 6),
                const Text(
                  'Fast, private file transfer between your phone and PC\nover your own Wi-Fi. No cloud, no account.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.person_rounded),
                  title: Text('Developer'),
                  subtitle: Text(developerName),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.contact_mail_rounded),
                  title: const Text('Contact the developer'),
                  subtitle: const Text(contactUrl),
                  trailing: const Icon(Icons.copy_rounded, size: 18),
                  onTap: () async {
                    await Clipboard.setData(
                        const ClipboardData(text: contactUrl));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Contact link copied')),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.system_update_rounded),
                  title: const Text('Updates'),
                  subtitle: AnimatedBuilder(
                    animation: updater,
                    builder: (_, __) => Text(updater.updateAvailable
                        ? 'Version ${updater.latestVersion} is available'
                        : 'Check for a newer version'),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UpdatesPage(
                        updater: updater,
                        platform: platform,
                        onInstall: onInstall,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bug_report_rounded),
                  title: const Text('Diagnostics log'),
                  subtitle: const Text('Exact failure reasons, no secrets'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const DiagnosticsPage()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
