## ADDED Requirements

### Requirement: WhatsApp com entrada própria
O Início SHALL oferecer acesso direto à secção WhatsApp e colocá-la em primeiro lugar em **Para rever**. O tamanho indicado SHALL corresponder à média acessível medida, com indicação de acesso parcial quando aplicável.

#### Scenario: Entrar durante ou depois da análise
- **WHEN** a pessoa toca em **WhatsApp** no Início
- **THEN** abre a secção dedicada com os resultados disponíveis, mesmo que a contagem ainda seja parcial

#### Scenario: Média fora da galeria
- **WHEN** um ficheiro do WhatsApp não está no MediaStore e a sua pasta partilhada está autorizada
- **THEN** a análise inclui o ficheiro acessível e contabiliza-o uma única vez se outra fonte também o apresentar

### Requirement: Exploração por tipo e período
A secção WhatsApp SHALL destacar **Vídeos**, **Fotos** e **Documentos**, manter os áudios acessíveis numa opção secundária e agrupar média por mês quando houver data disponível.

#### Scenario: Vídeos de um mês
- **WHEN** a pessoa abre **Vídeos** e escolhe um mês
- **THEN** vê capas com tamanho, pode reproduzir cada vídeo e pode marcar itens sem iniciar a reprodução

#### Scenario: Comprovativos por ano da operação
- **WHEN** a pessoa abre os filtros em **Documentos**, escolhe **Comprovativos** e seleciona 2024
- **THEN** vê o filtro ativo e apenas os comprovativos atribuídos a esse ano pela data da operação

#### Scenario: Corrigir uma data
- **WHEN** a pessoa corrige a data da operação na pré-visualização
- **THEN** o Espaceiro guarda a correção no índice local, atualiza o grupo e aplica a regra de seis meses à nova data sem modificar o documento

#### Scenario: Seleção em lote
- **WHEN** a pessoa usa **Selecionar todos** num resultado filtrado
- **THEN** apenas os resultados do filtro ativo entram na seleção, com quantidade e tamanho visíveis antes da revisão
