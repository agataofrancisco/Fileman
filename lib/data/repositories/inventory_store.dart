import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/domain/entities/storage_volume.dart';

/// Conteúdo de `inventory.json`.
class InventorySnapshot {
  final DateTime? publishedAt;
  final List<StorageVolume> volumes;
  final List<StorageSource> sources;
  final List<IndexedFile> files;

  /// Só em inventários antigos, antes de `receipts.jsonl`.
  final List<ReceiptRecord> receipts;

  const InventorySnapshot({
    this.publishedAt,
    this.volumes = const [],
    this.sources = const [],
    this.files = const [],
    this.receipts = const [],
  });
}

/// Lê e grava `inventory.json` noutro isolado, para o ecrã não parar.
///
/// O ficheiro pode ter dezenas de MB: é percorrido por partes, sem criar uma
/// cópia intermédia da lista inteira.
class InventoryStore {
  static const int schemaVersion = 2;
  static const int _chunkBytes = 256 * 1024;

  final File _file;

  InventoryStore(File file) : _file = file;

  /// Retorna `null` se ainda não existir. Lança se não se conseguir ler.
  Future<InventorySnapshot?> load() async {
    if (!await _file.exists()) return null;
    final path = _file.path;
    return Isolate.run(() => _read(path));
  }

  /// Substitui o ficheiro de forma atómica.
  Future<void> save(InventorySnapshot snapshot) {
    final path = _file.path;
    return Isolate.run(() => _write(path, snapshot));
  }

  static InventorySnapshot _read(String path) {
    Object? decoded;
    final input = const Utf8Decoder()
        .fuse(const JsonDecoder(_revive))
        .startChunkedConversion(
          ChunkedConversionSink.withCallback(
            (values) => decoded = values.single,
          ),
        );
    final file = File(path).openSync();
    try {
      for (
        var chunk = file.readSync(_chunkBytes);
        chunk.isNotEmpty;
        chunk = file.readSync(_chunkBytes)
      ) {
        input.add(chunk);
      }
      input.close();
    } finally {
      file.closeSync();
    }
    final map = decoded as Map<String, dynamic>;
    return InventorySnapshot(
      // O formato legado não tinha data de análise; nesse caso a origem fica
      // desconhecida em vez de inventar uma data.
      publishedAt: _date(map['publishedAt']),
      volumes: _entries(map['volumes'], _volumeFromJson),
      sources: _entries(map['sources'], _sourceFromJson),
      files: (map['files'] as List? ?? const [])
          .whereType<IndexedFile>()
          .toList(),
      receipts: _entries(map['receipts'], ReceiptRecord.fromJson),
    );
  }

  /// Converte cada ficheiro assim que é lido, para não guardar o seu mapa.
  static Object? _revive(Object? key, Object? value) {
    if (key is! int ||
        value is! Map<String, dynamic> ||
        !value.containsKey('contentUri')) {
      return value;
    }
    return _tryParse(value, _fileFromJson);
  }

  static void _write(String path, InventorySnapshot snapshot) {
    final temporary = File('$path.tmp');
    final output = temporary.openSync(mode: FileMode.write);
    try {
      JsonUtf8Encoder(
          null,
          _toJson,
          _chunkBytes,
        ).startChunkedConversion(ByteConversionSink.from(_FileSink(output)))
        ..add({
          'schemaVersion': schemaVersion,
          'publishedAt': snapshot.publishedAt?.millisecondsSinceEpoch,
          'volumes': snapshot.volumes,
          'sources': snapshot.sources,
          'files': snapshot.files,
          if (snapshot.receipts.isNotEmpty) 'receipts': snapshot.receipts,
        })
        ..close();
      output.flushSync();
    } finally {
      output.closeSync();
    }
    temporary.renameSync(path);
  }

  /// Uma entrada ilegível é ignorada; as outras mantêm-se.
  static List<T> _entries<T>(
    Object? list,
    T Function(Map<String, dynamic>) parse,
  ) => [
    for (final raw in (list as List? ?? const []))
      if (raw is Map<String, dynamic>) ?_tryParse(raw, parse),
  ];

