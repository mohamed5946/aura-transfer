enum TransferDirection { outgoing, incoming }

enum TransferStatus { active, paused, completed, failed, rejected }

class AuraPeer {
  final String id;
  final String name;
  final String platform; // 'windows' | 'android'
  final String ip;
  final int port;
  final bool paired;
  DateTime lastSeen;

  AuraPeer({
    required this.id,
    required this.name,
    required this.platform,
    required this.ip,
    required this.port,
    this.paired = false,
    DateTime? lastSeen,
  }) : lastSeen = lastSeen ?? DateTime.now();

  AuraPeer copyWith({bool? paired, String? name, String? ip}) => AuraPeer(
        id: id,
        name: name ?? this.name,
        platform: platform,
        ip: ip ?? this.ip,
        port: port,
        paired: paired ?? this.paired,
        lastSeen: lastSeen,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'platform': platform,
        'ip': ip,
        'port': port,
      };
}

class IncomingRequest {
  final String senderName;
  final String senderId;
  final String fileName;
  final int sizeBytes;
  const IncomingRequest({
    required this.senderName,
    required this.senderId,
    required this.fileName,
    required this.sizeBytes,
  });
  String get formattedSize => formatBytes(sizeBytes);
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

class TransferItem {
  final String id;
  final String fileName;
  final int totalBytes;
  final TransferDirection direction;
  final String peerName;
  int transferredBytes;
  double speedMBps;
  TransferStatus status;
  String? savedPath;
  String? error;
  final DateTime startedAt;

  TransferItem({
    required this.id,
    required this.fileName,
    required this.totalBytes,
    required this.direction,
    required this.peerName,
    this.transferredBytes = 0,
    this.speedMBps = 0,
    this.status = TransferStatus.active,
    this.savedPath,
    this.error,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();

  double get progress =>
      totalBytes <= 0 ? 0 : (transferredBytes / totalBytes).clamp(0.0, 1.0);

  String get formattedSize => formatBytes(totalBytes);

  /// Estimated seconds remaining, null when unknown.
  int? get etaSeconds {
    if (status != TransferStatus.active || speedMBps <= 0.01) return null;
    final remainingMB = (totalBytes - transferredBytes) / (1024 * 1024);
    if (remainingMB <= 0) return 0;
    return (remainingMB / speedMBps).ceil();
  }

  String get etaText {
    final eta = etaSeconds;
    if (eta == null) return '';
    if (eta < 60) return '${eta}s left';
    final m = eta ~/ 60;
    final s = eta % 60;
    return '${m}m ${s}s left';
  }
}
