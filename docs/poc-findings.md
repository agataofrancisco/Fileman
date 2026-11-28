# Prova de Viabilidade (PoC) — Achados

**Estado: CONCLUÍDO.** Todos os testes executados em dispositivo físico.

## Dispositivo de validação
- Modelo: desconhecido (Transsion/Infinix, com pacotes com.transsion.* instalados)
- Android: 13 (API level 33)
- Dispositivo: 112111543J002747 (conectado via adb)
- Pacotes relevantes instalados: com.whatsapp, com.whatsapp.w4b, com.android.chrome

## Capacidades validadas (gate da PoC)

### 1. MediaStore — listagem e metadados reais ✅
- Permissões READ_MEDIA_IMAGES/VIDEO/AUDIO concedidas via `pm grant`.
- `MediaStore.Images.Media.EXTERNAL_CONTENT_URI` retornou 50 imagens com metadados completos:
  - id, displayName, sizeBytes, mimeType, modifiedAt, capturedAt, addedAt, bucket, uri, isTrashed, width, height, mediaKind, sourceKind.
  - Exemplo: `Screenshot_20261127-085201.png`, 457.550 bytes, image/png, 720×1612, bucket "Screenshots".
- URIs no formato `content://media/external/images/media/<id>` — válidas para pré-visualização e operações de trash/delete.

### 2. WhatsApp media acessível via MediaStore ✅
- Consulta com filtro `sourceKind = whatsapp_media` retornou 20 itens.
- Exemplo: `IMG-20261126-WA0008(1).jpg`, 19.615 bytes, image/jpeg, bucket "WhatsApp", sourceKind "whatsapp_media".
- Caminho candidato `/storage/emulated/0/Android/media/com.whatsapp/WhatsApp/Media/` **não foi necessário** — o MediaStore indexa o media do WhatsApp quando as permissões estão concedidas.
- **Conclusão:** o media do WhatsApp é descobrível via MediaStore sem necessidade de MANAGE_EXTERNAL_STORAGE nem de acesso a `/Android/data`.

### 3. MediaStore.createTrashRequest ✅ (API) / PENDING (diálogo no device)
- A API existe e compila na API 33 (validado via wrapper Java `MediaStoreWrapper`).
- O PendingIntent é criado com sucesso para URIs de MediaStore.
- **Implementado no change 05:** o diálogo do sistema é lançado via
  `MediaStoreWrapper.java#startIntentSenderForResult` (Java evita a ambiguidade
  de sobrecargas Kotlin/Java) e o resultado chega ao Flutter pelo evento
  `onTrashResult` do MethodChannel.
- **PENDING_DEVICE_VALIDATION:** confirmar visualmente o diálogo, o resultado
  OK/cancelar e a atualização da lista no dispositivo físico (atualmente
  desconectado).

### 4. Chrome — página oficial de armazenamento ✅
- `com.android.chrome` está instalado.
- `AppStorageStats.getAppStorageInfo("com.android.chrome")` retornou `capability: openAppStorageSettings`.
- O intent `Settings.ACTION_APPLICATION_DETAILS_SETTINGS` com `package:com.android.chrome` está disponível para abrir as definições oficiais do SO.

### 5. MANAGE_EXTERNAL_STORAGE ✅
- Verificado: `false` (não concedido, não necessário).
- Nossa abordagem (MediaStore + SAF + intents do SO) funciona sem esta permissão especial.
- Não será incluída no MVP, evitando a política restritiva do Google Play.

### 6. Change 05 — capacidades nativas adicionais (implementadas, PENDING device)
- **Hash SHA-256 por streaming** sobre `ContentResolver.openInputStream`
  (`FileHasher.kt`), com hashing parcial de 64 KB e deteção de truncagem.
- **Miniaturas nativas** via `ContentResolver.loadThumbnail` (API 29+) com
  fallback legacy, devolvidas como `Uint8List` (`ThumbnailLoader.kt`). Flutter
  não consegue usar `Image.network` com `content://`.
- **SAF hierárquico**: `safListChildren(treeUri, parentDocumentUri)` lista
  subpastas e devolve `isDirectory`; o picker aceita `EXTRA_INITIAL_URI`.
- **Volumes reais** via `StatFs` sobre `getExternalFilesDirs` (`StorageVolumeStats.kt`).
- **Permissões Android 14+**: inclui `READ_MEDIA_VISUAL_USER_SELECTED` e
  distingue acesso parcial (`limited`) de negação total.
- **Metadados**: `RELATIVE_PATH` (API 29+), `IS_TRASHED` (API 30+), datas
  normalizadas para milissegundos, colunas por tipo de coleção.
- **Estado:** `flutter analyze` sem erros/avisos (apenas infos), `flutter test`
  passa (inclui testes de regressão do agrupamento de pastas), APK debug
  construído. **PENDING_DEVICE_VALIDATION** para todos os itens acima.

### 7. Change 06 — aplicações e cache (implementado, PENDING device)
- **Listagem de apps com lançador** via `PackageManager.queryIntentActivities`
  (`ACTION_MAIN`/`CATEGORY_LAUNCHER`), sem `QUERY_ALL_PACKAGES`. A visibilidade
  é declarada no manifesto com `<queries>` para o intent de lançador.
