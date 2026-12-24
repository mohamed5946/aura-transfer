import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:aura_core/aura_core.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/aura_live_updates.dart';
import '../widgets/dynamic_island.dart';

class MobileShell extends StatefulWidget {
  final AuraNetworkService network;
  final AuraUpdater updater;
  final bool isDark;
  final VoidCallback onToggleTheme;

  const MobileShell({
    super.key,
    required this.network,
    required this.updater,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _islandInApp = true;
  bool _liveUpdates = true;
  final AuraLiveUpdates _live = AuraLiveUpdates();
  AuraCutout? _cutout;
  String? _liveTransferId;
  int _liveLastPercent = -1;
  DateTime _liveLastSent = DateTime.fromMillisecondsSinceEpoch(0);
  bool _islandExpanded = false;

  String _islandTitle = '';
  String _islandMetric = '';
  bool _islandSuccess = false;
  double _islandProgress = 0;
  Timer? _islandTimer;

  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _nameCtrl = TextEditingController(text: widget.network.deviceName);
    widget.network.onStatusBanner = _showIslandUpdate;
    widget.network.onIncomingRequest = _approveIncoming;
    widget.network.addListener(_onNetworkChanged);
    // After the first frame, so the window is laid out into the cutout
    // area before we ask Android where the camera hole is.
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchCutout());
    widget.updater.addListener(_onUpdaterChanged);
  }

  void _fetchCutout() {
    _live.fetchCutout().then((c) {
      if (mounted && c != null) setState(() => _cutout = c);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Cutout insets can arrive late on some OEM skins; re-read on
    // resume until we have the real camera position.
    if (state == AppLifecycleState.resumed && _cutout == null) {
      _fetchCutout();
    }
  }

  bool _updateAnnounced = false;
  void _onUpdaterChanged() {
    if (!_updateAnnounced && widget.updater.updateAvailable && mounted) {
      _updateAnnounced = true;
      _showIslandUpdate(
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
    await OpenFilex.open(path);
  }

  Future<void> _scanQr() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      _showIslandUpdate('Camera permission needed', 'QR pairing');
      return;
    }
    if (!mounted) return;
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _QrScanPage()),
    );
    if (scanned == null) return;
    if (scanned == '__use_code__') {
      await _pairByCode();
      return;
    }
    final ok = await widget.network.pairWithQr(scanned);
    _showIslandUpdate(ok ? 'Paired' : 'Pairing failed',
        ok ? 'Ready to transfer' : 'Try a new code',
        isSuccess: ok);
    if (mounted) setState(() {});
  }

