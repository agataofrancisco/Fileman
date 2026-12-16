## ADDED Requirements

### Requirement: Painel e análise guardada
O Espaceiro SHALL abrir no Início com espaço livre disponível, acesso ao WhatsApp, a **Para rever** e à biblioteca e, quando existir, a última análise concluída localmente.

#### Scenario: Primeiro uso
- **WHEN** a aplicação abre pela primeira vez
- **THEN** apresenta espaço livre quando disponível e deixa escolher a fonte a analisar. Solicita autorização apenas ao usar a fonte que dela precisa

#### Scenario: Reabrir sem rede
- **GIVEN** uma análise foi guardada e o acesso continua autorizado
- **WHEN** a pessoa reabre a aplicação offline
- **THEN** encontra as contagens e listas da análise sem ter de analisar novamente

#### Scenario: Atualização interrompida
- **GIVEN** existe uma análise publicada
- **WHEN** uma nova análise falha, é cancelada ou é interrompida
- **THEN** a última versão concluída continua disponível e a interface permite tentar novamente

#### Scenario: Acesso parcial ou revogado
- **WHEN** o Android limita ou retira acesso a uma fonte
- **THEN** a interface explica a limitação, omite os itens cuja autorização foi retirada e oferece a ação pertinente

### Requirement: Biblioteca por tipo e antiguidade
A biblioteca SHALL listar todos os itens acessíveis por categoria e oferecer uma ordenação por antiguidade com a origem da data disponível.

#### Scenario: Datas conhecidas e ausentes
- **WHEN** a pessoa seleciona **Mais antigos**
- **THEN** os itens com data ficam em ordem crescente e os itens sem data ficam no fim e são identificados

#### Scenario: Acervo acima de limites históricos
- **GIVEN** uma fonte autorizada contém mais de 6.000 ficheiros
- **WHEN** a análise conclui e a biblioteca é aberta
- **THEN** a contagem e a lista incluem todos os itens acessíveis, com carregamento progressivo da lista

#### Scenario: Troca de fonte
- **WHEN** uma atualização passa a ver o mesmo ficheiro por outra fonte autorizada
- **THEN** a versão publicada apresenta apenas uma entrada quando a identidade coincide

### Requirement: Análise progressiva com navegação disponível
A análise SHALL mostrar progresso sem bloquear a navegação, disponibilizar resultados identificados à medida que chegam e guardar a última versão concluída separadamente dos resultados em curso.

#### Scenario: Navegar durante a análise
- **WHEN** a pessoa abre uma categoria durante a análise
- **THEN** pode explorar os itens encontrados, vê que o resultado ainda é parcial e pode regressar ou cancelar sem perder a versão anterior

#### Scenario: Atualização durante seleção
- **WHEN** um lote chega enquanto a pessoa seleciona ou revê ficheiros
- **THEN** a atualização preserva a posição, o filtro, a ordem da sessão e a seleção por identidade
