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
  static const String currentVersion = '1.0.4';
  static const String manifestUrl =
      'https://github.com/mohamed5946/aura-transfer/releases/latest/download/update.json';

  AuraUpdateState state = AuraUpdateState.idle;
  String? latestVersion;
  String? releaseNotes;
  String? downloadUrl;
  String? errorMessage;
  double downloadProgress = 0;
  double downloadSpeedMBps = 0;
  int downloadEtaSeconds = 0;
  int downloadedBytes = 0;
  int downloadTotalBytes = 0;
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
  ///
  /// v1.0.4: the old 8 s connect timeout failed outright on Mohamed's
  /// slow connection («HTTP connection timed out after 0:00:08,
  /// host: github.com»). Connect timeout is now 25 s, the response
  /// wait 40 s, and transient failures retry up to 3 attempts with
  /// backoff before the failure state is shown.
  Future<bool> check({required String platform}) async {
    state = AuraUpdateState.checking;
    errorMessage = null;
    notifyListeners();
    Object? lastError;
    for (var attempt = 1; attempt <= 3; attempt++) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25);
      try {
        final req = await client
            .getUrl(Uri.parse(manifestUrl))
            .timeout(const Duration(seconds: 30));
        req.headers.set('User-Agent', 'Aura/$currentVersion');
        final res = await req.close().timeout(const Duration(seconds: 40));
        final body = await utf8.decoder
            .bind(res)
            .join()
            .timeout(const Duration(seconds: 40));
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
        lastError = e;
        AuraLog.instance.error(
            'Update check attempt $attempt/3 failed: $e');
        if (attempt < 3) {
          await Future<void>.delayed(Duration(seconds: attempt * 2));
        }
      } finally {
        client.close();
      }
    }
    state = AuraUpdateState.failed;
    errorMessage =
        'Could not reach the update server after 3 tries. Check your internet connection and try again.\n$lastError';
    AuraLog.instance.error('Update check failed after retries: $lastError');
    notifyListeners();
    return false;
  }

  /// Downloads the update with resume: bytes land in `<file>.aura-part`
  /// and an interrupted download continues with an HTTP Range request
  /// instead of restarting from zero. Progress notifications are
  /// throttled (every 200 ms or 1%) so the UI stays smooth, and speed +
  /// ETA are exposed for the Updates page.
  Future<String?> download() async {
    final url = downloadUrl;
    if (url == null || url.isEmpty) {
      state = AuraUpdateState.failed;
      errorMessage = 'No download URL for this platform';
      notifyListeners();
      return null;
    }
    state = AuraUpdateState.downloading;
    downloadSpeedMBps = 0;
    downloadEtaSeconds = 0;
    notifyListeners();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    IOSink? sink;
    try {
      Directory? base;
      try {
        base = await getDownloadsDirectory();
      } catch (_) {}
      base ??= await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}Aura');
      if (!await dir.exists()) await dir.create(recursive: true);
      final fileName = Uri.parse(url).pathSegments.last;
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      final part = File('${file.path}.aura-part');
      var existing = await part.exists() ? await part.length() : 0;

      HttpClientResponse res;
      var startAttempt = 0;
      while (true) {
        startAttempt++;
        try {
          final req = await client
              .getUrl(Uri.parse(url))
              .timeout(const Duration(seconds: 40));
          req.headers.set('User-Agent', 'Aura/$currentVersion');
          if (existing > 0) {
            req.headers.set(HttpHeaders.rangeHeader, 'bytes=$existing-');
          }
          res = await req.close().timeout(const Duration(seconds: 60));
        } catch (e) {
          // Slow network: retry starting the download (resume file is
          // kept) instead of failing on the first timeout.
          AuraLog.instance.error(
              'Update download start attempt $startAttempt/3 failed: $e');
          if (startAttempt >= 3) rethrow;
          await Future<void>.delayed(Duration(seconds: startAttempt * 2));
          continue;
        }
        if (res.statusCode == 416 && existing > 0) {
          // Range not satisfiable: stale part file, start clean once.
          await res.drain<void>();
          await part.delete();
          existing = 0;
          continue;
        }
        break;
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw HttpException('download HTTP ${res.statusCode}');
      }
      final resumed = existing > 0 && res.statusCode == 206;
      if (!resumed) existing = 0;
      final total =
          res.contentLength > 0 ? existing + res.contentLength : 0;
      downloadTotalBytes = total;
      downloadedBytes = existing;
      downloadProgress = total > 0 ? existing / total : 0;
      if (resumed) {
        AuraLog.instance.log(AuraLogCategory.update,
            'Update download resumed at $existing of $total bytes');
      }
      sink = part.openWrite(
          mode: resumed ? FileMode.append : FileMode.write);
      var received = existing;
      var lastNotify = DateTime.now();
      var lastBytes = received;
      var lastProgress = downloadProgress;
      final startedAt = DateTime.now();
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        downloadedBytes = received;
        if (total > 0) downloadProgress = received / total;
        final now = DateTime.now();
        final sinceMs = now.difference(lastNotify).inMilliseconds;
        if (sinceMs >= 200 ||
            (downloadProgress - lastProgress).abs() >= 0.01) {
          final instMBps = sinceMs > 0
              ? (received - lastBytes) / (sinceMs / 1000) / (1024 * 1024)
              : 0.0;
          downloadSpeedMBps = downloadSpeedMBps == 0
              ? instMBps
              : downloadSpeedMBps * 0.6 + instMBps * 0.4;
          downloadEtaSeconds =
              (total > received && downloadSpeedMBps > 0)
                  ? ((total - received) /
                          (downloadSpeedMBps * 1024 * 1024))
                      .ceil()
                  : 0;
          lastNotify = now;
          lastBytes = received;
          lastProgress = downloadProgress;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (total > 0 && received < total) {
        throw HttpException(
            'download incomplete: $received of $total bytes (will resume)');
      }
      if (await file.exists()) await file.delete();
      await part.rename(file.path);
      downloadedPath = file.path;
      downloadProgress = 1;
      downloadEtaSeconds = 0;
      state = AuraUpdateState.downloaded;
      final secs =
          DateTime.now().difference(startedAt).inMilliseconds / 1000;
      AuraLog.instance.log(AuraLogCategory.update,
          'Update downloaded: ${file.path} ($received bytes in ${secs.toStringAsFixed(1)}s, avg ${secs > 0 ? ((received - existing) / secs / (1024 * 1024)).toStringAsFixed(2) : '?'} MB/s)');
      notifyListeners();
      return file.path;
    } catch (e) {
      // The .aura-part file stays on disk so the next attempt resumes.
      state = AuraUpdateState.failed;
      errorMessage = '$e';
      AuraLog.instance.error(
          'Update download failed (partial file kept for resume): $e');
      notifyListeners();
      return null;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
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
