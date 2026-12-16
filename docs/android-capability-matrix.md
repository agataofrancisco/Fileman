# Matriz de Capacidades Android

Por API level e classe de permissão. Fontes: documentação oficial Android (developer.android.com) e política Google Play. Não inventar acesso a diretórios privados.

Colunas: Função | Android min | Android target | Permissão | API | Confirmação do sistema? | Dados acessíveis | Dados inacessíveis | Fallback | Publicável na Play? | Evidência/URL | Resultado em device físico

| Função | min | target | Permissão | API | Confirmação sistema? | Acessível | Inacessível | Fallback | Play? | Evidência | Device físico |
|--------|-----|--------|-----------|-----|----------------------|-----------|-------------|----------|-------|-----------|---------------|
| Listar imagens/vídeos/áudio partilhados | 24 | 36 | READ_MEDIA_IMAGES/VIDEO/AUDIO (13+) | MediaStore / ContentResolver | Não (leitura) | Media indexado concedido | `/Android/data` de outras apps, bases de dados privadas | SAF / permissões parciais | Sim | developer.android.com/training/data-storage/shared/media | PENDING |
| Criar lixo (trash) de media | 30 | 36 | Nenhuma (própria URI) | MediaStore.createTrashRequest | Sim (dialog nativo) | URI MediaStore válida | Ficheiros fora do MediaStore | createDeleteRequest (permanente) | Sim | developer.android.com/reference/android/provider/MediaStore | PENDING (diálogo implementado, não validado no device) |
| Eliminar permanente media | 30 | 36 | Nenhuma (própria URI) | MediaStore.createDeleteRequest | Sim (dialog nativo) | URI MediaStore válida | Fora do MediaStore | Informar irreversível | Sim | developer.android.com | PENDING (diálogo implementado, não validado no device) |
| SAF abrir árvore de documentos | 24 | 36 | Nenhuma | ACTION_OPEN_DOCUMENT_TREE | Sim (picker) | Raiz selecionada pelo utilizador | `/Android/data`, `/Android/obb` (não presumir) | Seleção manual de ficheiros | Sim | developer.android.com/training/data-storage/shared/documents-files | PENDING |
| SAF listar subpastas | 24 | 36 | Nenhuma (URIs da árvore) | DocumentsContract.buildChildDocumentsUriUsingTree | Não (leitura) | Subpastas da árvore escolhida | Fora da árvore; `/Android/data` | Listar apenas a raiz | Sim | developer.android.com/reference/android/provider/DocumentsContract | PENDING |
| Miniaturas de media | 24 | 36 | READ_MEDIA_* | ContentResolver.loadThumbnail (29+) / Thumbnails legacy | Não | Media acessível | Itens sem miniatura | Ícone genérico | Sim | developer.android.com/reference/android/content/ContentResolver#loadThumbnail | PENDING |
| Hash SHA-256 local | 24 | 36 | READ_MEDIA_* | ContentResolver.openInputStream + MessageDigest | Não | Media acessível | Itens sem permissão/stream | Hash parcial + erro honesto | Sim | developer.android.com/reference/java/security/MessageDigest | PENDING |
| Volumes e espaço livre | 24 | 36 | Nenhuma | StatFs + getExternalFilesDirs | Não | Volumes acessíveis à app | Volumes não montados | Ocultar volume | Sim | developer.android.com/reference/android/os/StatFs | PENDING |
| Estatísticas de armazenamento por app | 28 | 36 | PACKAGE_USAGE_STATS (especial, **opcional**) | StorageStatsManager | Não | Nada por app sem a permissão; APK via ApplicationInfo | Dados/cache de outras apps | Tamanho do APK + abrir definições; com acesso concedido, cache medida e **Indisponível** quando negada | Sim (só com autorização do utilizador) | developer.android.com/reference/android/app/usage/StorageStatsManager | PENDING (implementado; validação em aparelho pendente) |
| Limpar cache de outra app | 24 | 36 | CLEAR_APP_CACHE (assinatura/sistema) | StorageManager.ACTION_CLEAR_APP_CACHE | Sim (se sistema) | Nada para apps de terceiros | Cache/dados de outras apps | ACTION_APPLICATION_DETAILS_SETTINGS | Sim (fallback) | developer.android.com/reference/android/os/storage/StorageManager | PENDING (não aplicável; fallback) |
| Limpar cache da própria LIVRE | 24 | 36 | Nenhuma | File.delete em cacheDir/externalCacheDir | Não | Cache da própria app | Dados internos, preferências, bases de dados | Confirmação + medição antes/depois | Sim | developer.android.com/reference/android/content/Context#getCacheDir | PENDING |
| Listar apps com lançador | 24 | 36 | Nenhuma (visibilidade via `<queries>`) | PackageManager.queryIntentActivities(MAIN/LAUNCHER) | Não | Apps com lançador visíveis | Apps sem lançador, QUERY_ALL_PACKAGES | Toggle "apps de sistema" + definições | Sim | developer.android.com/training/package-visibility | PENDING |
| Tamanho do APK por app | 24 | 36 | Nenhuma | ApplicationInfo.publicSourceDir + splitPublicSourceDirs | Não | APK base + splits | Dados/cache de outras apps | Mostrar "desconhecido" + definições | Sim | developer.android.com/reference/android/content/pm/ApplicationInfo | PENDING |
| Abrir definições de armazenamento do sistema | 24 | 36 | Nenhuma | Settings.ACTION_INTERNAL_STORAGE_SETTINGS (26+) / ACTION_SETTINGS | Não | Página oficial do SO | Nenhum dado direto | Mensagem explicativa | Sim | developer.android.com/reference/android/provider/Settings | PENDING |
| Abrir definições de armazenamento da app | 24 | 36 | Nenhuma | ACTION_APPLICATION_DETAILS_SETTINGS | Não | Página oficial do SO | Nenhum dado direto | Mensagem explicativa | Sim | developer.android.com | PENDING |
| MANAGE_EXTERNAL_STORAGE | 30 | 36 | Permissão especial | Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION | Sim (utilizador concede) | Amplo (sujeito a restrições fabricantes) | Diretórios privados de outras apps | Variante sem a permissão | Só se justificada à Play | developer.android.com/training/data-storage/manage-all-files | PENDING |
| WhatsApp media | 24 | 36 | READ_MEDIA_* | MediaStore / caminho candidato | Não | Media indexado acessível (20 itens na API 33) | Bases de dados privadas, conversas cifradas | SAF / seletor do utilizador | Sim | (candidato de descoberta, validado parcialmente) | PENDING (agrupamento por pastas, miniaturas e trash) |
| Relatório/histórico de limpeza (sessão) | 24 | 36 | Nenhuma | Memória da app (CleanupReportStore) | Não | Operações desta sessão | Histórico permanente | Relatório é só da sessão (perdido ao reiniciar) | Sim | (interno da app) | PENDING |
| Fila de revisão pré-limpeza | 24 | 36 | Nenhuma | Memória da app (CleanupReportStore) | Não | Itens selecionados em espera | Itens de outras sessões | Fila é só da sessão | Sim | (interno da app) | PENDING |
| OCR local (texto de documentos) | 24 | 36 | Nenhuma | ML Kit Text Recognition + cópia nativa content:// → temp file | Não | Imagens/documentos acessíveis via MediaStore | Ficheiros fora do MediaStore | Mostrar "não reconhecido" | Sim | ML Kit local, modelo pode baixar uma vez | PENDING |
| Classificação comercial Jev/TypeSafe (beta) | 24 | 36 | Nenhuma (JWT de sessão) | gateway Go + API oficial TypeSafe/Jev | Sim (opt-in + consentimento) | Imagem/texto OCR com consentimento | Sem consentimento, sem conta obrigatória | Classificação local por regras (fallback) | Sim (justificar uso comercial) | backend/jev-gateway | PENDING |

