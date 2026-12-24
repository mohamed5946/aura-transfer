import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/aura_models.dart';
import 'aura_log.dart';

/// Aura LAN engine, shared by Windows and Android.
///
/// Discovery: UDP broadcast on [discoveryPort].
/// Transfer: HTTP streaming on [transferPort] with pairing + HMAC auth,
/// approval before receiving, and resume via `.aura-part` files.
///
/// Only paired devices (QR scan or 6-digit code) can send files/clipboard.
/// Every request from a paired device is signed with the shared secret.
class AuraNetworkService extends ChangeNotifier {
  static const int discoveryPort = 45454;
  static const int transferPort = 45455;
  static const int maxFileBytes = 50 * 1024 * 1024 * 1024; // 50 GB
  static const int maxClipboardBytes = 1024 * 1024; // 1 MB
  static const Duration pairingTtl = Duration(minutes: 10);
  static const Duration approvalTimeout = Duration(seconds: 60);

  final String platform; // 'windows' or 'android'
  String deviceName;
  String deviceId = '';

  bool _autoAccept = false;
  bool _clipboardSync = true;
  bool turboMode = true;

  bool get autoAccept => _autoAccept;
  set autoAccept(bool v) {
    _autoAccept = v;
    _saveSettings();
    notifyListeners();
  }

  bool get clipboardSync => _clipboardSync;
  set clipboardSync(bool v) {
    _clipboardSync = v;
    _saveSettings();
    notifyListeners();
  }

  final Map<String, AuraPeer> _peers = {};
  final Map<String, String> _trustedSecrets = {}; // peerId -> shared secret
  final List<TransferItem> activeTransfers = [];
  final List<TransferItem> history = [];

  RawDatagramSocket? _udpSocket;
  HttpServer? _httpServer;
  Timer? _beaconTimer;
  Timer? _pruneTimer;
  String? localIp;
  bool started = false;
  String? startError;

  String _pairingKey = '';
  String _pairingCode = '';
  DateTime _pairingExpires = DateTime.fromMillisecondsSinceEpoch(0);

  void Function(String title, String metric,
      {bool isSuccess, double? progress})? onStatusBanner;

  /// UI approval hook. Return true to accept the incoming file.
  /// When null (or it throws), unpaired/auto-accept-off transfers are rejected.
  Future<bool> Function(IncomingRequest request)? onIncomingRequest;

  AuraNetworkService({required this.platform, required this.deviceName});

  List<AuraPeer> get peers {
    final list = _peers.values.toList()
      ..sort((a, b) => (b.paired ? 1 : 0).compareTo(a.paired ? 1 : 0));
    return list;
  }

  AuraPeer? get primaryPeer {
    final list = peers;
    if (list.isEmpty) return null;
    return list.firstWhere((p) => p.paired, orElse: () => list.first);
  }

  bool isTrusted(String peerId) => _trustedSecrets.containsKey(peerId);
  String get pairingCode => _pairingCode;

  // ---------- lifecycle ----------

