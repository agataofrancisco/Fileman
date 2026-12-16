import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Cache simples de miniaturas (em memória, por sessão).
///
/// As miniaturas vêm do nativo via ContentResolver; não são descarregadas
/// da Internet nem enviadas para lado nenhum.
class MediaThumbnailCache {
  static final Map<String, Uint8List?> _cache = {};
  static final Map<String, Future<Uint8List?>> _inflight = {};
  static const int _maxEntries = 400;

  static Future<Uint8List?> load(String uri, {int size = 256}) {
    final key = '$uri@$size';
    if (_cache.containsKey(key)) {
      return Future.value(_cache[key]);
    }
    final existing = _inflight[key];
    if (existing != null) return existing;

    final future = StorageService.loadThumbnail(uri, size: size)
        .then((Uint8List? bytes) {
      if (_cache.length >= _maxEntries) _cache.clear();
      _cache[key] = bytes;
      _inflight.remove(key);
      return bytes;
    }).catchError((Object _) {
      _inflight.remove(key);
      return null;
    });

    _inflight[key] = future;
    return future;
  }

  static void clear() {
    _cache.clear();
    _inflight.clear();
  }
}

/// Miniatura de um ficheiro MediaStore/SAF, com fallback para ícone.
class MediaThumbnail extends StatefulWidget {
  final String uri;
  final double size;
  final IconData fallbackIcon;
  final Color fallbackColor;
  final double borderRadius;

  const MediaThumbnail({
    super.key,
    required this.uri,
    required this.fallbackIcon,
    required this.fallbackColor,
    this.size = 48,
    this.borderRadius = 8,
  });

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant MediaThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri || oldWidget.size != widget.size) {
      _future = _load();
    }
  }

  Future<Uint8List?> _load() {
    return MediaThumbnailCache.load(
      widget.uri,
      size: (widget.size * 2).round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: FutureBuilder<Uint8List?>(
          future: _future,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes != null && bytes.isNotEmpty) {
              return Image.memory(
                bytes,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
              );
            }
            return Container(
              color: AppColors.surfaceMuted,
              alignment: Alignment.center,
              child: Icon(
                widget.fallbackIcon,
                color: widget.fallbackColor,
                size: widget.size * 0.5,
              ),
            );
          },
        ),
      ),
    );
  }
}
