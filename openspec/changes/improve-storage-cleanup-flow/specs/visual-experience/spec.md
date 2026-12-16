## ADDED Requirements

### Requirement: Identidade visual do Espaceiro
O percurso principal SHALL usar fundo branco quente, texto preto, laranja para identidade e seleção, tipografia de grande escala, espaçamento generoso e listas com separadores simples. As miniaturas dos ficheiros SHALL ocupar o foco visual nas listas de média.

#### Scenario: Início e categorias
- **WHEN** a pessoa abre o Início ou uma categoria
- **THEN** o valor de espaço livre domina o Início e as fotografias e capas dominam as grelhas, sem gradientes, ilustrações genéricas ou cartões decorativos

#### Scenario: Acessibilidade da seleção
- **WHEN** a pessoa usa TalkBack, texto ampliado ou não distingue o laranja
- **THEN** cada item selecionado continua identificável por marca explícita e estado anunciado, e as ações principais continuam acessíveis

### Requirement: Filtros por necessidade
A interface SHALL manter as ações principais visíveis e apresentar filtros avançados num painel contextual apenas quando solicitado.

#### Scenario: Abrir e limpar filtros
- **WHEN** a pessoa abre, aplica e depois limpa os filtros de uma categoria
- **THEN** a lista mostra os filtros ativos e permite voltar ao conjunto completo sem sair da categoria
