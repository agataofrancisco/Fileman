# Change 07 — Limpeza: fila de revisão, histórico e relatório

**Estado:** implementado; validação física `PENDING_DEVICE_VALIDATION` (dispositivo desconectado).

## Objetivo
Dar ao utilizador uma revisão consolidada antes de pedir ao sistema que elimine ficheiros, e um registo honesto das operações de limpeza da sessão. O diálogo de lixo/eliminação nativo (MediaStore) já existia desde o change 05; esta change adiciona as camadas em cima: fila de revisão, histórico e relatório.

## Implementação

### `lib/features/cleanup/cleanup_report_store.dart`
Armazém em memória, apenas durante a sessão da app (sem persistência ainda; perdido ao reiniciar — comunicado ao utilizador).
- `PendingCleanupItem`: item selecionado à espera de revisão (id, nome, MIME, bytes, URI, categoria, origem).
- `CleanupOperation`: registo de uma operação concluída/cancelada (timestamp, categoria, origem, método, contagem, bytes selecionados, sucesso, resultados por URI).
- `CleanupReportStore.shared` (singleton): fila de revisão (`addPending`/`removePending`/`clearPending`/`togglePending` + streams) e histórico (`recordOperation`/`history`/`clearHistory` + streams).
- Campo `selectedBytes` é honesto: são os bytes que o utilizador selecionou, **não** bytes efetivamente libertados (o MediaStore não devolve essa informação ao cliente).

### `lib/features/cleanup/review_queue_screen.dart` — rota `/review`
Fila de revisão. Mostra os itens selecionados nos ecrãs de ficheiros grandes e duplicados, agrupados, com totais (contagem + bytes selecionados).
- Cada item pode ser adicionado/removido da fila (checkbox).
- "Mover para o lixo" lança um único diálogo do sistema (`StorageService.trashUris`) para todos os itens com URI do MediaStore.
- Aguarda o resultado final do diálogo via stream `trashResults`, regista a operação no histórico, limpa a fila e navega para `/cleanup-report`.
- Itens sem URI (ex. SAF) não vão para o lixo aqui; a UI avisa.
- Nota honesta: nada é eliminado sem confirmação do sistema; a fila é só nesta sessão.

### `lib/features/cleanup/cleanup_report_screen.dart` — rota `/cleanup-report`
Histórico de operações da sessão (resumo + lista por operação com resultados por URI).
- Resumo: operações, itens, selecionados, sucessos/falhas.
- Cada operação: categoria, método, origem, data/hora, contagem, bytes selecionados, estado, resultados por URI.
- Nota: histórico só desta sessão; perdido ao reiniciar.
- Botão para limpar o histórico.

### Integração nos ecrãs de seleção
- **Ficheiros grandes (`/large-files`)**: ao confirmar, os itens selecionados vão para a fila de revisão (`/review`) em vez de lixo imediato.
- **Duplicados (`/duplicates`)**: idêntico — vai para a fila de revisão.
- **WhatsApp (`/whatsapp`)**: mantém o fluxo imediato existente (lixo MediaStore + eliminação permanente SAF), mas regista cada operação no `CleanupReportStore` para aparecer no relatório.
- Router: `/review` → `ReviewQueueScreen`, `/cleanup-report` → `CleanupReportScreen`.

### Testes
- `test/cleanup_report_store_test.dart`: fila (adicionar/remover/limpar, bytes), registo de operação, qualquer falha, último registo, limpeza do histórico, ordem mais recente primeiro.
- `test/app_storage_service_test.dart` (change 06): mantido.

## Decisões
- **Sem persistência ainda**: Drift não gerado; fila e histórico são só da sessão. Isto é comunicado nos ecrãs — não prometemos histórico permanente.
- **Não inventamos "bytes libertados"**: o MediaStore não devolve bytes removidos pelo diálogo do sistema. Mostramos "selecionados" e avisamos honestamente.
- **WhatsApp mantém fluxo imediato**: o ecrã do WhatsApp tem a sua própria revisão (bottom sheet) e fluxo SAF complexo; migra-lo para a fila global fica para uma change posterior. O histórico é registado.
- **Uma confirmação do sistema por fila**: o utilizador revê tudo de uma vez e confirma uma única vez, reduzindo diálogos repetitivos.

## Validação
- `flutter analyze`: sem erros nem avisos (apenas infos de estilo).
- `flutter test`: 17 testes passam (inclui os 4 novos da store).
- `flutter build apk --debug`: sucesso.
- **PENDING_DEVICE_VALIDATION** (dispositivo `112111543J002747` desconectado):
  - fila de revisão preenchida a partir de ficheiros grandes e duplicados;
  - diálogo único do sistema para toda a fila;
  - resultado (sucesso/cancelar) refletido no relatório;
  - operações do WhatsApp aparecem no histórico;
  - histórico perdido ao reiniciar (conforme esperado).

## Checklist manual (quando o dispositivo reconectar)
1. `adb install -r build/app/outputs/flutter-apk/app-debug.apk`
2. Ir a `/large-files`, selecionar ficheiros, "Adicionar à revisão" → confirmar que aparecem em `/review`.
3. Ir a `/duplicates`, selecionar cópias, "Adicionar à revisão" → confirmar que juntam à mesma fila.
4. Em `/review`, rever itens, remover algum, confirmar totais.
5. Tocar "Mover para o lixo": confirmar diálogo do sistema; testar OK e cancelar.
6. Após o diálogo, confirmar navegação para `/cleanup-report` e que a operação aparece com categoria/contagem/bytes.
7. Fazer uma operação no WhatsApp e confirmar que aparece no relatório.
8. Confirmar que o histórico fica vazio após reiniciar a app.

## Limitações conhecidas
- Fila e histórico não sobrevivem a reinício da app (sem Drift ainda).
- Bytes libertados não são reportados pelo MediaStore; só bytes selecionados.
- Eliminação permanente via SAF (WhatsApp) não passa pela fila global nesta change.
- Itens sem URI do MediaStore não são enviados ao lixo pela fila de revisão.
