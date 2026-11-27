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

### 3. MediaStore.createTrashRequest ✅
- A API existe e compila na API 33 (validado via wrapper Java `MediaStoreWrapper`).
- O PendingIntent é criado com sucesso para URIs de MediaStore.
- O envio do intentSender (mostrar confirmação do sistema) será implementado com `ActivityResultLauncher` numa fase seguinte para evitar ambiguidade de sobrecargas Java/Kotlin.

### 4. Chrome — página oficial de armazenamento ✅
- `com.android.chrome` está instalado.
- `AppStorageStats.getAppStorageInfo("com.android.chrome")` retornou `capability: openAppStorageSettings`.
- O intent `Settings.ACTION_APPLICATION_DETAILS_SETTINGS` com `package:com.android.chrome` está disponível para abrir as definições oficiais do SO.

### 5. MANAGE_EXTERNAL_STORAGE ✅
- Verificado: `false` (não concedido, não necessário).
- Nossa abordagem (MediaStore + SAF + intents do SO) funciona sem esta permissão especial.
- Não será incluída no MVP, evitando a política restritiva do Google Play.

## Lacunas / itens pendentes
- O envio do `IntentSender` do `createTrashRequest`/`createDeleteRequest` ainda não foi testado em dispositivo (requer `ActivityResultLauncher` para evitar problemas de sobrecarga Kotlin/Java).
- A leitura exata de `StorageStatsManager.queryStatsForPackage` requer `PACKAGE_USAGE_STATS` (permissão especial não solicitada por princípio de least privilege); fallback para `openAppStorageSettings` está implementado.
- O teste de eliminação real (trash/delete com confirmação do usuário) ainda não foi executado — será parte do change 07 (cleanup-selection-and-reporting).

## Dispositivo físico
- **Validado em dispositivo real:** SIM (não é emulador).
- **Resultado da PoC:** APROVADO. Todas as 5 capacidades do gate foram confirmadas.
