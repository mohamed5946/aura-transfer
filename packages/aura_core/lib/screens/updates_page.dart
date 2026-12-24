import 'package:flutter/material.dart';
import '../services/aura_updater.dart';
import '../theme/aura_theme.dart';
import '../widgets/glass_surface.dart';

/// DF-style Updates screen: checking / up-to-date / update available /
/// loud failure, with download progress and install prompt.
class UpdatesPage extends StatefulWidget {
  final AuraUpdater updater;
  final String platform; // 'android' | 'windows'
  final Future<void> Function(String path) onInstall;
  const UpdatesPage({
    super.key,
    required this.updater,
    required this.platform,
    required this.onInstall,
  });

  @override
  State<UpdatesPage> createState() => _UpdatesPageState();
}

class _UpdatesPageState extends State<UpdatesPage> {
  @override
  void initState() {
    super.initState();
    if (widget.updater.state == AuraUpdateState.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.updater.check(platform: widget.platform);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Updates')),
      body: AnimatedBuilder(
        animation: widget.updater,
        builder: (context, _) {
          final u = widget.updater;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              GlassCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_icon(u.state), color: _color(u.state), size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_title(u),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16)),
                              const SizedBox(height: 2),
                              Text(
                                'Current version ${AuraUpdater.currentVersion}'
                                '${u.latestVersion != null ? ' • Latest ${u.latestVersion}' : ''}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (u.state == AuraUpdateState.checking) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(minHeight: 5),
                    ],
                    if (u.state == AuraUpdateState.failed) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AuraColors.danger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color:
                                  AuraColors.danger.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          'Update check failed. Check your internet connection and try again.\n${u.errorMessage ?? ''}',
                          style: const TextStyle(
                              color: AuraColors.danger, fontSize: 12.5),
                        ),
                      ),
                    ],
                    if (u.releaseNotes != null &&
                        u.releaseNotes!.isNotEmpty &&
                        u.updateAvailable) ...[
                      const SizedBox(height: 14),
                      const Text('What is new',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(u.releaseNotes!,
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                    if (u.state == AuraUpdateState.downloading) ...[
                      const SizedBox(height: 16),
                      LinearProgressIndicator(
                          value: u.downloadProgress, minHeight: 6),
                      const SizedBox(height: 8),
                      Text(
                          'Downloading ${(u.downloadProgress * 100).round()}%'
                          '${u.downloadTotalBytes > 0 ? ' • ${(u.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} / ${(u.downloadTotalBytes / (1024 * 1024)).toStringAsFixed(1)} MB' : ''}'
                          '${u.downloadSpeedMBps > 0 ? ' • ${u.downloadSpeedMBps.toStringAsFixed(1)} MB/s' : ''}'
                          '${u.downloadEtaSeconds > 0 ? ' • ${u.downloadEtaSeconds}s left' : ''}'),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        FilledButton.icon(
                          onPressed:
                              u.state == AuraUpdateState.checking ||
                                      u.state == AuraUpdateState.downloading
                                  ? null
                                  : () => u.check(platform: widget.platform),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Check for updates'),
                        ),
                        const SizedBox(width: 10),
                        if (u.state == AuraUpdateState.available ||
                            (u.state == AuraUpdateState.failed &&
                                u.updateAvailable))
                          FilledButton.icon(
                            onPressed: () => u.download(),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: Text('Download ${u.latestVersion}'),
                          ),
                        if (u.state == AuraUpdateState.downloaded &&
                            u.downloadedPath != null)
                          FilledButton.icon(
                            onPressed: () => widget.onInstall(u.downloadedPath!),
                            icon: const Icon(Icons.install_mobile_rounded,
                                size: 18),
                            label: const Text('Install now'),
                          ),
                      ],
                    ),
                    if (u.downloadedPath != null) ...[
                      const SizedBox(height: 10),
                      Text('Saved to ${u.downloadedPath}',
                          style: const TextStyle(fontSize: 11.5)),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  IconData _icon(AuraUpdateState s) => switch (s) {
        AuraUpdateState.checking => Icons.sync_rounded,
        AuraUpdateState.upToDate => Icons.check_circle_rounded,
        AuraUpdateState.available => Icons.system_update_rounded,
        AuraUpdateState.downloading => Icons.downloading_rounded,
        AuraUpdateState.downloaded => Icons.install_mobile_rounded,
        AuraUpdateState.failed => Icons.error_rounded,
        AuraUpdateState.idle => Icons.update_rounded,
      };

  Color _color(AuraUpdateState s) => switch (s) {
        AuraUpdateState.upToDate => AuraColors.emerald,
        AuraUpdateState.available => AuraColors.cobalt,
        AuraUpdateState.failed => AuraColors.danger,
        _ => AuraColors.cyan,
      };

  String _title(AuraUpdater u) => switch (u.state) {
        AuraUpdateState.checking => 'Checking for updates...',
        AuraUpdateState.upToDate => 'Aura is up to date',
        AuraUpdateState.available => 'Update available: ${u.latestVersion}',
        AuraUpdateState.downloading => 'Downloading update...',
        AuraUpdateState.downloaded => 'Update ready to install',
        AuraUpdateState.failed => 'Could not check for updates',
        AuraUpdateState.idle => 'Updates',
      };
}
