import 'package:livre/features/scanner/storage_service.dart';

/// O que o Android deixa a aplicação ver.
class MediaAccess {
  final bool isGranted;
  final bool isDenied;
  final bool hasAllFiles;
  final int? apiLevel;

  const MediaAccess({
    required this.isGranted,
    required this.isDenied,
    required this.hasAllFiles,
    this.apiLevel,
  });

  /// Lança [StorageException] quando o sistema não responde.
  static Future<MediaAccess> read() async {
    final (permissions, allFiles) = await (
      StorageService.checkMediaPermissions(),
      StorageService.isManageExternalStorageGranted(),
    ).wait;
    if (permissions.containsKey('error')) {
      throw StorageException(
        'Não foi possível confirmar as permissões',
        'PERMISSIONS_UNAVAILABLE',
      );
    }
    return MediaAccess(
      isGranted: permissions['granted'] == true,
      isDenied: permissions['denied'] == true,
      hasAllFiles: allFiles,
      apiLevel: permissions['apiLevel'] as int?,
    );
  }

  /// A pessoa só autorizou parte das fotos e vídeos.
  bool get isLimited => !isGranted && !isDenied && !hasAllFiles;
  bool get hasFullMedia => isGranted || hasAllFiles;
  bool get hasAny => hasFullMedia || isLimited;

  /// Há ficheiros que ficam por contar. A partir do Android 11 (API 30), os
  /// documentos de outras aplicações só se vêem com acesso a todos os ficheiros.
  bool get isPartial =>
      isLimited || ((apiLevel ?? 0) >= 30 && !hasAllFiles);
}
