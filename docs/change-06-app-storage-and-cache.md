# Change 06 — Aplicações e cache

**Estado:** implementado; validação física `PENDING_DEVICE_VALIDATION` (dispositivo desconectado).

## Objetivo
Dar ao utilizador uma visão honesta das aplicações instaladas e do espaço que a
própria LIVRE ocupa, com limpeza segura da cache da LIVRE e atalhos para as
definições oficiais do Android. Não prometer acesso a dados/cache de terceiros
que o Android não permite sem permissões especiais.

## Implementação

### Nativo (Kotlin)
- `InstalledAppsInventory.kt`
  - Lista apps com lançador via `PackageManager.queryIntentActivities` com
    `ACTION_MAIN` + `CATEGORY_LAUNCHER`.
  - Deduplica por pacote, inclui a própria LIVRE, filtra apps de sistema quando
    `includeSystem = false`.
  - Calcula o tamanho do APK (base + `splitPublicSourceDirs`), versão,
    instalação/atualização.
  - Ordena por tamanho de APK decrescente e depois por nome.
  - `isPackageInstalled(packageName)` para detetar o Chrome.
- `OwnStorageInventory.kt`
  - Mede `cacheDir`, `externalCacheDir`, `filesDir` e o APK da LIVRE.
  - `clearCache` apaga **apenas** os conteúdos de `cacheDir` e
    `externalCacheDir`; nunca `filesDir`, bases de dados, preferências ou
    `codeCacheDir`.
  - Mede antes/depois e devolve os bytes efetivamente libertados.
- `AppStorageStats.kt`
  - `openSystemStorageSettings()` com `ACTION_INTERNAL_STORAGE_SETTINGS`
    (API 26+) e fallback para `ACTION_SETTINGS`.
- `StorageBridge.kt`
  - Novos métodos: `listInstalledApps`, `isPackageInstalled`,
    `getOwnStorageInfo`, `clearOwnCache`, `openSystemStorageSettings`.
  - `clearOwnCache` corre em thread de background e devolve o resultado na UI
    thread.
- `AndroidManifest.xml`
  - `<queries>` com `MAIN`/`LAUNCHER` para visibilidade de apps com lançador,
    **sem** `QUERY_ALL_PACKAGES`.

### Flutter (Dart)
- `lib/features/apps/app_storage_service.dart`
  - Modelos `InstalledApp`, `OwnStorageInfo`, `ClearCacheResult`.
  - `AppStorageService` com listagem, estatísticas da própria app, limpeza de
    cache, deteção do Chrome e abertura de definições.
  - `formatBytes` centralizado para a UI.
- `lib/features/apps/apps_screen.dart`
  - Cabeçalho de privacidade: explica que dados/cache de terceiros não são
    acessíveis e que `PACKAGE_USAGE_STATS` não é solicitada.
  - Cartão da LIVRE: cache, dados internos, APK, soma acessível, botões
    "Definições" e "Limpar cache" (confirmação obrigatória; desativado se a
    cache estiver vazia).
  - Cartão do Chrome (se instalado): abre apenas as definições oficiais.
  - Cartão "Armazenamento do Android": abre as definições do sistema.
  - Lista de apps com procura por nome/pacote, toggle "Mostrar apps de
    sistema", tamanho do APK, versão e atalho para definições.
  - Estados de loading, erro, vazio, refresh por gesto e feedback honesto.
- Router: `/apps` passou de placeholder para `AppsScreen`.
- Testes: `test/app_storage_service_test.dart` (parsing de modelos, datas,
  totais e formatação de bytes).

## Decisões
- **Sem `PACKAGE_USAGE_STATS`**: é uma permissão especial de acesso a uso de
  apps; não é necessária para o objetivo e aumenta risco de política Play.
  Mostramos APK + definições oficiais em vez de inventar dados/cache.
- **Sem `QUERY_ALL_PACKAGES`**: usamos `<queries>` para `MAIN`/`LAUNCHER`, que
  cobre as apps que o utilizador vê no lançador. Apps sem lançador podem não
  aparecer; a UI explica e oferece o toggle de sistema.
- **Limpeza só da própria cache**: é a única cache que a LIVRE pode apagar
  diretamente com segurança. Outras apps são encaminhadas para o SO.
- **APK ≠ armazenamento total**: o tamanho mostrado é o dos APKs; não inclui
  dados, cache, bibliotecas nativas extraídas nem bases de dados do sistema.
  A UI usa "componentes acessíveis" em vez de "total da app".

## Validação
- `flutter analyze`: sem erros nem avisos (apenas infos de estilo).
- `flutter test`: 13 testes passam.
- `flutter build apk --debug`: sucesso.
- **PENDING_DEVICE_VALIDATION** (dispositivo `112111543J002747` desconectado):
  - listagem de apps com lançador e toggle de apps de sistema;
  - tamanho do APK e versão por app;
  - deteção do Chrome e abertura das definições;
  - medição e limpeza da cache da LIVRE (com confirmação);
  - abertura das definições de armazenamento do sistema.

## Checklist manual (quando o dispositivo reconectar)
1. `adb install -r build/app/outputs/flutter-apk/app-debug.apk`
2. Abrir `/apps` a partir do dashboard.
3. Confirmar que a lista mostra apps com lançador e que a procura filtra.
4. Ativar "Mostrar apps de sistema" e confirmar que a lista aumenta.
5. Tocar numa app e confirmar que abre as definições oficiais.
6. Confirmar o cartão do Chrome (se instalado) e o cartão do sistema.
7. Registar o tamanho da cache da LIVRE, tocar em "Limpar cache", confirmar o
   diálogo e verificar que o valor diminui e que os dados internos não são
   apagados.
8. Confirmar que nenhuma cache de outra app é apagada pela LIVRE.

## Limitações conhecidas
- Apps sem lançador podem não aparecer (visibilidade de pacotes do Android 11+).
- Dados/cache de outras apps não são visíveis sem `PACKAGE_USAGE_STATS`.
- O tamanho do APK não representa o footprint completo da app.
- A limpeza da cache da LIVRE pode remover temporariamente imagens em cache da
  própria UI; é seguro e não afeta dados do utilizador.
- O repositório de inventário continua apenas em memória até o Drift ser gerado.

## Atualização — change `improve-storage-cleanup-flow`
- O acesso de utilização (`PACKAGE_USAGE_STATS`) passou a ser **opcional**: o
  utilizador pode concedê-lo nas Definições para ver a cache de outras apps.
  Sem autorização, a métrica mostra **Indisponível** (nunca zero) e a lista
  continua ordenável pelo tamanho conhecido/APK.
- O ecrã "Aplicações e cache" foi convertido para o sistema visual claro quente.