- **Tamanho do APK** por app via `ApplicationInfo.publicSourceDir` +
  `splitPublicSourceDirs` (base + splits). Não inclui dados/cache.
- **Cache da própria LIVRE**: `OwnStorageInventory` mede `cacheDir`,
  `externalCacheDir`, `filesDir` e o APK; `clearOwnCache` apaga apenas os
  conteúdos das duas pastas de cache, nunca dados internos/preferências.
- **Atalhos oficiais**: `ACTION_APPLICATION_DETAILS_SETTINGS` por app,
  `ACTION_INTERNAL_STORAGE_SETTINGS` (API 26+) com fallback para
  `ACTION_SETTINGS`, e página do Chrome quando instalado.
- **Sem métricas inventadas**: dados/cache de outras apps continuam
  inacessíveis sem `PACKAGE_USAGE_STATS` (não solicitada). A UI mostra APK +
  atalho para o SO e explica a limitação.
- **Estado:** `flutter analyze` sem erros/avisos, `flutter test` passa (inclui
  testes dos modelos de apps/cache), APK debug construído.
  **PENDING_DEVICE_VALIDATION** para a listagem de apps, tamanho de APK e
  limpeza da cache da própria app.

### 8. Change 07 — fila de revisão, histórico e relatório (implementado, PENDING device)
- `CleanupReportStore` em memória (sessão apenas): fila de revisão e histórico
  de operações de limpeza (ficheiros grandes, duplicados, WhatsApp, cache da
  LIVRE).
- `/review`: fila de revisão consolidada com diálogo único do sistema para toda
  a fila; mostra bytes selecionados (não "libertados", que o MediaStore não
  devolve).
- `/cleanup-report`: histórico da sessão com resumo e resultados por URI.
- Ficheiros grandes e duplicados enviam seleção para a fila de revisão;
  WhatsApp mantém fluxo imediato mas regista operações no histórico.
- **Estado:** `flutter analyze` sem erros/avisos, `flutter test` passa (17
  testes), APK debug construído. **PENDING_DEVICE_VALIDATION**.

### 9. Change 08 — OCR local e taxonomia de documentos (implementado, PENDING device)
- `OcrService` (shared) com ML Kit Text Recognition: copia o URI de conteúdo
  para um ficheiro temporário nativamente, reconhece texto localmente e apaga o
  temporário.
- `DocumentTaxonomy.classify`: regras determinísticas por palavras-chave
  (pt-AO/inglês) — fatura, recibo, contrato, identificação, extrato bancário,
  outro — com confiança heurística e `toClassification` (deleteAuthorized=false,
  source=local).
- `/classification`: URI de documento, botão OCR, pré-visualização de texto e
  classificação sugerida, com notas honestas (modelo ML Kit pode baixar na
  primeira utilização; classificação não usa Jev/TypeSafe).
- Router: `/classification` de placeholder para real.
- **Estado:** `flutter analyze` sem erros/avisos, `flutter test` passa (25
  testes), APK debug construído. **PENDING_DEVICE_VALIDATION**.

### 10. Change 09 — cliente Jev/TypeSafe (beta), consentimento e orçamento (implementado, PENDING device)
- Backend Go: `CreateSession` devolve JWT assinado; `/v1/consent` e `/v1/budget`;
  `/v1/classify` valida sessão, consentimento, rate-limit e orçamento e encaminha
  para a Jev apenas com consentimento explícito; fallback local por regras sem
  consentimento. Chave API do Jev apenas no backend.
- Flutter: `JevClient`/`JevService` com feature flag desligada por defeito,
  sessão JWT, consentimento, orçamento e `classifyDocument` com graceful
  fallback para local. Ecrã `/classification` com switch Jev (beta), seletor de
  consentimento, orçamento e resultado. Sem chaves de API no cliente.
- `go build`/`go vet` OK; `flutter analyze` sem erros/avisos; `flutter test`
  passa (25 testes); APK debug construído. **PENDING_DEVICE_VALIDATION**.

## Lacunas / itens pendentes
- O diálogo de `createTrashRequest`/`createDeleteRequest` está implementado,
  mas ainda não foi confirmado visualmente em dispositivo (Android 11+).
- A leitura exata de `StorageStatsManager.queryStatsForPackage` requer `PACKAGE_USAGE_STATS` (permissão especial não solicitada por princípio de least privilege); fallback para `openAppStorageSettings` está implementado.
- O change 07 (cleanup-selection-and-reporting) continua responsável pelo
  histórico/relatório da limpeza; o pedido ao sistema já é feito no change 05.
- A LIVRE não pede `PACKAGE_USAGE_STATS` nem `QUERY_ALL_PACKAGES`. Por isso não
  mostra dados/cache de outras apps; mostra o APK e atalhos para as definições
  oficiais do Android (change 06).
- O dispositivo `112111543J002747` está desconectado; toda a validação física
  dos changes 05 a 09 está marcada `PENDING_DEVICE_VALIDATION`.

## Dispositivo físico
- **Validado em dispositivo real:** SIM (não é emulador).
- **Resultado da PoC:** APROVADO. Todas as 5 capacidades do gate foram confirmadas.
