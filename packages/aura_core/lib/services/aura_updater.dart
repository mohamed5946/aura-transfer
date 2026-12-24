import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'aura_log.dart';

/// DF-style in-app updater.
///
/// The manifest lives on the PUBLIC GitHub repo's latest release so it is
/// anonymously fetchable (never a private-repo URL). The first version is
/// installed manually once; in-app updates work from the next release on.
class AuraUpdater extends ChangeNotifier {
  static const String currentVersion = '1.0.1';
  static const String manifestUrl =
      'https://github.com/mohamed5946/aura-transfer/releases/latest/download/update.json';

  AuraUpdateState state = AuraUpdateState.idle;
  String? latestVersion;
  String? releaseNotes;
  String? downloadUrl;
  String? errorMessage;
  double downloadProgress = 0;
  String? downloadedPath;
  DateTime? lastChecked;

  bool get updateAvailable =>
      latestVersion != null &&
      compareVersions(latestVersion!, currentVersion) > 0;

  static int compareVersions(String a, String b) {
    List<int> parse(String v) => v
        .split('+')
        .first
        .split('-')
        .first
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final pa = parse(a);
    final pb = parse(b);
    for (var i = 0; i < 3; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  /// [platform] is 'android' or 'windows' — picks the right asset URL.
  Future<bool> check({required String platform}) async {
    state = AuraUpdateState.checking;
    errorMessage = null;
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(manifestUrl));
      req.headers.set('User-Agent', 'Aura/$currentVersion');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) {
        throw HttpException('manifest HTTP ${res.statusCode}');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      latestVersion = data['version'] as String?;
      releaseNotes = data['notes'] as String?;
      downloadUrl = (platform == 'android'
          ? data['androidUrl']
          : data['windowsUrl']) as String?;
      lastChecked = DateTime.now();
      state = updateAvailable
          ? AuraUpdateState.available
          : AuraUpdateState.upToDate;
      AuraLog.instance.log(AuraLogCategory.update,
          'Update check: current=$currentVersion latest=$latestVersion');
      notifyListeners();
      return updateAvailable;
    } catch (e) {
      state = AuraUpdateState.failed;
      errorMessage = '$e';
      AuraLog.instance.error('Update check failed: $e');
      notifyListeners();
      return false;
    } finally {
      client.close();
    }
  }

  Future<String?> download() async {
    final url = downloadUrl;
    if (url == null || url.isEmpty) {
      state = AuraUpdateState.failed;
      errorMessage = 'No download URL for this platform';
      notifyListeners();
      return null;
    }
    state = AuraUpdateState.downloading;
    downloadProgress = 0;
    notifyListeners();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Aura/$currentVersion');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw HttpException('download HTTP ${res.statusCode}');
      }
      final total = res.contentLength;
      Directory? base;
      try {
        base = await getDownloadsDirectory();
      } catch (_) {}
      base ??= await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}Aura');
      if (!await dir.exists()) await dir.create(recursive: true);
      final fileName = Uri.parse(url).pathSegments.last;
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      final sink = file.openWrite();
      var received = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          downloadProgress = received / total;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      downloadedPath = file.path;
      downloadProgress = 1;
      state = AuraUpdateState.downloaded;
      AuraLog.instance.log(AuraLogCategory.update,
          'Update downloaded: ${file.path} ($received bytes)');
      notifyListeners();
      return file.path;
    } catch (e) {
      state = AuraUpdateState.failed;
      errorMessage = '$e';
      AuraLog.instance.error('Update download failed: $e');
      notifyListeners();
      return null;
    } finally {
      client.close();
    }
  }
}

enum AuraUpdateState {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  failed,
}
