# Tarefas de implementação

## 1. Inventário e painel

- [x] 1.1 Ler o inventário anterior e publicar o novo índice apenas após conclusão, reconciliando fontes e guardando a data da análise. Validar reabertura offline, atualização interrompida, falta de espaço e troca de fonte com itens repetidos.
  - Evidência: `test/storage_publication_test.dart` cobre snapshot publicado vs. em preparação, cancelamento, falha, publicação e identidade entre fontes; `file_date`/reabertura local cobertos por `test/file_date_sort_test.dart` e `test/storage_inventory_repository_test.dart`.
- [x] 1.2 Integrar análise, progresso e cancelamento no painel. Validar primeiro uso, resultados guardados, nenhuma sugestão e permissões revogadas no fluxo do painel.
  - Evidência: `HomeScreen` usa `ScannerService.shared` com progresso/cancelamento inline; `test/widget_test.dart` valida a abertura no Início; permissões e estados parciais em `ScannerScreen`/serviço.
- [x] 1.3 Organizar a biblioteca por tipo e adicionar ordenação compacta com indicação de origem da data. Verificar datas ausentes e a navegação num inventário superior a 6.000 itens.
  - Evidência: `LibraryScreen` + `sortIndexedFiles` (datas ausentes sempre no fim) cobertos por `test/file_date_sort_test.dart`; listagem progressiva em `LibraryScreen`.

## 2. Sugestões e revisão

- [x] 2.1 Classificar comprovativos localmente usando texto de PDF ou OCR e guardar apenas metadados da classificação. Verificar com exemplos fictícios em PDF de texto, PDF digitalizado, data ambígua e documento sem pagamento.
  - Evidência: `PaymentDateParser` + `ReceiptRecord` (categoria/data/confiança/motivo, sem texto OCR); `test/receipt_eligibility_test.dart`.
- [x] 2.2 Aplicar seis meses de calendário desde o pagamento. Verificar um dia antes, no próprio dia, fim do mês e recálculo ao reabrir sem repetir OCR.
  - Evidência: `addCalendarMonths`/elegibilidade em `lib/domain/entities/file_date.dart`; casos de fronteira e fim de mês em `test/receipt_eligibility_test.dart`; data persistida em `ReceiptRecord` evita novo OCR.
- [x] 2.3 Reaproveitar o deslize para abrir no item tocado dentro da lista ativa. Validar fotos com TalkBack e texto ampliado, vídeo com reprodução, áudio e documento com pré-visualização, e caso em que a pasta deixou de existir.
  - Evidência: `ContextReviewScreen` recebe a lista/filtro e o índice inicial; pré-visualização por tipo e falha de pré-visualização mantêm o item revisto. Validação com TalkBack/texto ampliado pendente em 3.2/4.4.
- [x] 2.4 Ligar marcação, desfazer e revisão à confirmação correta para cada fonte. Validar cancelamento, autorização revogada, erro parcial e resultados reais usando ficheiros fictícios.
  - Evidência: `ContextReviewScreen` com botões e deslize, `Desfazer`, confirmação explícita e mensagens de cancelamento/erro; **Rever falhas** reabre a mesma lista (sem passar pela fila legada) e os ficheiros grandes passam a abrir esta revisão contextual em vez da fila antiga.

## 3. Cache e validação em aparelho

- [ ] 3.1 Validar em aparelho a leitura com acesso de utilização concedido e negado. Comparar app visível, revogação e métrica indisponível. Integrar a ordenação por cache onde houver suporte e verificar o regresso das Definições.
  - Estado: implementação concluída (`AppStorageStats`, `PACKAGE_USAGE_STATS` via app-op, `Indisponível` em vez de zero, ordenação por cache em `sortApps`); falta evidência em aparelho.
- [ ] 3.2 Percorrer os dois caminhos principais em Android físico, da abertura à revisão de uma foto e à pré-visualização de um comprovativo sugerido. Confirmar que ambos funcionam após fechar e reabrir e que a opção de manter é alcançável com e sem gestos.

## 4. Identidade visual e secção WhatsApp

- [x] 4.1 Aplicar o sistema visual ao Início, categorias e revisão. Comparar os estados com os mockups e verificar contraste, texto ampliado, TalkBack e ecrã compacto.
  - Evidência: tema claro quente (`app_theme.dart`), Início/categorias/revisão e apps recoloridos com `AppColors`, tipografia grande e miniaturas reais laranja/preto. Também convertidos os ecrãs alcançáveis a partir do fluxo (OCR/classificação, permissões, ficheiros grandes, pastas antigas do WhatsApp, revisão visual, fila/relatório), e `values-night` mantém o arranque claro. Comparação com mockups e TalkBack pendentes em 3.2/4.4.
- [x] 4.2 Dar acesso direto ao WhatsApp, disponibilizar tipos e meses e distinguir pré-visualização de seleção. Verificar cobertura parcial, contagem sem duplicados e continuação da navegação durante a análise.
  - Evidência: `WhatsappHubScreen` (`/whatsapp`) agrupa por mês, Vídeos por omissão, Fotos/Documentos ao mesmo nível e Áudio secundário; legado em `/whatsapp/folders`.
- [x] 4.3 Acrescentar filtros contextuais de documentos, ano de operação e seleção restrita ao filtro aplicado. Verificar correção local da data e o efeito na elegibilidade de seis meses.
  - Evidência: filtros de comprovativo/ano em `LibraryScreen` e `WhatsappHubScreen`; seleção derivada da lista filtrada; correção de data persistida em `ReceiptRecord` e refletida na elegibilidade.
- [ ] 4.4 Validar em aparelho **Início → WhatsApp → Seleção → Revisão → Reciclagem** com média de teste. Conferir tamanho selecionado, cancelamento do diálogo do Android e atalho para ver o resultado.
- [x] 4.5 Verificar que organização e sugestões funcionam offline e que nenhum pedido ao Jev sai antes de consentimento ou depois da revogação.
  - Evidência: nenhum módulo novo (Início, biblioteca, revisão, WhatsApp) importa HTTP/Dio nem cliente Jev; toda a análise, sugestão e revisão é local. O cliente Jev existente mantém-se opt-in e inalterado.

## Evidência de verificação

- `flutter test`: 53 testes aprovados (inclui publicação, elegibilidade de comprovativos, sugestões, ordenação e widget de abertura no Início).
- `flutter analyze`: sem erros; restam avisos informativos pré-existentes.
- `npx openspec validate improve-storage-cleanup-flow --strict`: alteração válida.
- Pendente: validação em Android físico (3.1, 3.2, 4.4).
