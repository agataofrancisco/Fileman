/// Entidade imutável: ficheiro indexado pelo scanner.
enum MediaKind { image, video, audio, document, other }

enum AccessStatus { accessible, partial, inaccessible, protected }

class IndexedFile {
  final String id;
  final String sourceId;
  final String contentUri;
  final String? displayName;
  final String? relativePath;
  final String? mime;
  final int? sizeBytes;
  final DateTime? modifiedAt;
  final DateTime? capturedAt;
  final DateTime? addedAt;
  final int? durationMs;
  final int? width;
  final int? height;
  final MediaKind mediaKind;
  final String? fingerprint;
  final bool protected;
  final AccessStatus accessStatus;
  final int scanGeneration;
  final String? contentSignature;
  final String? sourceKind;

  /// Volume do MediaStore; `null` quando o sistema não o indica.
  final String? volumeName;

  const IndexedFile({
    required this.id,
    required this.sourceId,
    required this.contentUri,
    this.displayName,
    this.relativePath,
    this.mime,
    this.sizeBytes,
    this.modifiedAt,
    this.capturedAt,
    this.addedAt,
    this.durationMs,
    this.width,
    this.height,
    this.mediaKind = MediaKind.other,
    this.fingerprint,
    this.protected = false,
    this.accessStatus = AccessStatus.accessible,
    required this.scanGeneration,
    this.contentSignature,
    this.sourceKind,
    this.volumeName,
  });

  IndexedFile copyWith({
    String? id,
    String? sourceId,
    String? contentUri,
    String? displayName,
    String? relativePath,
    String? mime,
    int? sizeBytes,
    DateTime? modifiedAt,
    DateTime? capturedAt,
    DateTime? addedAt,
    int? durationMs,
    int? width,
    int? height,
    MediaKind? mediaKind,
    String? fingerprint,
    bool? protected,
    AccessStatus? accessStatus,
    int? scanGeneration,
    String? contentSignature,
    String? sourceKind,
    String? volumeName,
  }) {
    return IndexedFile(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      contentUri: contentUri ?? this.contentUri,
      displayName: displayName ?? this.displayName,
      relativePath: relativePath ?? this.relativePath,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      capturedAt: capturedAt ?? this.capturedAt,
      addedAt: addedAt ?? this.addedAt,
      durationMs: durationMs ?? this.durationMs,
      width: width ?? this.width,
      height: height ?? this.height,
      mediaKind: mediaKind ?? this.mediaKind,
      fingerprint: fingerprint ?? this.fingerprint,
      protected: protected ?? this.protected,
      accessStatus: accessStatus ?? this.accessStatus,
      scanGeneration: scanGeneration ?? this.scanGeneration,
      contentSignature: contentSignature ?? this.contentSignature,
      sourceKind: sourceKind ?? this.sourceKind,
      volumeName: volumeName ?? this.volumeName,
    );
  }
}