  Future<void> _pairByCode() async {
    final ipCtrl = TextEditingController(
        text: widget.network.primaryPeer?.ip ?? '');
    final codeCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pair with code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ipCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'PC address (shown in Aura on Windows)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: codeCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: '6-digit code'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Pair')),
        ],
      ),
    );
    if (result != true) return;
    final ok =
        await widget.network.pairWithCode(ipCtrl.text, codeCtrl.text);
    _showIslandUpdate(ok ? 'Paired' : 'Pairing failed',
        ok ? 'Ready to transfer' : 'Check the code',
        isSuccess: ok);
    if (mounted) setState(() {});
  }

  void dispose() {
    widget.network.removeListener(_onNetworkChanged);
    widget.updater.removeListener(_onUpdaterChanged);
    WidgetsBinding.instance.removeObserver(this);
    _islandTimer?.cancel();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _showIslandUpdate(String title, String metric,
      {bool isSuccess = false, double? progress}) {
    HapticFeedback.lightImpact();
    _islandTimer?.cancel();
    setState(() {
      _islandTitle = title;
      _islandMetric = metric;
      _islandSuccess = isSuccess;
      if (progress != null) _islandProgress = progress;
    });

    if (widget.network.activeTransfers.isEmpty) {
      _islandTimer = Timer(const Duration(milliseconds: 2400), () {
        if (!mounted) return;
        setState(() {
          _islandTitle = '';
          _islandExpanded = false;
        });
      });
    }
  }

  Future<void> _pickAndSend(FileType type) async {
    final peer = widget.network.primaryPeer;
    if (peer == null) {
      _showIslandUpdate('No Windows PC found', 'Same Wi-Fi', isSuccess: false);
      return;
    }
    final res = await FilePicker.platform.pickFiles(type: type, allowMultiple: true);
    if (res == null) return;
    setState(() => _tabIndex = 1);
    for (final f in res.files) {
      if (f.path != null) {
        widget.network.sendFile(peer, File(f.path!));
      }
    }
  }

  Future<void> _toggleLiveUpdates(bool enabled) async {
    if (enabled) {
      final status = await Permission.notification.request();
      if (!status.isGranted) {
        _showIslandUpdate('Notifications off', 'Allow to see progress');
      }
    } else {
      await _live.cancel();
      _liveTransferId = null;
    }
    setState(() => _liveUpdates = enabled);
    _showIslandUpdate(
      'Live Updates',
      enabled ? 'On' : 'Off',
      isSuccess: enabled,
    );
  }

  /// Route 2: transfer progress as a system Live Update notification
  /// (promoted on Android 16+, standard ongoing progress before that),
  /// so progress stays visible outside Aura without any overlay.
  void _onNetworkChanged() {
    if (!_liveUpdates) return;
    final active = widget.network.activeTransfers;
    if (active.isNotEmpty) {
      final t = active.first;
      final percent = (t.progress * 100).round();
      final now = DateTime.now();
      final sameTransfer = _liveTransferId == t.id;
      if (sameTransfer &&
          percent == _liveLastPercent &&
          now.difference(_liveLastSent).inMilliseconds < 700) {
        return;
      }
      if (!sameTransfer) {
        Permission.notification.request();
      }
      _liveTransferId = t.id;
      _liveLastPercent = percent;
      _liveLastSent = now;
      _live.showProgress(
        fileName: t.fileName,
        incoming: t.direction == TransferDirection.incoming,
        percent: percent,
        speedText: '${t.speedMBps.toStringAsFixed(0)} MB/s',
        peerName: t.peerName,
      );
    } else if (_liveTransferId != null) {
      _liveTransferId = null;
      _liveLastPercent = -1;
      final done = widget.network.history.isNotEmpty
          ? widget.network.history.first
          : null;
      if (done != null) {
        final ok = done.status == TransferStatus.completed;
        _live.finish(
          fileName: done.fileName,
          success: ok,
          detail: ok
              ? 'Done \u2713 ${done.formattedSize}'
              : (done.status == TransferStatus.rejected
                  ? 'Rejected'
                  : 'Failed \u2014 will resume'),
        );
      } else {
        _live.cancel();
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

        final IslandVisualState islandState;
        if (!_islandInApp) {
          islandState = IslandVisualState.hidden;
        } else if (primary != null) {
          islandState = _islandExpanded
              ? IslandVisualState.expanded
              : IslandVisualState.compact;
        } else if (_islandTitle.isNotEmpty) {
          islandState = IslandVisualState.compact;
        } else {
          islandState = IslandVisualState.hidden;
        }

        return Scaffold(
          body: Stack(
            children: [
              // Calm Pearl / Obsidian Background
              Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.6),
                    radius: 1.2,
                    colors: isDark
                        ? const [Color(0xFF13213C), Color(0xFF0A101D), Color(0xFF070B14)]
                        : const [Color(0xFFF8FAFD), Color(0xFFEEF3FA)],
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    children: [
                      // Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                gradient: const LinearGradient(
                                  colors: [AuraColors.cobalt, AuraColors.cyan],
                                ),
                              ),
                              child: const Icon(Icons.radar_rounded,
                                  color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 9),
                            Text('Aura',
                                style: Theme.of(context).textTheme.titleMedium),
                            const Spacer(),
                            IconButton(
                              icon: Icon(
                                isDark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                                size: 20,
                              ),
                              onPressed: widget.onToggleTheme,
                            ),
                          ],
                        ),
                      ),

                      // Body Pages
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: AuraMotion.medium,
                          switchInCurve: AuraMotion.fluidOut,
                          child: KeyedSubtree(
                            key: ValueKey(_tabIndex),
                            child: _buildTab(primary, active, peer),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Floating Glass Bottom Dock with Sliding Indicator
              Positioned(
                left: 18,
                right: 18,
                bottom: 18,
                child: SafeArea(
                  top: false,
                  child: _FloatingBottomDock(
                    selectedIndex: _tabIndex,
                    onSelect: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _tabIndex = i);
                    },
                  ),
                ),
              ),

              // Level 1 In-App Dynamic Island around camera cutout
              AuraDynamicIsland(
                state: islandState,
                title: primary?.fileName ?? _islandTitle,
                metric: primary != null
                    ? '${(primary.progress * 100).round()}% • ${primary.speedMBps.toStringAsFixed(0)} MB/s'
                    : _islandMetric,
                isSuccess: primary == null && _islandSuccess,
                progress: primary?.progress ?? _islandProgress,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (primary != null) {
                    setState(() => _islandExpanded = !_islandExpanded);
                  } else if (peer != null) {
                    widget.network.pingPeer(peer);
                  }
                },
                cutout: _cutout,
                onOpenTransfers: () {
                  setState(() {
                    _tabIndex = 1;
                    _islandExpanded = false;
                  });
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTab(
      TransferItem? primary, List<TransferItem> active, AuraPeer? peer) {
    if (_tabIndex == 0) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          Center(
            child: SpringTap(
              onTap: () {
                if (peer != null) {
                  widget.network.pingPeer(peer);
                } else {
                  _showIslandUpdate('Searching LAN...', 'Wi-Fi', isSuccess: false);
                }
              },
              child: GlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                borderRadius: 22,
                child: Column(
                  children: [
                    const Icon(Icons.desktop_windows_rounded, size: 32),
                    const SizedBox(height: 8),
                    Text(
                      peer?.name ?? 'Searching Windows PC...',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      peer != null
                          ? (peer.paired
                              ? 'Paired • Ready • Tap to ping'
                              : 'Found • Pair it in Devices first')
                          : 'Open Aura on Windows',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: peer != null ? AuraColors.emerald : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text('Quick Send',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.25,
            children: [
              _QuickTile(
                icon: Icons.photo_library_rounded,
                title: 'Photos',
                sub: 'Send images',
                colors: const [Color(0xFF3B82F6), Color(0xFF06B6D4)],
                onTap: () => _pickAndSend(FileType.image),
              ),
              _QuickTile(
                icon: Icons.play_circle_fill_rounded,
                title: 'Videos',
                sub: 'Send clips',
                colors: const [Color(0xFF6366F1), Color(0xFF38BDF8)],
                onTap: () => _pickAndSend(FileType.video),
              ),
              _QuickTile(
                icon: Icons.folder_rounded,
                title: 'Files',
                sub: 'Any document',
                colors: const [Color(0xFF0EA5E9), Color(0xFF10B981)],
                onTap: () => _pickAndSend(FileType.any),
              ),
              _QuickTile(
                icon: Icons.content_paste_rounded,
                title: 'Clipboard',
                sub: 'Sync text now',
                colors: const [Color(0xFF8B5CF6), Color(0xFF3B82F6)],
                onTap: () {
                  if (peer != null && peer.paired) {
                    widget.network.sendClipboard(peer);
                  } else if (peer != null) {
                    _showIslandUpdate('Pair first', 'Devices tab');
                  } else {
                    _showIslandUpdate('No PC Connected', 'Offline');
                  }
                },
              ),
            ],
          ),
        ],
      );
    }

    if (_tabIndex == 1) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          Center(
            child: AuraProgressHalo(
              size: 190,
              progress: primary?.progress ?? 0,
              headline:
                  primary != null ? '${(primary.progress * 100).round()}%' : 'Ready',
              speedText: primary != null
                  ? '${primary.speedMBps.toStringAsFixed(0)} MB/s'
                  : '5 GHz Direct',
              caption: primary?.fileName ?? 'No active transfer',
              pulsing: primary != null,
            ),
          ),
          const SizedBox(height: 18),
          ...active.map(
            (t) => Padding(
              key: ValueKey(t.id),
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.fileName,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text('${(t.progress * 100).round()}% • ${t.formattedSize}${t.etaText.isEmpty ? '' : ' • ${t.etaText}'}',
                        style: const TextStyle(fontSize: 11.5)),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: t.progress, minHeight: 5),
                  ],
                ),
              ),
            ),
          ),
          ...widget.network.history.take(5).map(
            (h) => Padding(
              key: ValueKey(h.id),
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: AuraColors.emerald, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(h.fileName,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('Completed • ${h.formattedSize}',
                              style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (_tabIndex == 2) {
      final peers = widget.network.peers;
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _scanQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: const Text('Scan QR'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pairByCode,
                  icon: const Icon(Icons.pin_rounded, size: 18),
                  label: const Text('Enter code'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (peers.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Text(
                  'Listening on LAN...\nOpen Aura on Windows, then scan its QR code.',
                  textAlign: TextAlign.center),
            ),
          ...peers.asMap().entries.map((entry) {
            final p = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: StaggeredItem(
                key: ValueKey('peer_${p.id}'),
                index: entry.key,
                child: GlassCard(
                  onTap: () => widget.network.pingPeer(p),
                  child: Row(
                    children: [
                      const Icon(Icons.laptop_windows_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            Text(
                                '${p.ip}:${p.port} • ${p.paired ? 'Paired' : 'Not paired'}',
                                style: const TextStyle(fontSize: 11.5)),
                          ],
                        ),
                      ),
                      if (p.paired)
                        TextButton(
                          onPressed: () {
                            widget.network.unpair(p.id);
                            setState(() {});
                          },
                          child: const Text('Unpair'),
                        )
                      else
                        const Text('Ping',
                            style: TextStyle(
                                color: AuraColors.cobalt,
                                fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      );
    }

    // Settings
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
      children: [
        GlassCard(
          child: TextField(
            controller: _nameCtrl,
            onChanged: widget.network.updateDeviceName,
            decoration: const InputDecoration(
              labelText: 'Phone Device Name',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'In-App Dynamic Island (Level 1)',
            subtitle: 'Expand from the camera cutout, no fake dot',
            value: _islandInApp,
            onChanged: (v) => setState(() => _islandInApp = v),
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'Live Updates',
            subtitle: 'System shows transfer progress outside Aura',
            value: _liveUpdates,
            onChanged: _toggleLiveUpdates,
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'Auto-Accept Paired Devices',
            subtitle: 'Skip the approval prompt for your paired PC',
            value: widget.network.autoAccept,
            onChanged: (v) => setState(() => widget.network.autoAccept = v),
          ),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: AuraToggleRow(
            title: 'Universal Clipboard Sync',
            subtitle: 'Receive clipboard text pushed from Windows',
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
                    platform: 'android',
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
                    platform: 'android',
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

class _QuickTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  final List<Color> colors;
  final VoidCallback onTap;

  const _QuickTile({
    required this.icon,
    required this.title,
    required this.sub,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      borderRadius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              gradient: LinearGradient(colors: colors),
            ),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              Text(sub, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Floating glass bottom dock with an iOS Liquid Glass style selection
/// indicator: tap a tab, or press the indicator and drag it left/right —
/// it follows the finger with a stretch/squash liquid feel and springs
/// onto the nearest tab on release, switching to that tab. The dock keeps
/// transparent corners: only the floating pill itself covers content.
class _FloatingBottomDock extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  const _FloatingBottomDock({
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  State<_FloatingBottomDock> createState() => _FloatingBottomDockState();
}

class _FloatingBottomDockState extends State<_FloatingBottomDock> {
  static const _icons = [
    Icons.home_rounded,
    Icons.swap_horiz_rounded,
    Icons.devices_rounded,
    Icons.settings_rounded,
  ];

  /// Fractional tab position while dragging (null = resting on selection).
  double? _dragPos;

  /// Horizontal finger velocity, for the liquid stretch.
  double _dragVelocity = 0;

  bool get _dragging => _dragPos != null;

  void _onDragStart(DragStartDetails d, double slotW) {
    HapticFeedback.selectionClick();
    setState(() {
      _dragPos = (d.localPosition.dx / slotW - 0.5)
          .clamp(0.0, _icons.length - 1.0);
      _dragVelocity = 0;
    });
  }

  void _onDragUpdate(DragUpdateDetails d, double slotW) {
    setState(() {
      _dragPos = ((_dragPos ?? widget.selectedIndex.toDouble()) +
              d.delta.dx / slotW)
          .clamp(0.0, _icons.length - 1.0);
      // px/s estimate from per-frame delta (DragUpdateDetails has no velocity)
      _dragVelocity = d.delta.dx * 60;
    });
  }

  void _onDragEnd(DragEndDetails d) {
    final target = (_dragPos ?? widget.selectedIndex.toDouble())
        .round()
        .clamp(0, _icons.length - 1);
    setState(() {
      _dragPos = null;
      _dragVelocity = 0;
    });
    if (target != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onSelect(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(6),
      borderRadius: 22,
      child: LayoutBuilder(
        builder: (context, c) {
          final slotW = c.maxWidth / _icons.length;
          final pos = _dragPos ?? widget.selectedIndex.toDouble();
          // Liquid stretch: wider + flatter the faster it moves, settling
          // back with the spring curve on release.
          final stretch = _dragging
              ? (1 + (_dragVelocity.abs() / 2600).clamp(0.0, 0.28))
              : 1.0;
          final indicatorW = slotW * stretch;
          final indicatorLeft =
              (pos * slotW + (slotW - indicatorW) / 2)
                  .clamp(0.0, c.maxWidth - indicatorW);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _onDragStart(d, slotW),
            onHorizontalDragUpdate: (d) => _onDragUpdate(d, slotW),
            onHorizontalDragEnd: _onDragEnd,
            onHorizontalDragCancel: () => setState(() {
              _dragPos = null;
              _dragVelocity = 0;
            }),
            child: SizedBox(
              height: 46,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    // While dragging the indicator tracks the finger with
                    // almost no lag; on release it springs to the tab.
                    duration: _dragging
                        ? const Duration(milliseconds: 60)
                        : AuraMotion.medium,
                    curve: _dragging ? Curves.easeOut : AuraMotion.springPop,
                    left: indicatorLeft,
                    top: _dragging ? 3 : 0,
                    bottom: _dragging ? 3 : 0,
                    width: indicatorW,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: AuraColors.cobalt
                            .withValues(alpha: _dragging ? 0.22 : 0.14),
                        border: Border.all(
                            color: AuraColors.cyan
                                .withValues(alpha: _dragging ? 0.55 : 0.30)),
                        boxShadow: _dragging
                            ? [
                                BoxShadow(
                                  color: AuraColors.cyan
                                      .withValues(alpha: 0.25),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : const [],
                      ),
                    ),
                  ),
                  Row(
                    children: List.generate(_icons.length, (i) {
                      final active =
                          _dragging ? pos.round() == i : widget.selectedIndex == i;
                      return Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onSelect(i);
                          },
                          child: Center(
                            child: AnimatedScale(
                              duration: AuraMotion.fast,
                              scale: active && _dragging ? 1.18 : 1.0,
                              child: Icon(
                                _icons[i],
                                color: active ? AuraColors.cobalt : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _QrScanPage extends StatefulWidget {
  const _QrScanPage();
  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

/// v1.0.4 QR scanner fix. Field failure on Mohamed's Infinix: black
/// screen + "An unexpected error occurred." even with camera
/// permission granted, on mobile_scanner 6.0.2 with no controller,
/// no errorBuilder and no logging, so the real error was invisible.
/// Now: mobile_scanner 7.x, explicit controller (QR only, back
/// camera, autoStart off and started after the first frame), exact
/// error logged to diagnostics, clear error state with Retry, and a
/// 6-digit-code fallback button that always works.
class _QrScanPageState extends State<_QrScanPage> {
  bool _done = false;
  int _attempt = 0;
  late MobileScannerController _controller;

  MobileScannerController _newController() => MobileScannerController(
        autoStart: false,
        facing: CameraFacing.back,
        formats: const [BarcodeFormat.qrCode],
        detectionSpeed: DetectionSpeed.normal,
      );

  @override
  void initState() {
    super.initState();
    _controller = _newController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    try {
      await _controller.start();
      AuraLog.instance
          .log(AuraLogCategory.ui, 'QR scanner started (attempt $_attempt)');
    } catch (e) {
      AuraLog.instance.error('QR scanner start failed: $e');
    }
  }

  Future<void> _retry() async {
    setState(() => _attempt++);
    try {
      await _controller.stop();
    } catch (_) {}
    await _controller.dispose();
    _controller = _newController();
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Aura QR on Windows')),
      body: Stack(
        children: [
          MobileScanner(
            key: ValueKey(_attempt),
            controller: _controller,
            onDetect: (capture) {
              if (_done) return;
              for (final barcode in capture.barcodes) {
                final value = barcode.rawValue;
                if (value != null && value.contains('"aura"')) {
                  _done = true;
                  Navigator.of(context).pop(value);
                  return;
                }
              }
            },
            onDetectError: (error, stackTrace) {
              AuraLog.instance.error('QR detect error: $error');
            },
            errorBuilder: (context, error) {
              AuraLog.instance.error(
                  'QR scanner error: code=${error.errorCode} message=${error.errorDetails?.message} details=${error.errorDetails?.details}');
              return ColoredBox(
                color: const Color(0xFF070A12),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.no_photography_rounded,
                            color: Colors.white, size: 44),
                        const SizedBox(height: 16),
                        const Text(
                          'Camera could not start',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Reason: ${error.errorCode.name}'
                          '${error.errorDetails?.message != null ? ' — ${error.errorDetails!.message}' : ''}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 22),
                        FilledButton.icon(
                          onPressed: _retry,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Try camera again'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () =>
                              Navigator.of(context).pop('__use_code__'),
                          icon: const Icon(Icons.pin_rounded, size: 18),
                          label: const Text('Use 6-digit code instead'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
            placeholderBuilder: (context) => const ColoredBox(
              color: Color(0xFF070A12),
              child: Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 28,
            child: SafeArea(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop('__use_code__'),
                icon: const Icon(Icons.pin_rounded, size: 18),
                label: const Text('Use 6-digit code instead'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  backgroundColor: Colors.black45,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
