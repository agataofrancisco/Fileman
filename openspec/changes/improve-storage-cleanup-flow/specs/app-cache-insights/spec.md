## ADDED Requirements

### Requirement: Medição de cache autorizada
O Espaceiro SHALL distinguir a cache medida do tamanho do APK e de dados de aplicação e pedir acesso de utilização quando a pessoa optar por consultar cache de outras apps.

#### Scenario: Android devolve métrica
- **WHEN** o Android devolve uma medição autorizada para uma app visível
- **THEN** a lista mostra o valor de cache dessa app, separado de outros tamanhos

#### Scenario: Acesso indisponível
- **WHEN** a autorização é recusada, revogada ou a medição não está disponível
- **THEN** a interface mostra **Indisponível** em vez de zero ou de um valor anterior e mantém o atalho às Definições

### Requirement: Gestão de cache
O Espaceiro SHALL encaminhar a gestão de cache de terceiros para o ecrã oficial do Android e atualizar a medição disponível no regresso.

#### Scenario: Abrir gestão de cache de outra aplicação
- **WHEN** a pessoa escolhe gerir a cache de uma app
- **THEN** abre as Definições dessa app ou a alternativa de armazenamento do sistema, sem efetuar limpeza por conta própria
