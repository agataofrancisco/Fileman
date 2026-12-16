# Design do fluxo de limpeza

## Context

O app abre no painel e guarda um inventário JSON. A atualização escreve lotes e reconcilia por fonte, o que pode misturar resultados depois de trocar entre acesso por média e armazenamento partilhado. A triagem existente recebe tipo e pasta no WhatsApp. O OCR de documentos e a medição de cache própria já têm entradas no app.

## Goals / Non-Goals

Entrar na próxima ação com poucos toques e preservar a última análise válida. Manter o fluxo de ficheiros offline, o reconhecimento local e a autorização separada para métricas de cache. O Jev permanece fora da navegação principal. Uma operação que use o gateway Go exige consentimento online explícito e revogável, com indicação do que é enviado. A proposta exclui acesso a dados privados e limpeza automática de ficheiros pessoais.

## Pesquisa aplicada

| Referência | Decisão para o Espaceiro |
| --- | --- |
| [Files by Google — ficheiros grandes](https://support.google.com/files/answer/10434652) | Dar a cada grupo de sugestões um motivo, uma contagem, um tamanho e uma ação **Rever**. A seleção começa vazia. |
| [Files by Google — ordenar ficheiros](https://support.google.com/files/answer/9765314) | Manter a ordem num único seletor da lista, com **Mais antigos**, **Mais recentes** e **Maiores**. Mostrar a ordenação ativa. |
| [Swipewipe](https://swipewipe.com/) | Usar o mês como unidade de revisão e permitir retomar a sessão. |
| [Android Design — estrutura do conteúdo](https://developer.android.com/design/ui/mobile/guides/layout-and-content/content-structure) | Destacar o espaço livre e os títulos com tamanho tipográfico e espaço em branco. |
| [Nielsen Norman Group — divulgação progressiva](https://www.nngroup.com/articles/progressive-disclosure/) | Manter filtros de tipo, data e tamanho num painel contextual, com resumo dos filtros ativos na lista. |
| [Files by Google — duplicados](https://support.google.com/files/answer/9764075) | Proteger uma cópia identificada e mostrar grupos apenas quando a igualdade foi verificada. Reaproveitar o detetor existente se cumprir esse critério. |
| [Android StorageStatsManager](https://developer.android.com/reference/android/app/usage/StorageStatsManager) e [StorageStats](https://developer.android.com/reference/android/app/usage/StorageStats) | Mostrar cache como métrica separada do APK e dos dados. Pedir acesso de utilização no contexto e abrir as Definições da app para a limpeza. |

## Decisions

**Início e direção visual.** Usar os mockups enviados como referência de hierarquia, composição e interação. Os valores, datas e fotos ilustram estados de exemplo. Fundo branco quente, texto preto e cinza funcional, laranja na marca e seleção, títulos destacados, divisórias finas e listas com espaço para respirar. Usar miniaturas reais, grelha de duas colunas quando houver largura e adaptação em ecrãs compactos. Os botões principais usam preto com texto claro. Seleção tem contorno ou marca explícita e semântica.

**Início com ações no contexto.** Mostrar espaço livre e capacidade total. No primeiro uso, abrir a escolha de fonte e pedir acesso quando necessário. Manter **WhatsApp** visível como entrada direta desde o primeiro uso. Em **Para rever**, colocá-lo primeiro, seguido de sugestões disponíveis, como duplicados, vídeos grandes e capturas de ecrã. **Todos os ficheiros** dá acesso ao restante inventário. Mostrar progresso discreto no Início durante a análise e oferecer **Analisar de novo** após conclusão. Em acesso parcial, explicar apenas a restrição relevante e oferecer o próximo passo.

**WhatsApp.** Abrir em **Vídeos**, com **Fotos** e **Documentos** no mesmo nível e **Áudios** numa opção secundária. Média agrupada por mês, com grupo **Sem data** se necessário. Tocar na capa abre reprodução ou revisão contextual. Tocar no círculo marca. Com seleção ativa, a ação inferior leva a **Rever seleção** com contagem e tamanho. Nos Documentos, o painel de filtros oferece tipo e ano da operação. Um comprovativo abre a pré-visualização e permite corrigir a data localmente. Grupos como **Fotografias de produtos** dependem de classificação fiável, sem forçar a criação de um grupo vazio.

```mermaid
flowchart TD
  A[Início] --> B[WhatsApp]
  A --> C[Para rever ou Todos os ficheiros]
  B --> D[Categoria e período]
  C --> D
  D --> E[Seleção na lista ou por deslize]
  E --> F[Rever seleção]
  F --> G[Confirmar e mover para a Reciclagem]
  A --> H[Cache e Definições do Android]
```

**Resultados progressivos e cópia guardada.** Flutter recebe lotes dos adaptadores Kotlin de MediaStore, SAF ou acesso partilhado autorizado. A interface pode mostrar itens em curso com indicação de cobertura parcial, mantendo filtros, posição e seleção estáveis. Só depois da leitura bem-sucedida das fontes selecionadas a nova cópia substitui a última análise concluída. Deduplicar por identidade verificada. Aberturas leem a versão guardada, atualizam espaço livre separadamente e revalidam a autorização. Cancelamento ou falha conserva a versão anterior.

**Ordenação e comprovativos.** Guardar datas e respetiva origem. Para antiguidade, preferir captura quando disponível para média, depois modificação e, se disponível, data de adição com rótulo explícito. Para sugerir um comprovativo, usar apenas data de pagamento reconhecida e classificação corroborada pelo conteúdo. Extrair texto local de PDF antes de OCR. Processar candidatos em lotes canceláveis, guardar apenas categoria, data, confiança e motivo, e remover temporários. Se a leitura falhar, manter o item navegável. O limite usa seis meses de calendário no fuso do telefone, ajustando ao último dia do mês quando necessário. Recalcular elegibilidade no painel sem repetir OCR.

**Revisão por contexto.** Passar a lista ordenada de IDs e o ID tocado à revisão comum. Se a lista mudar, revalidar o acesso e avançar para um item ainda disponível da mesma seleção ou voltar à lista. Fotos têm deslize e botões **Manter** e **Marcar**. Vídeos mostram capa e ação **Reproduzir**; áudios e documentos têm pré-visualização adequada. Mostrar **Desfazer** e **Rever seleção** em qualquer ponto da sessão. Usar rótulos legíveis pelo TalkBack e testar texto ampliado. A confirmação mostra quantidade e tamanho selecionado, com texto distinto para lixo e remoção permanente. Usar confirmação do Android quando aplicável. Atualizar após o resultado observado e preservar seleções falhadas para nova revisão.

**Reciclagem e resultado.** Na revisão, permitir retirar itens e mostrar o peso da seleção. Usar **Mover para a Reciclagem** quando a fonte suportar a ação e mostrar o resultado com atalho para a Reciclagem, se disponível. Se a fonte só admitir remoção permanente, apresentá-la como ação distinta e com confirmação explícita. O tamanho selecionado é separado do espaço efetivamente libertado.

**Cache por autorização.** Medir cache própria. Para outras apps visíveis, testar `StorageStatsManager` no Android 8+ com acesso de utilização concedido e apresentar tamanho ordenado. Revalidar ao regressar das Definições e esconder valores anteriores quando o acesso for revogado. Em versões anteriores, negativa, erro do fabricante ou métrica ambígua, mostrar **Indisponível** e oferecer o atalho do sistema. O acesso amplo a ficheiros partilhados já presente no app é independente deste fluxo.

## Risks / Trade-offs

- OCR errado ou datas ambíguas → manter na biblioteca e excluir das sugestões por antiguidade.
- Pouco espaço ou interrupção → conservar a versão publicada e recuperar ou descartar a análise em curso.
- Dados mudam entre análise e remoção → revalidar identidade, permissão e existência antes da ação.
- Métrica de cache pode representar um grupo de apps com UID partilhado → não atribuir a várias apps nem somar como espaço recuperável.
- Ficheiros enviados para o lixo continuam a ocupar espaço em alguns fluxos → apresentar tamanho selecionado separado do espaço livre medido.

## Migration Plan

Importar o inventário legado quando legível, com data da análise como desconhecida se ausente. Manter uma cópia utilizável antes de trocar o formato. Introduzir painel e revisão em etapas, testar em aparelho Android e manter os fluxos anteriores disponíveis até validar os novos. Se a medição opcional falhar, manter as Definições como alternativa.