  static T? _tryParse<T>(
    Map<String, dynamic> map,
    T Function(Map<String, dynamic>) parse,
  ) {
    try {
      return parse(map);
    } catch (_) {
      return null;
    }
  }

  static Object? _toJson(Object? value) => switch (value) {
    IndexedFile() => _fileToJson(value),
    StorageVolume() => {
      'id': value.id,
      'displayName': value.displayName,
      'totalBytes': value.totalBytes,
      'freeBytes': value.freeBytes,
      'kind': value.kind,
      'mounted': value.mounted,
    },
    StorageSource() => {
      'id': value.id,
      'kind': value.kind.name,
      'rootUri': value.rootUri,
      'permissionState': value.permissionState.name,
      'coverage': value.coverage,
    },
    ReceiptRecord() => value.toJson(),
    _ => throw JsonUnsupportedObjectError(value),
  };

  static StorageVolume _volumeFromJson(Map<String, dynamic> map) =>
      StorageVolume(
        id: map['id'] as String,
        displayName: map['displayName'] as String,
        totalBytes: map['totalBytes'] as int?,
        freeBytes: map['freeBytes'] as int?,
        kind: map['kind'] as String,
        mounted: map['mounted'] as bool,
      );

  static StorageSource _sourceFromJson(Map<String, dynamic> map) =>
      StorageSource(
        id: map['id'] as String,
        kind: StorageSourceKind.values.byName(map['kind'] as String),
        rootUri: map['rootUri'] as String?,
        permissionState: PermissionState.values.byName(
          map['permissionState'] as String,
        ),
        coverage: map['coverage'] as String? ?? 'unknown',
      );

  static IndexedFile _fileFromJson(Map<String, dynamic> map) {
    return IndexedFile(
      id: map['id'] as String,
      sourceId: map['sourceId'] as String,
      contentUri: map['contentUri'] as String,
      displayName: map['displayName'] as String?,
      relativePath: map['relativePath'] as String?,
      mime: map['mime'] as String?,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt(),
      modifiedAt: _date(map['modifiedAt']),
      capturedAt: _date(map['capturedAt']),
      addedAt: _date(map['addedAt']),
      durationMs: (map['durationMs'] as num?)?.toInt(),
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      mediaKind: MediaKind.values.byName(map['mediaKind'] as String),
      fingerprint: map['fingerprint'] as String?,
      protected: map['protected'] as bool? ?? false,
      accessStatus: AccessStatus.values.byName(map['accessStatus'] as String),
      scanGeneration: (map['scanGeneration'] as num?)?.toInt() ?? 0,
      contentSignature: map['contentSignature'] as String?,
      sourceKind: map['sourceKind'] as String?,
      volumeName: map['volumeName'] as String?,
    );
  }

  static Map<String, dynamic> _fileToJson(IndexedFile f) {
    return {
      'id': f.id,
      'sourceId': f.sourceId,
      'contentUri': f.contentUri,
      'displayName': f.displayName,
      'relativePath': f.relativePath,
      'mime': f.mime,
      'sizeBytes': f.sizeBytes,
      'modifiedAt': f.modifiedAt?.millisecondsSinceEpoch,
      'capturedAt': f.capturedAt?.millisecondsSinceEpoch,
      'addedAt': f.addedAt?.millisecondsSinceEpoch,
      'durationMs': f.durationMs,
      'width': f.width,
      'height': f.height,
      'mediaKind': f.mediaKind.name,
      'fingerprint': f.fingerprint,
      'protected': f.protected,
      'accessStatus': f.accessStatus.name,
      'scanGeneration': f.scanGeneration,
      'contentSignature': f.contentSignature,
      'sourceKind': f.sourceKind,
      if (f.volumeName != null) 'volumeName': f.volumeName,
    };
  }

  static DateTime? _date(dynamic milliseconds) => milliseconds is num
      ? DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt())
      : null;
}

class _FileSink implements Sink<List<int>> {
  final RandomAccessFile _file;

  _FileSink(this._file);

  @override
  void add(List<int> data) => _file.writeFromSync(data);

  @override
  void close() {}
}
