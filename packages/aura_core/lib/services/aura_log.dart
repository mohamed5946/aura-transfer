import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AuraLogCategory { network, pairing, transfer, clipboard, update, ui, error }

class AuraLogEntry {
  final DateTime time;
  final AuraLogCategory category;
  final String message;
  const AuraLogEntry(this.time, this.category, this.message);

  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(),
        'c': category.name,
        'm': message,
      };

  factory AuraLogEntry.fromJson(Map<String, dynamic> j) => AuraLogEntry(
        DateTime.tryParse(j['t'] as String? ?? '') ?? DateTime.now(),
        AuraLogCategory.values.firstWhere(
          (c) => c.name == j['c'],
          orElse: () => AuraLogCategory.ui,
        ),
        j['m'] as String? ?? '',
      );

  String get line =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')} [${category.name}] $message';
}

/// Categorised diagnostics log. Never stores secrets: messages are redacted
/// for token/key/secret patterns before they are kept.
class AuraLog extends ChangeNotifier {
  AuraLog._();
  static final AuraLog instance = AuraLog._();

  static const int _maxEntries = 400;
  static const String _prefsKey = 'aura_diagnostics_v1';
  final List<AuraLogEntry> entries = [];

  static String redact(String input) {
    var out = input;
    out = out.replaceAll(
      RegExp(r'(key|secret|token|password|auth)[=: ]+[A-Za-z0-9_\-\.]{6,}',
          caseSensitive: false),
      r'$1=[redacted]',
    );
    out = out.replaceAll(RegExp(r'\b[A-Fa-f0-9]{32,}\b'), '[redacted]');
    return out;
  }

  void log(AuraLogCategory category, String message) {
    final entry = AuraLogEntry(DateTime.now(), category, redact(message));
    entries.insert(0, entry);
    if (entries.length > _maxEntries) {
      entries.removeRange(_maxEntries, entries.length);
    }
    debugPrint('Aura ${entry.line}');
    notifyListeners();
    _persist();
  }

  void info(String m) => log(AuraLogCategory.ui, m);
  void error(String m) => log(AuraLogCategory.error, m);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final list = (jsonDecode(raw) as List)
          .map((e) => AuraLogEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      entries
        ..clear()
        ..addAll(list.take(_maxEntries));
      notifyListeners();
    } catch (_) {
      // Diagnostics must never break the app.
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(entries.take(200).map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  void clear() {
    entries.clear();
    notifyListeners();
    _persist();
  }

  String exportText() => entries.reversed.map((e) => e.line).join('\n');
}
