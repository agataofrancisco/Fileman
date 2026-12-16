# Security Checklist — LIVRE

## Estado da change 10 (hardening/Play)

- [x] Chave Jev apenas no backend Go (secrets), nunca no APK nem repositório.
    * `JEV_API_KEY` lida apenas no `main.go`/handlers; o cliente Flutter recebe um JWT de sessão.
- [-] `.env.example` sem chaves reais; `.gitignore` inclui `.env`.
    * Não há `.env.example`; não existem chaves reais no repo. `.gitignore` ignora `.env`, `*.secret`, `secrets.json`, `*.keystore`, `*.jks`.
- [x] Sem nomes/caminhos pessoais em logs ou telemetria.
    * `requestLogger` no gateway não loga query params, headers de autorização nem corpos de requisição/resposta.
- [x] Consentimento Jev gravado antes de qualquer upload; sem upload silencioso.
    * Feature flag desligada por defeito; consentimento por escopo (ocr/image) necessário em `/v1/classify`; sem consentimento → 403 / fallback local.
- [x] `deleteAuthorized` sempre `false` na classificação Jev.
    * Aplicado no modelo de resposta e no gateway (regra de negócio).
- [-] Revalidação pré-limpeza: `exists`, `permission`, `signature`, `protected`.
    * O trash/delete usa MediaStore (URI validados); não há revalidação de assinatura/ficheiro protegido antes da operação. Pendente de validação em device.
- [x] Preferir `createTrashRequest`; `createDeleteRequest` só para eliminação permanente explícita.
    * WhatsApp SAF delete requer dupla confirmação ("Compreendo que esta eliminação é permanente").
- [x] Nenhum `File(path).delete(recursive: true)` em diretórios desconhecidos/partilhados.
    * `OwnStorageInventory.clearCache` limpa apenas `cacheDir` e `externalCacheDir` da própria LIVRE.
- [-] Validação de URI, tamanho e MIME antes de leitura (proteção contra path traversal / ZIP bomba).
    * `copyUriToTempFile` valida esquema do URI e lê via `ContentResolver.openInputStream`; sem limite de tamanho nem validação de MIME estrita. Pendente.
- [-] Streaming seguro; limites de tamanho de ficheiro processado.
    * `FileHasher` faz streaming com deteção de truncagem; sem limite máximo de tamanho imposto. Pendente.
- [-] Timeouts e retry com exponential backoff + jitter no gateway (sem retry infinito).
    * `JevClient` usa timeout fixo (15s) e sem retry. O servidor HTTP tem timeouts de leitura/escrita. Retry não implementado.
- [x] Rate limit e quota por utilizador/dispositivo/sessão; trava global de custos.
    * `TokenBucket` por sessão + `GlobalCostCapCents` + orçamento por sessão (`/v1/budget`).
- [-] Cache de classificação com expiração e eliminação local.
    * Não implementado ainda.
- [-] Testes de revogação de permissão e volume removido durante operação.
    * Não executados (dispositivo físico desconectado → PENDING_DEVICE_VALIDATION).
- [x] Build de debug compila; analyzer/linter/test suite passam.
    * `flutter analyze` sem erros/avisos; `flutter test` passa; `flutter build apk --debug` OK.
- [-] Build de release (R8/minify) compila.
    * `minifyEnabled true` + `shrinkResources true` + `proguard-rules.pro` adicionados; build de release ainda não executado (carece de keystore de produção).
- [x] Funcionalidades sem suporte comunicadas honestamente (`unsupported`).
    * Docs e ecrãs comunicam limitações (SAF, documentos Android 13+, bytes libertados, etc.).
- [-] Estado `done` apenas com verificação executada, não por intenção.
    * Changes 05 a 10 marcadas `PENDING_DEVICE_VALIDATION` enquanto o dispositivo físico estiver desconectado.

## Hardening do manifesto e build
- [x] `AndroidManifest.xml`: escopo mínimo de permissões; `INTERNET` justificado (gateway Jev + modelo ML Kit); sem `QUERY_ALL_PACKAGES`/`AccessibilityService`. O acesso de utilização (`PACKAGE_USAGE_STATS`) é opcional, usado só para medir cache de outras apps e concedido pelo utilizador nas Definições do Android.
- [x] `build.gradle.kts` (app): `minifyEnabled true` / `shrinkResources true` em release com `proguard-rules.pro`; `compileSdk = targetSdk = 36`; `minSdk = 24`.
- [x] `proguard-rules.pro`: mantém Flutter, plugins (go_router, permission_handler, google_ml_kit), ML Kit e classes próprias.
- [x] Sistema visual claro (branco quente) em toda a app; `values-night` usa o mesmo `LaunchTheme` claro para evitar um flash escuro.
- [x] Privacy policy em pt-AO: `docs/privacy-policy-pt-AO.md`.
- [x] Conformidade Play atualizada: `docs/play-compliance.md`.

