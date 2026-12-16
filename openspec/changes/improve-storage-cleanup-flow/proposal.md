# Proposta

## Why

Quem precisa de espaço deve conseguir decidir o que rever logo no painel. Hoje o índice local, a classificação de recibos e o deslize do WhatsApp existem, mas não formam um percurso comum.

## What Changes

- Mostrar espaço livre, **Para rever** e **Todos os ficheiros** num Início com tipografia de grande escala, fundo branco quente, texto preto e laranja reservado à identidade e à seleção.
- Dar ao **WhatsApp** a primeira entrada de **Para rever** e uma secção própria acessível diretamente do Início, com o tamanho medido e navegação por tipo.
- Analisar progressivamente durante a navegação, pedir permissões no contexto e guardar a última análise concluída.
- Ordenar documentos e média por antiguidade, mostrar a data usada e abrir revisão de fotos e vídeos no contexto atual.
- Sugerir comprovativos identificados com confiança ao completarem seis meses de calendário desde o pagamento, com revisão e confirmação.
- Mostrar cache medida quando houver autorização e encaminhar a limpeza de cache de outras aplicações para as Definições.
- Integrar filtros, organização e sugestões no percurso principal. O Jev fica fora da navegação principal e o processamento online requer consentimento explícito.

## Capabilities

### New Capabilities

- `storage-inventory` — painel, persistência, atualização e biblioteca.
- `cleanup-review` — sugestões, classificação local de comprovativos e revisão contextual.
- `app-cache-insights` — medição autorizada e acesso à gestão de cache.
- `whatsapp-storage` — secção dedicada, exploração de média e comprovativos.
- `visual-experience` — sistema visual, hierarquia e estados acessíveis.

### Modified Capabilities

Nenhuma especificação base está registada em `openspec/specs`.

## Impact

Flutter (painel, explorador, OCR, revisão), repositório do índice e Kotlin (fontes Android e métricas). A proposta mantém a classificação local e a remoção sob controlo do utilizador. A medição de cache de terceiros depende de prova em aparelho real e da autorização do sistema. Cache privada continua sob gestão do Android.

Riscos principais: resultados desatualizados, falsos positivos de OCR, permissões revogadas e comportamento diferente por fabricante. Integrar em etapas reversíveis, manter o índice legado disponível até verificar a leitura da nova versão e preservar rotas antigas durante a transição. Reverter a nova interface ou desativar a medição opcional sem tocar nos ficheiros pessoais.
