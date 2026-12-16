## ADDED Requirements

### Requirement: Sugestão explicável de comprovativos
O Espaceiro SHALL sugerir para revisão comprovativos reconhecidos localmente com confiança ao completarem seis meses de calendário desde a data do pagamento. Cada sugestão apresenta motivo, data e tamanho quando conhecido.

#### Scenario: Limite de seis meses
- **GIVEN** dois pagamentos confirmados, um com seis meses de calendário completos e outro a um dia de completar seis meses
- **WHEN** a pessoa abre as sugestões
- **THEN** apenas o primeiro é elegível pela regra de antiguidade

#### Scenario: PDF digitalizado e data incerta
- **WHEN** o reconhecimento local de um PDF digitalizado não encontra uma data de pagamento fiável
- **THEN** o documento continua na biblioteca e fica fora das sugestões por antiguidade

#### Scenario: Grupo sem itens elegíveis
- **WHEN** nenhuma sugestão está disponível
- **THEN** o painel oferece a biblioteca como próximo passo sem apresentar uma limpeza vazia

### Requirement: Revisão no contexto
O Espaceiro SHALL abrir a triagem de fotos e vídeos na lista e no item escolhidos, com ações rotuladas equivalentes aos gestos e opção de desfazer.

#### Scenario: Abrir uma foto da lista filtrada
- **WHEN** a pessoa toca numa foto de uma pasta
- **THEN** a revisão começa nessa foto e percorre apenas a lista atual na ordem apresentada

#### Scenario: Ver um vídeo
- **WHEN** a pessoa toca na capa de um vídeo durante a triagem
- **THEN** pode reproduzi-lo e regressar ao mesmo ponto da revisão

#### Scenario: Marcar e desfazer
- **WHEN** a pessoa desliza à esquerda ou usa **Marcar** e depois toca em **Desfazer**
- **THEN** o item volta à revisão e deixa de contar na seleção

### Requirement: Confirmação e resultado
O Espaceiro SHALL exigir seleção explícita e confirmação antes de qualquer remoção e indicar se a ação usa lixo ou eliminação permanente.

#### Scenario: Cancelar ou perder acesso
- **WHEN** a pessoa cancela ou o Android retira acesso a um item marcado
- **THEN** o item afetado não é removido e recebe o estado correspondente

#### Scenario: Resultado parcial
- **WHEN** parte da seleção é removida e parte falha
- **THEN** a interface atualiza os itens confirmados, indica as falhas e mantém os restantes disponíveis para nova revisão

#### Scenario: Confirmar envio para a Reciclagem
- **WHEN** há itens selecionados que suportam Reciclagem
- **THEN** a revisão apresenta as miniaturas ou nomes, permite retirar itens, mostra quantidade e tamanho selecionado e avisa que os ficheiros podem continuar a ocupar espaço até à eliminação definitiva
- **AND** após confirmação bem-sucedida do Android, mostra o resultado e oferece **Ver Reciclagem** quando disponível

### Requirement: Organização integrada e consentimento online
Os filtros, grupos e sugestões SHALL estar disponíveis no fluxo principal sem expor o Jev como ecrã, ação ou dependência. O processamento online SHALL depender de consentimento explícito e revogável.

#### Scenario: Uso sem consentimento online
- **WHEN** a pessoa analisa ou navega sem rede ou sem consentimento
- **THEN** a organização local continua disponível e nenhum ficheiro, texto ou metadado é enviado ao Jev

#### Scenario: Grupos com dados suficientes
- **WHEN** a análise identifica itens que correspondem às regras de uma categoria
- **THEN** o Início pode oferecer um atalho com nome descritivo, como **Comprovativos de 2024** ou **Vídeos antigos**, que abre a lista filtrada