Versões cobertas na matriz: Android 11 (API 30), 13 (API 33), 14 (API 34), 15 (API 35), 16 (API 36).
Resultado em device físico: **PENDING** — nenhum dispositivo físico conectado neste ambiente.

## Estado do change 05 (2026-11-27)
- Implementado e compilado: MediaStore com `relativePath`, hash SHA-256 streaming,
  miniaturas nativas, SAF hierárquico, volumes via `StatFs`, diálogo de lixo e
  permissões Android 14+ com acesso visual parcial.
- `flutter analyze`: sem erros/avisos (apenas infos). `flutter test`: passa.
- **PENDING_DEVICE_VALIDATION:** diálogo de trash real, agrupamento de pastas
  do WhatsApp, miniaturas e listagem SAF recursiva no dispositivo.

## Estado do change 06 (2026-11-27)
- Implementado e compilado: listagem de apps com lançador via `<queries>` (sem
  `QUERY_ALL_PACKAGES`), tamanho do APK (base + splits), cache/dados internos/APK
  da própria LIVRE, limpeza apenas da cache da própria app, atalhos para
  definições oficiais (app, Chrome, armazenamento do sistema).
- **Sem o acesso de utilização (`PACKAGE_USAGE_STATS`) concedido**: dados/cache
  de outras apps não são mostrados (a UI diz **Indisponível**);
  a UI explica a limitação e não inventa métricas.
