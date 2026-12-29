import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Resultado de um reconhecimento de texto (OCR) local.
class OcrResult {
  final bool success;
  final String text;
  final List<String> blocks;
  final String? error;

  /// A falha é deste ficheiro (protegido, danificado, inacessível) e não do
  /// leitor de texto.
  final bool isFileUnreadable;

  const OcrResult({
    required this.success,
    this.text = '',
    this.blocks = const [],
    this.error,
    this.isFileUnreadable = false,
  });

  bool get hasText => text.isNotEmpty;
}

/// Serviço de OCR local (ML Kit Text Recognition).
///
/// Funciona offline depois do modelo ser baixado uma vez (a primeira utilização
/// pode exigir ligação à Internet para descarregar o modelo do ML Kit).
/// Não envia imagens nem texto para qualquer servidor.
///
/// O fluxo é:
///  1. Copia o URI de conteúdo (MediaStore/SAF) para um ficheiro temporário na
///     cache da app (via código nativo, já que Flutter não lê content://).
///  2. Executa o reconhecimento de texto localmente com o ML Kit.
///  3. Apaga o ficheiro temporário.
class OcrService {
  static final OcrService shared = OcrService._();
  OcrService._();

  final _textRecognizer = TextRecognizer();

  /// Reconhece texto a partir de um URI. De um PDF lê só a primeira página.
  Future<OcrResult> recognizeTextFromUri(
    String contentUri, {
    bool isPdf = false,
  }) async {
    if (contentUri.isEmpty) {
      return const OcrResult(success: false, error: 'URI de conteúdo vazia');
    }

    String? tempPath;
    try {
      tempPath = isPdf
          ? await StorageService.renderPdfPageToTempFile(contentUri)
          : await StorageService.copyUriToTempFile(contentUri);
      if (tempPath == null) {
        return const OcrResult(
          success: false,
          error: 'Não foi possível copiar o ficheiro para armazenamento temporário',
        );
      }

      final file = File(tempPath);
      if (!file.existsSync()) {
        return const OcrResult(success: false, error: 'Ficheiro temporário não criado');
      }

      final inputImage = InputImage.fromFile(file);
      final recognised = await _textRecognizer.processImage(inputImage);

      return OcrResult(
        success: true,
        text: recognised.text,
        blocks: recognised.blocks.map((block) => block.text).toList(),
      );
    } on StorageException catch (e) {
      return OcrResult(
        success: false,
        error: e.message,
        isFileUnreadable: true,
      );
    } on Exception catch (e) {
      return OcrResult(success: false, error: e.toString());
    } finally {
      if (tempPath != null) {
        try {
          await File(tempPath).delete();
        } catch (_) {
          // Ignorar falha ao apagar temporário
        }
      }
    }
  }

  /// Reconhece texto a partir de um ficheiro local.
  Future<OcrResult> recognizeTextFromFile(File file) async {
    if (!file.existsSync()) {
      return const OcrResult(success: false, error: 'Ficheiro não existe');
    }
    try {
      final inputImage = InputImage.fromFile(file);
      final recognised = await _textRecognizer.processImage(inputImage);
      return OcrResult(
        success: true,
        text: recognised.text,
        blocks: recognised.blocks.map((block) => block.text).toList(),
      );
    } on Exception catch (e) {
      return OcrResult(success: false, error: e.toString());
    }
  }

  void dispose() {
    _textRecognizer.close();
  }
}
