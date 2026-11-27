# Change 05 — Gestor de média do WhatsApp

**Estado:** implementado; validação física `PENDING_DEVICE_VALIDATION` (dispositivo desconectado).

## Objetivo
Permitir ao utilizador ver e gerir a média do WhatsApp (imagens, vídeos, áudio e
documentos) que o Android tenha indexado, com pastas reais ordenadas por tamanho,
filtros, pré-visualização, seleção e pedido de limpeza sempre confirmado pelo
sistema. A LIVRE não lê conversas, mensagens, bases de dados nem `/Android/data`.

## Implementação

### Nativo (Kotlin/Java)
- `MediaStoreInventory.kt`
  - Consulta por coleção (imagens, vídeos, áudio, documentos) para evitar
    colunas inválidas.
  - `RELATIVE_PATH` (API 29+), `IS_TRASHED` (API 30+), `BUCKET_DISPLAY_NAME`,
    datas normalizadas para milissegundos.
  - Filtros: `whatsappOnly`, `relativePath`, tamanho mínimo, data, ordenação.
  - `sourceKind = whatsapp_media` quando o caminho/bucket/nome indica WhatsApp.
- `FileHasher.kt` — SHA-256 streaming sobre `ContentResolver`, com hash parcial
  de 64 KB e deteção de truncagem.
- `ThumbnailLoader.kt` — miniaturas via `ContentResolver.loadThumbnail` (API 29+)
  e fallback legacy; devolve JPEG (`Uint8List`).
- `SafDocumentTreeInventory.kt` — picker com `EXTRA_INITIAL_URI`; listagem
  hierárquica (`listChildren`) com `isDirectory`; suporte a eliminação.
- `StorageVolumeStats.kt` — volumes e espaço livre reais via `StatFs`.
- `MediaStoreTrashAdapter.kt` + `MediaStoreWrapper.java` — lançamento do
  diálogo de lixo/eliminação do sistema e resultado via `onActivityResult`.
- `StoragePermissions.kt` — Android 14+ com `READ_MEDIA_VISUAL_USER_SELECTED`
  e distinção entre acesso parcial e negação.
- `StorageBridge.kt` — novos métodos (`hashFile`, `loadThumbnail`,
  `safListChildren`, `getVolumes`) e eventos (`onTrashResult`,
  `onPermissionsResult`, `onSafTreeSelected`).

### Flutter (Dart)
- `lib/features/whatsapp/whatsapp_media_service.dart`
  - Árvore de pastas a partir de `relativePath` (usa o **último** segmento
    `Media`, não o de `Android/media`) ou do bucket.
  - Totais recursivos, contagem, data mais recente; ordenação de pastas por
    tamanho decrescente e ficheiros por tamanho/data/nome.
  - Filtros de tipo, tamanho mínimo e data; notas honestas de cobertura.
  - Fonte SAF recursiva com limite de itens/profundidade e progresso.
- `lib/features/whatsapp/whatsapp_screen.dart`
  - Visão geral de pastas (maior primeiro) → drill-down com breadcrumbs.
  - Filtros, seleção múltipla, seleção de pasta, revisão obrigatória.
  - MediaStore: pedido de trash ao sistema; SAF: eliminação permanente com
    dupla confirmação.
- `lib/widgets/media_thumbnail.dart` — cache de miniaturas e fallback por ícone;
  usado no WhatsApp, explorer, duplicados e ficheiros grandes.
- `StorageInventoryRepositoryImpl.shared` — repositório partilhado na sessão,
  para que scanner, dashboard, explorer, duplicados e WhatsApp vejam os mesmos
  dados.
- `DuplicateDetectorService` — passou a usar hash nativo (antes tentava
  `File(content://)`, que não funciona).
- Router: `/whatsapp` real, `/results/largeFiles` antes de `/results/:category`,
  navegação migrada para `context.push/go`.

## Decisões
- **MediaStore é a fonte principal** (validada na API 33 com 20 itens de
  WhatsApp); **SAF é fallback** para pastas que o utilizador escolha.
- **Sem `MANAGE_EXTERNAL_STORAGE`**, sem root, sem acesso a `/Android/data`.
- **Nenhuma eliminação automática**: seleção → revisão → diálogo do sistema
  (MediaStore) ou dupla confirmação (SAF).
- Documentos podem não ser devolvidos em Android 13+ por falta de permissão
  adequada; a UI não inventa resultados e explica a limitação.

## Validação
- `flutter analyze`: sem erros nem avisos (apenas infos de estilo).
- `flutter test`: passa, incluindo testes de regressão de agrupamento de pastas
  (`test/whatsapp_media_service_test.dart`).
- `flutter build apk --debug`: sucesso.
- **PENDING_DEVICE_VALIDATION** (dispositivo `112111543J002747` desconectado):
  - diálogo de trash real e resultado OK/cancelar;
  - pastas do WhatsApp ordenadas por tamanho;
  - miniaturas de imagens/vídeos;
  - seleção SAF de `Android/media/com.whatsapp/WhatsApp/Media` e listagem
    recursiva;
  - comportamento em acesso parcial (Android 14+).

## Checklist manual (quando o dispositivo reconectar)
1. `adb install -r build/app/outputs/flutter-apk/app-debug.apk`
2. Conceder `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`.
3. Abrir `/whatsapp`: confirmar pastas (WhatsApp Images, Video, Voice Notes,
   Documents) ordenadas por tamanho.
4. Entrar numa pasta: confirmar ficheiros ordenados por tamanho e miniaturas.
5. Selecionar 1–2 itens e "Rever e limpar": confirmar aviso e diálogo do sistema;
   testar OK e cancelar.
6. Menu → "Escolher pasta manualmente (SAF)": escolher a pasta Media do
   WhatsApp; confirmar listagem e tamanhos (ou limitação explicada).
7. Verificar que nada é eliminado sem confirmação.

## Limitações conhecidas
- Dados do repositório são perdidos ao reiniciar a app (Drift ainda não gerado).
- Tamanhos via SAF podem estar incompletos (provider sem `COLUMN_SIZE`).
- A listagem SAF é limitada (1200 itens / profundidade 4) para não bloquear a UI.
- Em Android 13+, documentos do WhatsApp podem não ser visíveis sem permissão
  específica; a app indica a limitação em vez de inventar.
