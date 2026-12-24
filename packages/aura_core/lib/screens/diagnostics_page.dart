import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/aura_log.dart';
import '../widgets/glass_surface.dart';
import '../widgets/staggered_entrance.dart';

class DiagnosticsPage extends StatelessWidget {
  const DiagnosticsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final log = AuraLog.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostics'),
        actions: [
          IconButton(
            tooltip: 'Copy log',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: log.exportText()));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Diagnostics copied')),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Clear log',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: log.clear,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: log,
        builder: (context, _) {
          if (log.entries.isEmpty) {
            return const Center(child: Text('No diagnostics yet.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: log.entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final e = log.entries[i];
              return StaggeredItem(
                key: ValueKey('log_${e.time.microsecondsSinceEpoch}_$i'),
                index: i,
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: Text(e.line,
                      style: const TextStyle(
                          fontSize: 12, fontFamily: 'monospace')),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