- `flutter analyze`: sem erros/avisos. `flutter test`: passa (13 testes). APK
  debug: sucesso.
- **PENDING_DEVICE_VALIDATION**: listagem de apps, tamanho do APK, limpeza da
  cache da própria LIVRE e abertura das definições no dispositivo.

## Estado do change 07 (2026-11-27)
- Implementado e compilado: fila de revisão (`/review`), histórico/relatório
  (`/cleanup-report`) e `CleanupReportStore` em memória (sessão apenas).
- Ficheiros grandes e duplicados enviam a seleção para a fila de revisão;
  WhatsApp mantém fluxo imediato mas regista operações no histórico.
- Sem métricas de "bytes libertados" inventadas (MediaStore não devolve);
  mostramos "selecionados" e comunicamos a limitação.
- `flutter analyze`: sem erros/avisos. `flutter test`: passa (17 testes). APK
  debug: sucesso.
- **PENDING_DEVICE_VALIDATION**: fila de revisão, diálogo único do sistema,
  relatório de operações e registo do WhatsApp no dispositivo.

## Estado do change 08 (2026-11-27)
- Implementado e compilado: OCR local via ML Kit Text Recognition (google_ml_kit)
  com cópia nativa content:// → ficheiro temporário; taxonomia de documentos por
  regras determinísticas (fatura, recibo, contrato, identificação, extrato,
  outro); ecrã `/classification` com OCR + classificação local.
- O modelo ML Kit pode ser descarregado na primeira utilização (ligação pontual).
- `flutter analyze`: sem erros/avisos. `flutter test`: passa (25 testes). APK
  debug: sucesso.
- **PENDING_DEVICE_VALIDATION**: OCR real de documento imagem e download do
  modelo ML Kit no dispositivo.

## Estado do change 09 (2026-11-27)
- Implementado e compilado: backend Go com `CreateSession` a devolver JWT,
  endpoints `/v1/consent` e `/v1/budget`, `/v1/classify` com consentimento e
  orçamento por sessão. Cliente Flutter (`JevClient`/`JevService`) com feature
  flag desligada por defeito, consentimento explícito e graceful fallback para
  local. Ecrã `/classification` com switch Jev (beta), seletor de consentimento,
  orçamento e resultado. Sem chaves de API no cliente; `deleteAuthorized=false`.
- Backend Go: `go build` e `go vet` OK.
- `flutter analyze`: sem erros/avisos. `flutter test`: passa (25 testes). APK
  debug: sucesso.
- **PENDING_DEVICE_VALIDATION**: gateway não está a correr neste ambiente;
  classificação Jev cai para fallback local sem rede; testar com gateway real
  e dispositivo físico.

