import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:aura_core/aura_core.dart';
import 'package:qr_flutter/qr_flutter.dart';

class WindowsShell extends StatefulWidget {
  final AuraNetworkService network;
  final AuraUpdater updater;
  final bool isDark;
  final VoidCallback onToggleTheme;

  const WindowsShell({
    super.key,
    required this.network,
    required this.updater,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<WindowsShell> createState() => _WindowsShellState();
}

class _WindowsShellState extends State<WindowsShell> {
  int _tabIndex = 0;
  bool _dragging = false;
  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.network.deviceName);
    widget.network.onIncomingRequest = _approveIncoming;
    widget.updater.addListener(_onUpdaterChanged);
    widget.network.onStatusBanner = (title, metric, {isSuccess = false, progress}) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 340,
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          content: Text('$title • $metric'),
        ),
      );
    };
  }

  @override
  bool _updateAnnounced = false;
  void _onUpdaterChanged() {
    if (!_updateAnnounced && widget.updater.updateAvailable && mounted) {
      _updateAnnounced = true;
      widget.network.onStatusBanner?.call(
          'Update available', widget.updater.latestVersion ?? '',
          isSuccess: true);
    }
  }

  Future<bool> _approveIncoming(IncomingRequest request) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Incoming file'),
        content: Text(
            '${request.senderName} wants to send:\n\n${request.fileName}\n${request.formattedSize}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _installUpdate(String path) async {
    // v1.0.4: Windows updates ship as a real EXE installer; launch it
    // directly. (Old ZIP downloads are revealed in Explorer instead.)
    if (path.toLowerCase().endsWith('.exe')) {
      await Process.start(path, const [],
          mode: ProcessStartMode.detached);
    } else {
      await Process.start('explorer.exe', ['/select,', path]);
    }
  }

  void dispose() {
    widget.updater.removeListener(_onUpdaterChanged);
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndSend() async {
    final peer = widget.network.primaryPeer;
    if (peer == null) {
      widget.network.onStatusBanner?.call('No Android device found', 'Open Aura on phone');
      return;
    }
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    for (final f in res.files) {
      if (f.path != null) {
        widget.network.sendFile(peer, File(f.path!));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return AnimatedBuilder(
      animation: widget.network,
      builder: (context, _) {
        final active = widget.network.activeTransfers;
        final primary = active.isNotEmpty ? active.first : null;
        final peer = widget.network.primaryPeer;

        return Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.7, -0.7),
                radius: 1.4,
                colors: isDark
                    ? const [Color(0xFF15223D), Color(0xFF0A101D), Color(0xFF060911)]
                    : const [Color(0xFFEEF4FF), Color(0xFFE7ECF3), Color(0xFFDDE3EC)],
              ),
            ),
            child: Row(
              children: [
                // Frosted Glass Sidebar
                Container(
                  width: 226,
                  padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
                  decoration: BoxDecoration(
                    color: isDark ? AuraColors.darkSidebar : AuraColors.lightSidebar,
                    border: Border(
                      right: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.07),
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand Header
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              gradient: const LinearGradient(
                                colors: [AuraColors.cobalt, AuraColors.cyan],
                              ),
                            ),
                            child: const Icon(Icons.radar_rounded, color: Colors.white, size: 19),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Aura', style: Theme.of(context).textTheme.titleMedium),
                              Text(
                                widget.network.localIp ?? '5 GHz Direct',
                                style: const TextStyle(fontSize: 11, color: AuraColors.emerald),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),

                      // Animated Sliding Navigation
                      _SidebarNav(
                        selectedIndex: _tabIndex,
                        activeCount: active.length,
                        onSelect: (i) => setState(() => _tabIndex = i),
                      ),
                      const Spacer(),

                      // Connected Android Device Card
                      GlassCard(
                        padding: const EdgeInsets.all(12),
                        borderRadius: 16,
                        onTap: () {
                          if (peer != null) {
                            widget.network.pingPeer(peer);
                          }
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Icon(Icons.smartphone_rounded,
                                    size: 18,
                                    color: isDark ? AuraColors.cyan : AuraColors.cobalt),
                                Icon(Icons.signal_cellular_alt_rounded,
                                    size: 16,
                                    color: peer != null ? AuraColors.emerald : Colors.grey),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              peer?.name ?? 'Searching Android...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              peer != null
                                  ? (peer.paired
                                      ? 'Paired • Ready • Tap to ping'
                                      : 'Found • Pair from the phone first')
                                  : 'Open Aura on same Wi-Fi',
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Content Area
                Expanded(
                  child: Column(
                    children: [
                      // Custom Minimal Windows Title Bar
                      DragToMoveArea(
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Row(
                            children: [
                              Text(
                                const [
                                  'Nearby • Drag & drop files to send',
                                  'Transfers • Live LAN stream',
                                  'History • Completed transfers',
                                  'Settings • Windows preferences',
                                ][_tabIndex],
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: 'Toggle Theme',
                                icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 18),
                                onPressed: widget.onToggleTheme,
                              ),
                              IconButton(
                                icon: const Icon(Icons.remove, size: 16),
                                onPressed: () => windowManager.minimize(),
                              ),
                              IconButton(
                                icon: const Icon(Icons.crop_square_rounded, size: 15),
                                onPressed: () async {
                                  if (await windowManager.isMaximized()) {
                                    windowManager.unmaximize();
                                  } else {
                                    windowManager.maximize();
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () => windowManager.close(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: AuraMotion.medium,
                          switchInCurve: AuraMotion.fluidOut,
                          child: KeyedSubtree(
                            key: ValueKey(_tabIndex),
                            child: _buildTabBody(primary, active, peer),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabBody(
      TransferItem? primary, List<TransferItem> active, AuraPeer? peer) {
    if (_tabIndex == 0) {
      return DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (details) {
          setState(() => _dragging = false);
          if (peer == null) return;
          for (final xfile in details.files) {
            widget.network.sendFile(peer, File(xfile.path));
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AnimatedContainer(
            duration: AuraMotion.medium,
            curve: AuraMotion.springPop,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: _dragging
                  ? AuraColors.cobalt.withValues(alpha: 0.08)
                  : Colors.transparent,
              border: Border.all(
                color: _dragging ? AuraColors.cobalt : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpringTap(
                    onTap: _pickAndSend,
                    child: AuraProgressHalo(
                      progress: primary?.progress ?? 0,
                      headline: primary != null
                          ? '${(primary.progress * 100).round()}%'
                          : 'Drop',
                      speedText: primary != null
                          ? '${primary.speedMBps.toStringAsFixed(0)} MB/s'
                          : 'Click or drop files',
                      caption: primary != null
                          ? primary.fileName
                          : (peer != null
                              ? 'Ready for ${peer.name}'
                              : 'Waiting for Android on Wi-Fi'),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.icon(
                        onPressed: _pickAndSend,
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('Choose Files'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: peer == null || !peer.paired
                            ? null
                            : () => widget.network.sendClipboard(peer),
                        icon: const Icon(Icons.content_paste_go_rounded, size: 17),
                        label: const Text('Sync Clipboard'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  GlassCard(
                    padding: const EdgeInsets.all(14),
                    borderRadius: 18,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: QrImageView(
                            data: widget.network.pairingQrData(),
                            size: 104,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Pair your phone',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14)),
                            const SizedBox(height: 4),
                            Text(
                              'Scan with Aura on Android,\nor enter code ${widget.network.pairingCode}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(widget.network.refreshPairing),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('New code'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_tabIndex == 1) {
      if (active.isEmpty) {
        return const Center(child: Text('No active transfers right now.'));
      }
      return ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: active.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final t = active[i];
          return GlassCard(
            key: ValueKey(t.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(t.direction == TransferDirection.outgoing
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(t.fileName,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text('${(t.progress * 100).round()}% • ${t.speedMBps.toStringAsFixed(0)} MB/s${t.etaText.isEmpty ? '' : ' • ${t.etaText}'}'),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: t.progress, minHeight: 5),
              ],
            ),
          );
        },
      );
    }

    if (_tabIndex == 2) {
      final hist = widget.network.history;
      if (hist.isEmpty) {
        return const Center(child: Text('No completed transfers yet.'));
      }
      return ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: hist.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final h = hist[i];
          return GlassCard(
            key: ValueKey(h.id),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AuraColors.emerald),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(h.fileName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${h.formattedSize} • ${h.peerName}',
                          style: const TextStyle(fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    // Settings
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        GlassCard(
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PC Device Name', style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('Visible on nearby Android radar', style: TextStyle(fontSize: 11.5)),
                  ],
                ),
              ),
              SizedBox(
                width: 190,
                child: TextField(
                  controller: _nameCtrl,
                  onChanged: widget.network.updateDeviceName,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'Auto-Accept Paired Devices',
            subtitle: 'Skip the approval prompt for your paired phone',
            value: widget.network.autoAccept,
            onChanged: (v) => setState(() => widget.network.autoAccept = v),
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'Universal Clipboard Sync',
            subtitle: 'Receive clipboard text pushed from Android',
            value: widget.network.clipboardSync,
            onChanged: (v) => setState(() => widget.network.clipboardSync = v),
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('About Aura'),
                subtitle: const Text(
                    'Version ${AuraUpdater.currentVersion} • Mohamed El Sayed'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => AboutPage(
                    updater: widget.updater,
                    platform: 'windows',
                    onInstall: _installUpdate,
                  ),
                )),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.system_update_rounded),
                title: const Text('Updates'),
                subtitle: AnimatedBuilder(
                  animation: widget.updater,
                  builder: (_, __) => Text(widget.updater.updateAvailable
                      ? 'Version ${widget.updater.latestVersion} is available'
                      : 'Check for a newer version'),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => UpdatesPage(
                    updater: widget.updater,
                    platform: 'windows',
                    onInstall: _installUpdate,
                  ),
                )),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.bug_report_rounded),
                title: const Text('Diagnostics log'),
                subtitle: const Text('Exact failure reasons, no secrets'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const DiagnosticsPage())),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SidebarNav extends StatelessWidget {
  final int selectedIndex;
  final int activeCount;
  final ValueChanged<int> onSelect;

  const _SidebarNav({
    required this.selectedIndex,
    required this.activeCount,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.radar_rounded, 'Nearby'),
      (Icons.swap_horiz_rounded, 'Transfers'),
      (Icons.history_rounded, 'History'),
      (Icons.settings_rounded, 'Settings'),
    ];
    return SizedBox(
      height: items.length * 46.0,
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: AuraMotion.medium,
            curve: AuraMotion.springPop,
            top: selectedIndex * 46.0,
            left: 0,
            right: 0,
            height: 42,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: AuraColors.cobalt.withValues(alpha: 0.14),
                border: Border.all(color: AuraColors.cyan.withValues(alpha: 0.30)),
              ),
            ),
          ),
          Column(
            children: List.generate(items.length, (i) {
              final selected = i == selectedIndex;
              return SizedBox(
                height: 46,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelect(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Icon(items[i].$1,
                            size: 18,
                            color: selected ? AuraColors.cobalt : null),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            items[i].$2,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: selected ? AuraColors.cobalt : null,
                            ),
                          ),
                        ),
                        if (i == 1 && activeCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AuraColors.cobalt,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '$activeCount',
                              style: const TextStyle(color: Colors.white, fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