  Future<void> start() async {
    await AuraLog.instance.load();
    await _loadSettings();
    if (_pairingKey.isEmpty) refreshPairing();
    localIp = await _resolveLocalIp();
    await _startHttpServer();
    await _startUdpDiscovery();
    started = _httpServer != null;
    AuraLog.instance.log(AuraLogCategory.network,
        'Aura started on $platform, ip=$localIp, http=${_httpServer != null}');
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      deviceId = prefs.getString('aura_device_id') ?? '';
      if (deviceId.isEmpty) {
        deviceId = _randomToken(12);
        await prefs.setString('aura_device_id', deviceId);
      }
      final savedName = prefs.getString('aura_device_name');
      if (savedName != null && savedName.trim().isNotEmpty) {
        deviceName = savedName;
      }
      _autoAccept = prefs.getBool('aura_auto_accept') ?? false;
      _clipboardSync = prefs.getBool('aura_clipboard_sync') ?? true;
      final trusted = prefs.getString('aura_trusted');
      if (trusted != null) {
        final map = jsonDecode(trusted) as Map<String, dynamic>;
        map.forEach((k, v) => _trustedSecrets[k] = v as String);
      }
    } catch (e) {
      AuraLog.instance.error('Settings load failed: $e');
      if (deviceId.isEmpty) deviceId = _randomToken(12);
    }
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aura_device_name', deviceName);
      await prefs.setBool('aura_auto_accept', _autoAccept);
      await prefs.setBool('aura_clipboard_sync', _clipboardSync);
      await prefs.setString('aura_trusted', jsonEncode(_trustedSecrets));
    } catch (e) {
      AuraLog.instance.error('Settings save failed: $e');
    }
  }

  static String _randomToken(int bytes) {
    final rnd = Random.secure();
    return base64Url
        .encode(List<int>.generate(bytes, (_) => rnd.nextInt(256)))
        .replaceAll('=', '');
  }

  // ---------- pairing ----------

  /// New pairing key + 6-digit code, valid for [pairingTtl].
  void refreshPairing() {
    _pairingKey = _randomToken(24);
    _pairingCode =
        (100000 + Random.secure().nextInt(900000)).toString();
    _pairingExpires = DateTime.now().add(pairingTtl);
    AuraLog.instance.log(AuraLogCategory.pairing, 'Pairing code refreshed');
    notifyListeners();
  }

  bool get _pairingValid => DateTime.now().isBefore(_pairingExpires);

  /// Payload encoded in the QR shown on Windows.
  Map<String, dynamic> pairingPayload() {
    if (!_pairingValid) refreshPairing();
    return {
      'app': 'aura',
      'v': 1,
      'id': deviceId,
      'name': deviceName,
      'platform': platform,
      'ip': localIp ?? '',
      'port': transferPort,
      'key': _pairingKey,
    };
  }

  String pairingQrData() => jsonEncode(pairingPayload());

  /// Phone side: pair using a scanned QR payload.
  Future<bool> pairWithQr(String qrData) async {
    try {
      final data = jsonDecode(qrData) as Map<String, dynamic>;
      if (data['app'] != 'aura') return false;
      final ip = data['ip'] as String? ?? '';
      final port = (data['port'] as num?)?.toInt() ?? transferPort;
      final key = data['key'] as String? ?? '';
      if (ip.isEmpty || key.isEmpty) return false;
      return await _sendPairRequest(ip, port, {'key': key});
    } catch (e) {
      AuraLog.instance.error('QR pairing failed: $e');
      return false;
    }
  }

  /// Phone side: pair using the 6-digit code shown on the other device.
  Future<bool> pairWithCode(String ip, String code) =>
      _sendPairRequest(ip.trim(), transferPort, {'code': code.trim()});

  Future<bool> _sendPairRequest(
      String ip, int port, Map<String, String> proof) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(Uri.parse('http://$ip:$port/pair'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'id': deviceId,
        'name': deviceName,
        'platform': platform,
        ...proof,
      }));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) {
        AuraLog.instance.log(
            AuraLogCategory.pairing, 'Pairing rejected: ${res.statusCode}');
        return false;
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      final peerId = data['id'] as String;
      final secret = data['secret'] as String;
      _trustedSecrets[peerId] = secret;
      await _saveSettings();
      _peers[peerId] = AuraPeer(
        id: peerId,
        name: data['name'] as String? ?? 'Aura Device',
        platform: data['platform'] as String? ?? 'windows',
        ip: ip,
        port: port,
        paired: true,
      );
      AuraLog.instance.log(AuraLogCategory.pairing,
          'Paired with ${_peers[peerId]!.name} ($ip)');
      onStatusBanner?.call('Paired', _peers[peerId]!.name, isSuccess: true);
      notifyListeners();
      return true;
    } catch (e) {
      AuraLog.instance.error('Pairing request failed: $e');
      return false;
    } finally {
      client.close();
    }
  }

  void unpair(String peerId) {
    _trustedSecrets.remove(peerId);
    final p = _peers[peerId];
    if (p != null) _peers[peerId] = p.copyWith(paired: false);
    _saveSettings();
    AuraLog.instance.log(AuraLogCategory.pairing, 'Unpaired $peerId');
    notifyListeners();
  }

  // ---------- auth ----------

  String _sign(String secret, String message) =>
      Hmac(sha256, utf8.encode(secret))
          .convert(utf8.encode(message))
          .toString();

  void _addAuth(HttpClientRequest req, AuraPeer peer, String message) {
    final secret = _trustedSecrets[peer.id];
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    req.headers.set('x-aura-peer-id', deviceId);
    req.headers.set('x-aura-ts', ts);
    if (secret != null) {
      req.headers.set('x-aura-auth', _sign(secret, '$message|$ts'));
    }
  }

  /// Returns the authenticated peer id, or null.
  String? _verifyAuth(HttpRequest req, String message) {
    final peerId = req.headers.value('x-aura-peer-id');
    final ts = req.headers.value('x-aura-ts');
    final auth = req.headers.value('x-aura-auth');
    if (peerId == null || ts == null || auth == null) return null;
    final secret = _trustedSecrets[peerId];
    if (secret == null) return null;
    final tsMs = int.tryParse(ts) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - tsMs;
    if (age.abs() > 5 * 60 * 1000) return null;
    final expected = _sign(secret, '$message|$ts');
    if (!_constantTimeEquals(expected, auth)) return null;
    return peerId;
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  // ---------- discovery ----------

  Future<String?> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      String? fallback;
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          fallback ??= addr.address;
          if (addr.address.startsWith('192.168.') ||
              addr.address.startsWith('10.') ||
              addr.address.startsWith('172.')) {
            return addr.address;
          }
        }
      }
      return fallback ?? '127.0.0.1';
    } catch (e) {
      AuraLog.instance.error('Local IP resolve failed: $e');
      return '127.0.0.1';
    }
  }

  Future<void> _startUdpDiscovery() async {
    try {
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = _udpSocket!.receive();
        if (dg == null) return;
        try {
          final data =
              jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          if (data['app'] != 'aura' || data['id'] == deviceId) return;
          final id = data['id'] as String;
          final isNew = !_peers.containsKey(id);
          _peers[id] = AuraPeer(
            id: id,
            name: data['name'] as String? ?? 'Aura Device',
            platform: data['platform'] as String? ?? 'unknown',
            ip: dg.address.address,
            port: (data['port'] as num?)?.toInt() ?? transferPort,
            paired: isTrusted(id),
          );
          if (isNew) {
            AuraLog.instance.log(AuraLogCategory.network,
                'Discovered ${_peers[id]!.name} at ${dg.address.address}');
          }
          notifyListeners();
        } catch (_) {
          // Ignore non-Aura LAN traffic.
        }
      }, onError: (Object e) {
        // Async socket errors (e.g. broadcast send EPERM when only mobile
        // data is up) must be logged, never uncaught startup errors.
        _logDiscoveryError(e);
      });
      _beaconTimer =
          Timer.periodic(const Duration(seconds: 2), (_) => _broadcast());
      _broadcast();
      _pruneTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        final cutoff = DateTime.now().subtract(const Duration(seconds: 12));
        final before = _peers.length;
        _peers.removeWhere((_, p) => p.lastSeen.isBefore(cutoff));
        if (_peers.length != before) notifyListeners();
      });
    } catch (e) {
      startError = 'Discovery failed: $e';
      AuraLog.instance.error('UDP discovery failed: $e');
    }
  }

  DateTime _lastDiscoveryErrorLog = DateTime.fromMillisecondsSinceEpoch(0);

  void _logDiscoveryError(Object e) {
    final now = DateTime.now();
    if (now.difference(_lastDiscoveryErrorLog).inSeconds < 30) return;
    _lastDiscoveryErrorLog = now;
    AuraLog.instance.log(AuraLogCategory.network,
        'Discovery broadcast not sent ($e). This is expected on mobile data only; connect to the same Wi-Fi as the PC for discovery. QR/code pairing still works by address.');
  }

  void _broadcast() {
    if (_udpSocket == null) return;
    final payload = utf8.encode(jsonEncode({
      'app': 'aura',
      'id': deviceId,
      'name': deviceName,
      'platform': platform,
      'port': transferPort,
    }));
    // Limited broadcast plus the subnet broadcast of our own address:
    // 255.255.255.255 alone is refused (EPERM) on some Android networks.
    final targets = <String>{'255.255.255.255'};
    final ip = localIp;
    if (ip != null) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
    for (final target in targets) {
      try {
        _udpSocket!.send(payload, InternetAddress(target), discoveryPort);
      } catch (e) {
        _logDiscoveryError(e);
      }
    }
  }

  // ---------- HTTP server ----------

  Future<void> _startHttpServer() async {
    try {
      _httpServer = await HttpServer.bind(
        InternetAddress.anyIPv4,
        transferPort,
        shared: true,
      );
      _httpServer!.listen(_handleRequest, onError: (Object e) {
        AuraLog.instance.error('HTTP server error: $e');
      });
    } catch (e) {
      startError = 'Transfer server failed: $e';
      AuraLog.instance.error('HTTP server bind failed: $e');
    }
  }

  void _json(HttpRequest req, int status, Map<String, dynamic> body) {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body))
      ..close();
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      switch ('${req.method} ${req.uri.path}') {
        case 'GET /ping':
          _json(req, 200, {'ok': true, 'name': deviceName, 'id': deviceId});
        case 'POST /pair':
          await _handlePair(req);
        case 'POST /clipboard':
          await _handleClipboard(req);
        case 'GET /upload-status':
          await _handleUploadStatus(req);
        case 'POST /upload':
          await _handleUpload(req);
        default:
          _json(req, 404, {'ok': false, 'error': 'not found'});
      }
    } catch (e) {
      AuraLog.instance.error('Request ${req.method} ${req.uri.path}: $e');
      try {
        _json(req, 500, {'ok': false, 'error': 'internal error'});
      } catch (_) {}
    }
  }

  Future<void> _handlePair(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    if (body.length > 8192) return _json(req, 413, {'ok': false});
    final data = jsonDecode(body) as Map<String, dynamic>;
    final peerId = data['id'] as String? ?? '';
    final key = data['key'] as String?;
    final code = data['code'] as String?;
    if (peerId.isEmpty || !_pairingValid) {
      return _json(req, 401, {'ok': false, 'error': 'pairing expired'});
    }
    String secret;
    if (key != null && _constantTimeEquals(key, _pairingKey)) {
      secret = _pairingKey;
    } else if (code != null && _constantTimeEquals(code, _pairingCode)) {
      secret = _randomToken(24);
    } else {
      AuraLog.instance.log(
          AuraLogCategory.pairing, 'Pairing attempt with wrong code/key');
      return _json(req, 401, {'ok': false, 'error': 'wrong code'});
    }
    _trustedSecrets[peerId] = secret;
    await _saveSettings();
    final name = data['name'] as String? ?? 'Aura Device';
    _peers[peerId] = AuraPeer(
      id: peerId,
      name: name,
      platform: data['platform'] as String? ?? 'android',
      ip: req.connectionInfo?.remoteAddress.address ?? '',
      port: transferPort,
      paired: true,
    );
    AuraLog.instance
        .log(AuraLogCategory.pairing, 'Paired with $name (incoming)');
    onStatusBanner?.call('Paired', name, isSuccess: true);
    refreshPairing(); // one-time use
    notifyListeners();
    _json(req, 200, {
      'ok': true,
      'id': deviceId,
      'name': deviceName,
      'platform': platform,
      'secret': secret,
    });
  }

  Future<void> _handleClipboard(HttpRequest req) async {
    final body = await utf8.decoder.bind(req).join();
    if (body.length > maxClipboardBytes) {
      return _json(req, 413, {'ok': false, 'error': 'too large'});
    }
    final digest = sha256.convert(utf8.encode(body)).toString();
    final peerId = _verifyAuth(req, 'POST|/clipboard|$digest');
    if (peerId == null) {
      AuraLog.instance.log(
          AuraLogCategory.clipboard, 'Rejected clipboard from unpaired device');
      return _json(req, 401, {'ok': false, 'error': 'not paired'});
    }
    if (_clipboardSync && body.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: body));
      AuraLog.instance.log(AuraLogCategory.clipboard,
          'Clipboard received (${body.length} chars)');
      onStatusBanner?.call('Clipboard Synced', '✓', isSuccess: true);
    }
    _json(req, 200, {'ok': true});
  }

  static String sanitizeFileName(String raw) {
    var name = raw.replaceAll('\\', '/').split('/').last.trim();
    name = name.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_');
    name = name.replaceAll(RegExp(r'^\.+'), '');
    if (name.isEmpty) name = 'received_file.bin';
    if (name.length > 180) {
      final dot = name.lastIndexOf('.');
      final ext = dot > 0 ? name.substring(dot) : '';
      name = '${name.substring(0, 180 - ext.length)}$ext';
    }
    return name;
  }

  Future<Directory> receiveDirectory() async {
    Directory? base;
    try {
      base = await getDownloadsDirectory();
    } catch (_) {}
    base ??= await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}Aura');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _partFile(String fileName) async {
    final dir = await receiveDirectory();
    return File(
        '${dir.path}${Platform.pathSeparator}$fileName.aura-part');
  }

  Future<void> _handleUploadStatus(HttpRequest req) async {
    final rawName = req.uri.queryParameters['file'] ?? '';
    final size = int.tryParse(req.uri.queryParameters['size'] ?? '') ?? -1;
    final fileName = sanitizeFileName(rawName);
    final peerId =
        _verifyAuth(req, 'GET|/upload-status|$fileName|$size');
    if (peerId == null) return _json(req, 401, {'ok': false});
    final part = await _partFile(fileName);
    final received = await part.exists() ? await part.length() : 0;
    _json(req, 200, {'ok': true, 'received': received});
  }

  Future<void> _handleUpload(HttpRequest req) async {
    final fileName = sanitizeFileName(
        Uri.decodeComponent(req.headers.value('x-aura-filename') ?? ''));
    final totalBytes =
        int.tryParse(req.headers.value('x-aura-size') ?? '') ?? -1;
    final offset =
        int.tryParse(req.headers.value('x-aura-offset') ?? '') ?? 0;
    final fromPeer = Uri.decodeComponent(
        req.headers.value('x-aura-sender') ?? 'Nearby Device');

    if (totalBytes < 0 || totalBytes > maxFileBytes || offset < 0 ||
        offset > totalBytes) {
      return _json(req, 400, {'ok': false, 'error': 'bad size'});
    }
    final peerId =
        _verifyAuth(req, 'POST|/upload|$fileName|$totalBytes|$offset');
    if (peerId == null) {
      AuraLog.instance.log(AuraLogCategory.transfer,
          'Rejected upload "$fileName" from unpaired device');
      return _json(req, 401, {'ok': false, 'error': 'not paired'});
    }

    // Approval before receiving (resumed transfers are already approved).
    if (offset == 0 && !_autoAccept) {
      final hook = onIncomingRequest;
      bool approved = false;
      if (hook != null) {
        try {
          approved = await hook(IncomingRequest(
            senderName: fromPeer,
            senderId: peerId,
            fileName: fileName,
            sizeBytes: totalBytes,
          )).timeout(approvalTimeout, onTimeout: () => false);
        } catch (e) {
          AuraLog.instance.error('Approval hook failed: $e');
        }
      }
      if (!approved) {
        AuraLog.instance.log(AuraLogCategory.transfer,
            'Incoming "$fileName" from $fromPeer rejected');
        onStatusBanner?.call(fileName, 'Rejected');
        return _json(req, 403, {'ok': false, 'error': 'rejected'});
      }
    }

    final part = await _partFile(fileName);
    final existing = await part.exists() ? await part.length() : 0;
    if (offset != existing) {
      return _json(req, 409,
          {'ok': false, 'error': 'offset mismatch', 'received': existing});
    }

    final item = TransferItem(
      id: 'rx_${DateTime.now().microsecondsSinceEpoch}',
      fileName: fileName,
      totalBytes: totalBytes == 0 ? 1 : totalBytes,
      direction: TransferDirection.incoming,
      peerName: fromPeer,
      transferredBytes: offset,
    );
    activeTransfers.insert(0, item);
    notifyListeners();
    AuraLog.instance.log(AuraLogCategory.transfer,
        'Receiving "$fileName" (${formatBytes(totalBytes)}) from $fromPeer at offset $offset');

    final sink = part.openWrite(mode: FileMode.append);
    final sw = Stopwatch()..start();
    final startBytes = offset;
    var lastEmitMs = 0;
    try {
      await for (final chunk in req) {
        sink.add(chunk);
        item.transferredBytes += chunk.length;
        if (item.transferredBytes > totalBytes) {
          throw const FormatException('received more bytes than declared');
        }
        final elapsed = sw.elapsedMilliseconds;
        if (elapsed - lastEmitMs >= 100) {
          lastEmitMs = elapsed;
          final sec = (elapsed / 1000.0).clamp(0.05, 999999.0);
          item.speedMBps =
              ((item.transferredBytes - startBytes) / (1024 * 1024)) / sec;
          onStatusBanner?.call(
            item.fileName,
            '${(item.progress * 100).round()}% • ${item.speedMBps.toStringAsFixed(0)} MB/s',
            progress: item.progress,
          );
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      if (item.transferredBytes != totalBytes) {
        throw FormatException(
            'incomplete: ${item.transferredBytes}/$totalBytes bytes');
      }
      final saved = await _finalizePart(part, fileName);
      item
        ..status = TransferStatus.completed
        ..savedPath = saved.path;
      activeTransfers.remove(item);
      history.insert(0, item);
      AuraLog.instance.log(
          AuraLogCategory.transfer, 'Received "$fileName" -> ${saved.path}');
      onStatusBanner?.call(item.fileName, 'Done ✓',
          isSuccess: true, progress: 1.0);
      notifyListeners();
      _json(req, 200, {'ok': true, 'path': saved.path});
    } catch (e) {
      await sink.close();
      item
        ..status = TransferStatus.failed
        ..error = '$e';
      activeTransfers.remove(item);
      history.insert(0, item);
      AuraLog.instance.error(
          'Receive "$fileName" failed at ${item.transferredBytes}/$totalBytes: $e (part kept for resume)');
      onStatusBanner?.call(item.fileName, 'Failed — will resume');
      notifyListeners();
      _json(req, 500, {'ok': false, 'error': 'transfer failed'});
    }
  }

  Future<File> _finalizePart(File part, String fileName) async {
    final dir = await receiveDirectory();
    var target = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (await target.exists()) {
      final dot = fileName.lastIndexOf('.');
      final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
      final ext = dot > 0 ? fileName.substring(dot) : '';
      var n = 1;
      while (await target.exists()) {
        target = File(
            '${dir.path}${Platform.pathSeparator}$stem ($n)$ext');
        n++;
      }
    }
    return part.rename(target.path);
  }

  // ---------- client ----------

  Future<bool> pingPeer(AuraPeer peer) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final sw = Stopwatch()..start();
      final req = await client
          .getUrl(Uri.parse('http://${peer.ip}:${peer.port}/ping'));
      final res = await req.close().timeout(const Duration(seconds: 5));
      await res.drain<void>();
      sw.stop();
      if (res.statusCode == 200) {
        onStatusBanner?.call(
            'Connected • ${peer.name}', '${sw.elapsedMilliseconds} ms',
            isSuccess: true);
        return true;
      }
    } catch (e) {
      AuraLog.instance.error('Ping ${peer.name} failed: $e');
    } finally {
      client.close();
    }
    return false;
  }

  Future<bool> sendClipboard(AuraPeer peer) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty) return false;
    return sendText(peer, text);
  }

  Future<bool> sendText(AuraPeer peer, String text) async {
    if (!isTrusted(peer.id)) {
      onStatusBanner?.call('Pair first', 'Scan the QR code');
      return false;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final digest = sha256.convert(utf8.encode(text)).toString();
      final req = await client
          .postUrl(Uri.parse('http://${peer.ip}:${peer.port}/clipboard'));
      _addAuth(req, peer, 'POST|/clipboard|$digest');
      req.headers.contentType = ContentType.text;
      req.write(text);
      final res = await req.close().timeout(const Duration(seconds: 8));
      await res.drain<void>();
      if (res.statusCode == 200) {
        AuraLog.instance.log(
            AuraLogCategory.clipboard, 'Clipboard sent to ${peer.name}');
        onStatusBanner?.call('Clipboard Synced', '✓', isSuccess: true);
        return true;
      }
      AuraLog.instance.error('Clipboard send rejected: ${res.statusCode}');
    } catch (e) {
      AuraLog.instance.error('Clipboard send failed: $e');
    } finally {
      client.close();
    }
    return false;
  }

  Future<int> _remoteReceivedBytes(
      AuraPeer peer, String fileName, int totalBytes) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse(
          'http://${peer.ip}:${peer.port}/upload-status?file=${Uri.encodeComponent(fileName)}&size=$totalBytes');
      final req = await client.getUrl(uri);
      _addAuth(req, peer, 'GET|/upload-status|$fileName|$totalBytes');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode != 200) return 0;
      final data = jsonDecode(body) as Map<String, dynamic>;
      final received = (data['received'] as num?)?.toInt() ?? 0;
      return received.clamp(0, totalBytes);
    } catch (_) {
      return 0;
    } finally {
      client.close();
    }
  }

  Future<bool> sendFile(AuraPeer peer, File file) async {
    if (!isTrusted(peer.id)) {
      onStatusBanner?.call('Pair first', 'Scan the QR code');
      AuraLog.instance.log(AuraLogCategory.transfer,
          'Send blocked: ${peer.name} is not paired');
      return false;
    }
    final totalBytes = await file.length();
    final fileName = sanitizeFileName(
        file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : '');
    final offset = await _remoteReceivedBytes(peer, fileName, totalBytes);
    if (offset > 0) {
      AuraLog.instance.log(AuraLogCategory.transfer,
          'Resuming "$fileName" from ${formatBytes(offset)}');
    }

    final item = TransferItem(
      id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
      fileName: fileName,
      totalBytes: totalBytes == 0 ? 1 : totalBytes,
      direction: TransferDirection.outgoing,
      peerName: peer.name,
      transferredBytes: offset,
    );
    activeTransfers.insert(0, item);
    notifyListeners();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    final sw = Stopwatch()..start();
    var lastEmitMs = 0;
    try {
      final req = await client
          .postUrl(Uri.parse('http://${peer.ip}:${peer.port}/upload'));
      _addAuth(req, peer, 'POST|/upload|$fileName|$totalBytes|$offset');
      req.headers.set('x-aura-filename', Uri.encodeComponent(fileName));
      req.headers.set('x-aura-size', totalBytes.toString());
      req.headers.set('x-aura-offset', offset.toString());
      req.headers.set('x-aura-sender', Uri.encodeComponent(deviceName));
      req.contentLength = totalBytes - offset;

      await for (final chunk in file.openRead(offset)) {
        req.add(chunk);
        item.transferredBytes += chunk.length;
        final elapsed = sw.elapsedMilliseconds;
        if (elapsed - lastEmitMs >= 100) {
          lastEmitMs = elapsed;
          final sec = (elapsed / 1000.0).clamp(0.05, 999999.0);
          item.speedMBps =
              ((item.transferredBytes - offset) / (1024 * 1024)) / sec;
          onStatusBanner?.call(
            item.fileName,
            '${(item.progress * 100).round()}% • ${item.speedMBps.toStringAsFixed(0)} MB/s',
            progress: item.progress,
          );
          notifyListeners();
        }
      }
      final res = await req.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode == 200) {
        item
          ..transferredBytes = item.totalBytes
          ..status = TransferStatus.completed;
        activeTransfers.remove(item);
        history.insert(0, item);
        AuraLog.instance.log(AuraLogCategory.transfer,
            'Sent "$fileName" to ${peer.name}');
        onStatusBanner?.call(item.fileName, 'Sent ✓',
            isSuccess: true, progress: 1.0);
        return true;
      }
      item
        ..status = res.statusCode == 403
            ? TransferStatus.rejected
            : TransferStatus.failed
        ..error = 'HTTP ${res.statusCode} $body';
      activeTransfers.remove(item);
      history.insert(0, item);
      AuraLog.instance.error(
          'Send "$fileName" failed: HTTP ${res.statusCode}');
      onStatusBanner?.call(
          item.fileName, res.statusCode == 403 ? 'Rejected' : 'Failed');
      return false;
    } catch (e) {
      item
        ..status = TransferStatus.failed
        ..error = '$e';
      activeTransfers.remove(item);
      history.insert(0, item);
      AuraLog.instance.error(
          'Send "$fileName" failed at ${item.transferredBytes}/$totalBytes: $e (resume supported)');
      onStatusBanner?.call(item.fileName, 'Failed — will resume');
      return false;
    } finally {
      client.close();
      notifyListeners();
    }
  }

  void updateDeviceName(String newName) {
    if (newName.trim().isEmpty) return;
    deviceName = newName.trim();
    _saveSettings();
    _broadcast();
    notifyListeners();
  }

  void clearHistory() {
    history.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _beaconTimer?.cancel();
    _pruneTimer?.cancel();
    _udpSocket?.close();
    _httpServer?.close(force: true);
    super.dispose();
  }
}
