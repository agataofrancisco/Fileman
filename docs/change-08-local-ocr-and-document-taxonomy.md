# Change 08 — OCR local e taxonomia de documentos

**Estado:** implementado; validação física `PENDING_DEVICE_VALIDATION` (dispositivo desconectado).

## Objetivo
Extrair texto de documentos imagens localmente (OCR) e sugerir uma categoria de documento através de regras determinísticas, sem enviar nada para a nuvem e sem usar fornecedor comercial de IA. A classificação comercial via Jev/TypeSafe fica para a change 09 (opt-in, feature flag, orçamento).

## Implementação

### Nativo (Kotlin)
- `StorageBridge.copyUriToTempFile(uri)`: abre um `ContentResolver.openInputStream(uri)` e copia os bytes para um ficheiro temporário em `cacheDir` (ex.: `ocr_<timestamp>.tmp`), devolvendo o caminho. Necessário porque Flutter não lê diretamente `content://`.
- Novo wrapper Dart `StorageService.copyUriToTempFile(uri)`.

### Dart
- `lib/features/ocr/ocr_service.dart` — `OcrService.shared`:
  - `recognizeTextFromUri(contentUri)`: copia o URI para temp file, executa `GoogleMlKit.vision.textRecognizer().processImage(InputImage.fromFile(file))`, devolve o texto e blocos, apaga o temp file.
  - `recognizeTextFromFile(file)`: OCR direto num ficheiro local.
  - Funciona offline depois do modelo ML Kit ser baixado uma vez (a primeira utilização pode exigir ligação à Internet para descarregar o modelo).
- `lib/features/ocr/document_taxonomy.dart` — `DocumentTaxonomy.classify(text)`:
  - Regras determinísticas por palavras-chave (pt-AO + inglês): fatura, recibo, contrato, documento de identificação, extrato bancário, outro.
  - Confiança heurística (0.0–1.0) baseada na proporção de palavras-chave encontradas.
  - `toClassification()` devolve a entidade `Classification` (deleteAuthorized sempre false, source = local, status = classified/unknown).
  - Não é um modelo de linguagem, não chama a rede, não usa Jev/TypeSafe.
- `lib/features/ocr/classification_screen.dart` — rota `/classification`:
  - Campo para indicar o URI de conteúdo do documento.
  - Botão "Extrair texto (OCR local)" → apresenta o texto reconhecido.
  - Botão "Classificar (taxonomia local)" → apresenta categoria, subcategoria, confiança e códigos de razão.
  - Notas honestas: OCR local no dispositivo; modelo pode ser descarregado na primeira utilização; classificação baseada em regras determinísticas; nunca autoriza eliminação.
- Router: `/classification` passou de placeholder para `ClassificationScreen`.

### Testes
- `test/document_taxonomy_test.dart`: deteção de fatura, recibo, contrato, identificação, extrato, "outro" sem palavras-chave, confiança entre 0 e 1, `deleteAuthorized` false e `source` local.

## Decisões
- **OCR local (ML Kit)**, não envia imagens nem texto para qualquer servidor. O Jev/TypeSafe (nuvem, opt-in, beta) é a change 09.
- **Taxonomia por regras determinísticas**, não é um modelo de linguagem. É uma sugestão; o utilizador decide a categoria final.
- **Primeira utilização do ML Kit** pode descarregar o modelo (ligação pontual à Internet); depois funciona offline. Isto é comunicado no ecrã.
- **Não há ainda integração com o explorer** para OCR de um ficheiro selecionado; o utilizador indica o URI manualmente (pode obter no ecrã de ficheiros). Fica para uma iteração posterior.

## Validação
- `flutter analyze`: sem erros nem avisos (apenas infos de estilo).
- `flutter test`: 25 testes passam (inclui os 6 novos da taxonomia).
- `flutter build apk --debug`: sucesso.
- **PENDING_DEVICE_VALIDATION** (dispositivo `112111543J002747` desconectado):
  - OCR real de um documento imagem via MediaStore;
  - download do modelo ML Kit e reconhecimento offline depois;
  - classificação sugerida e confiança;
  - apagamento do ficheiro temporário.

## Checklist manual (quando o dispositivo reconectar)
1. `adb install -r build/app/outputs/flutter-apk/app-debug.apk`
2. Ir a `/classification`.
3. Indicar um URI de uma imagem de documento (MediaStore) e tocar em "Extrair texto (OCR local)".
4. Confirmar que o texto é reconhecido e apresentado.
5. Tocar em "Classificar (taxonomia local)" e confirmar categoria/confiança/códigos de razão.
6. Confirmar que nada é enviado para a nuvem e que `deleteAuthorized` é false.
7. Repetir com uma imagem sem texto → confiança baixa / "outro".

## Limitações conhecidas
- URIs `content://` requerem cópia nativa para ficheiro temporário antes do OCR.
- OCR de documentos fotografados depende da qualidade da imagem (iluminação, inclinação, resolução).
- O modelo de texto do ML Kit pode ser descarregado na primeira execução.
- Nenhuma persistência de classificações (Drift ainda não gerado).
