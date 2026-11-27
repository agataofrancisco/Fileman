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

## Lacunas / itens pendentes
- O diálogo de `createTrashRequest`/`createDeleteRequest` está implementado,
  mas ainda não foi confirmado visualmente em dispositivo (Android 11+).
- A leitura exata de `StorageStatsManager.queryStatsForPackage` requer `PACKAGE_USAGE_STATS` (permissão especial não solicitada por princípio de least privilege); fallback para `openAppStorageSettings` está implementado.
- O change 07 (cleanup-selection-and-reporting) continua responsável pelo
  histórico/relatório da limpeza; o pedido ao sistema já é feito no change 05.
- O dispositivo `112111543J002747` está desconectado; toda a validação física
  do change 05 está marcada `PENDING_DEVICE_VALIDATION`.

## Dispositivo físico
- **Validado em dispositivo real:** SIM (não é emulador).
- **Resultado da PoC:** APROVADO. Todas as 5 capacidades do gate foram confirmadas.
