import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livre/features/ocr/ocr_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = MethodChannel('ao.libre.fileman/storage');
  const recognizer = MethodChannel('google_mlkit_text_recognizer');
  final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
  late Directory directory;
  late File temporary;
  late List<String> calls;
  String? nativeError;
  late bool engineFails;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ocr_service');
    temporary = File('${directory.path}/ocr_1.tmp')..writeAsStringSync('x');
    calls = [];
    nativeError = null;
    engineFails = false;
    messenger.setMockMethodCallHandler(storage, (call) async {
      calls.add(call.method);
      if (nativeError != null) throw PlatformException(code: nativeError!);
      return temporary.path;
    });
    messenger.setMockMethodCallHandler(recognizer, (call) async {
      if (engineFails) throw PlatformException(code: 'MODELO');
      return {'text': 'Texto fictício', 'blocks': <Object>[]};
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(storage, null);
    messenger.setMockMethodCallHandler(recognizer, null);
    directory.deleteSync(recursive: true);
  });

  test('uma imagem é copiada, lida e a cópia apagada', () async {
    final result = await OcrService.shared.recognizeTextFromUri('content://i');
    expect(result.text, 'Texto fictício');
    expect(calls, ['copyUriToTempFile']);
    expect(temporary.existsSync(), isFalse);
  });

  test('de um PDF lê-se a imagem da primeira página', () async {
    final result = await OcrService.shared.recognizeTextFromUri(
      'content://p',
      isPdf: true,
    );
    expect(result.success, isTrue);
    expect(calls, ['renderPdfPageToTempFile']);
    expect(temporary.existsSync(), isFalse);
  });

  test('um PDF protegido falha como ficheiro ilegível', () async {
    nativeError = 'PDF_PROTECTED';
    final result = await OcrService.shared.recognizeTextFromUri(
      'content://p',
      isPdf: true,
    );
    expect(result.success, isFalse);
    expect(result.text, isEmpty);
    expect(result.isFileUnreadable, isTrue);
  });

  test('uma falha do leitor também apaga a cópia', () async {
    engineFails = true;
    final result = await OcrService.shared.recognizeTextFromUri('content://i');
    expect(result.success, isFalse);
    expect(result.isFileUnreadable, isFalse);
    expect(temporary.existsSync(), isFalse);
  });
}
