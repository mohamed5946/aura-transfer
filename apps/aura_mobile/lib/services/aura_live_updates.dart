import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';

/// Real camera-cutout geometry in logical pixels, when Android reports one.
class AuraCutout {
  final double centerX;
  final double centerY;
  final double width;
  final double height;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final String source;
  const AuraCutout({
    required this.centerX,
    required this.centerY,
    required this.width,
    required this.height,
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    this.source = 'ok',
  });
}

/// Android Live Updates (route 2): a promoted ongoing notification with
/// ProgressStyle on Android 16+, falling back to a standard ongoing
/// progress notification on earlier versions. Implemented natively in
/// MainActivity (injected by tool/patch_platform.py) because Flutter has
/// no promoted-notification API. Every failure is logged, never thrown:
/// notifications must never break a transfer.
class AuraLiveUpdates {
  static const MethodChannel _channel =
      MethodChannel('com.mohamed.aura/live_updates');

  bool _promotionChecked = false;

  /// Reads the real camera cutout. The first query can run before the
  /// window is laid out into the cutout area (v1.0.2 log: "no display
  /// cutout" on a punch-hole phone), so retry briefly before giving up.
  Future<AuraCutout?> fetchCutout() async {
    Map<String, dynamic>? raw;
    for (var attempt = 0; attempt < 6; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(
            Duration(milliseconds: 250 * attempt));
      }
      try {
        raw = await _channel.invokeMapMethod<String, dynamic>('getCutout');
      } catch (e) {
        AuraLog.instance.error('Display cutout read failed: $e');
        return null;
      }
      if (raw != null && raw['found'] == true) break;
    }
    try {
      if (raw == null || raw['found'] != true) {
        AuraLog.instance.log(AuraLogCategory.ui,
            'Display cutout not reported after retries (${raw?['reason'] ?? 'no result'}); island uses top-centre pill');
        return null;
      }
      final data = raw;
      final density = (data['density'] as num?)?.toDouble() ?? 1.0;
      double v(String k) => ((data[k] as num?)?.toDouble() ?? 0) / density;
      final cutout = AuraCutout(
        centerX: (v('left') + v('right')) / 2,
        centerY: (v('top') + v('bottom')) / 2,
        width: v('right') - v('left'),
        height: v('bottom') - v('top'),
        left: v('left'),
        top: v('top'),
        right: v('right'),
        bottom: v('bottom'),
        source: '${data['reason'] ?? 'ok'}',
      );
      // Exact geometry in the log so a field report proves whether
      // the island is really anchored on the camera.
      AuraLog.instance.log(AuraLogCategory.ui,
          'Display cutout rect L${cutout.left.toStringAsFixed(1)} T${cutout.top.toStringAsFixed(1)} R${cutout.right.toStringAsFixed(1)} B${cutout.bottom.toStringAsFixed(1)}dp centre (${cutout.centerX.toStringAsFixed(1)}, ${cutout.centerY.toStringAsFixed(1)}) source=${cutout.source} density=$density');
      return cutout;
    } catch (e) {
      AuraLog.instance.error('Display cutout read failed: $e');
      return null;
    }
  }

  Future<void> _checkPromotionOnce() async {
    if (_promotionChecked) return;
    _promotionChecked = true;
    try {
      final raw =
          await _channel.invokeMapMethod<String, dynamic>('canPostPromoted');
      AuraLog.instance.log(AuraLogCategory.ui,
          'Live Updates: sdk=${raw?['sdk']} canPostPromotedNotifications=${raw?['canPost']} (${raw?['reason']})');
    } catch (e) {
      AuraLog.instance.error('Live Updates promotion check failed: $e');
    }
  }

  Future<void> showProgress({
    required String fileName,
    required bool incoming,
    required int percent,
    required String speedText,
    required String peerName,
  }) async {
    await _checkPromotionOnce();
    try {
      await _channel.invokeMethod('showProgress', {
        'title': incoming ? 'Receiving $fileName' : 'Sending $fileName',
        'text': '$percent% • $speedText • ${incoming ? 'from' : 'to'} $peerName',
        'percent': percent,
        'shortText': '$percent%',
        'incoming': incoming,
      });
    } catch (e) {
      AuraLog.instance.error('Live Update progress failed: $e');
    }
  }

  Future<void> finish({
    required String fileName,
    required bool success,
    required String detail,
  }) async {
    try {
      await _channel.invokeMethod('finish', {
        'title': success ? 'Transfer complete' : 'Transfer stopped',
        'text': '$fileName • $detail',
        'success': success,
      });
    } catch (e) {
      AuraLog.instance.error('Live Update finish failed: $e');
    }
  }

  Future<void> cancel() async {
    try {
      await _channel.invokeMethod('cancel');
    } catch (e) {
      AuraLog.instance.error('Live Update cancel failed: $e');
    }
  }
}
