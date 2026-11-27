/// Entidade imutável: uso de armazenamento por categoria.
import 'package:flutter/material.dart';

class StorageUsage {
  final String category;
  final String label;
  final int fileCount;
  final int totalBytes;
  final double percentOfTotal;
  final IconData? icon;

  const StorageUsage({
    required this.category,
    required this.label,
    required this.fileCount,
    required this.totalBytes,
    required this.percentOfTotal,
    this.icon,
  });
}

/// Entidade imutável: resumo de armazenamento por volume.
class VolumeSummary {
  final String volumeId;
  final String displayName;
  final int totalBytes;
  final int usedBytes;
  final int freeBytes;
  final double percentUsed;

  const VolumeSummary({
    required this.volumeId,
    required this.displayName,
    required this.totalBytes,
    required this.usedBytes,
    required this.freeBytes,
    required this.percentUsed,
  });
}

/// Categoria de ficheiro para agrupamento no dashboard/explorer.
enum FileCategory {
  images,
  videos,
  audio,
  documents,
  whatsapp,
  duplicates,
  largeFiles,
  oldFiles,
  other;

  String get label {
    switch (this) {
      case FileCategory.images: return 'Imagens';
      case FileCategory.videos: return 'Vídeos';
      case FileCategory.audio: return 'Áudio';
      case FileCategory.documents: return 'Documentos';
      case FileCategory.whatsapp: return 'WhatsApp';
      case FileCategory.duplicates: return 'Duplicados';
      case FileCategory.largeFiles: return 'Ficheiros grandes';
      case FileCategory.oldFiles: return 'Ficheiros antigos';
      case FileCategory.other: return 'Outros';
    }
  }

  IconData get icon {
    switch (this) {
      case FileCategory.images: return Icons.image;
      case FileCategory.videos: return Icons.videocam;
      case FileCategory.audio: return Icons.audiotrack;
      case FileCategory.documents: return Icons.description;
      case FileCategory.whatsapp: return Icons.chat;
      case FileCategory.duplicates: return Icons.copy;
      case FileCategory.largeFiles: return Icons.compare_arrows;
      case FileCategory.oldFiles: return Icons.access_time;
      case FileCategory.other: return Icons.folder;
    }
  }

  Color get color {
    switch (this) {
      case FileCategory.images: return const Color(0xFF8B5CF6);
      case FileCategory.videos: return const Color(0xFF22C55E);
      case FileCategory.audio: return const Color(0xFF3B82F6);
      case FileCategory.documents: return const Color(0xFFF59E0B);
      case FileCategory.whatsapp: return const Color(0xFF25D366);
      case FileCategory.duplicates: return const Color(0xFFA855F7);
      case FileCategory.largeFiles: return const Color(0xFFEF4444);
      case FileCategory.oldFiles: return const Color(0xFF6B7280);
      case FileCategory.other: return const Color(0xFF94A3B8);
    }
  }
}
