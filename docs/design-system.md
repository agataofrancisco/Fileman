# Design System — Espaceiro (LIVRE)

Identidade provisória: **Espaceiro**. Sistema visual claro e quente: fundo branco
quente, texto preto, laranja reservado à identidade e à seleção. Sem gradientes,
ilustrações genéricas ou cartões decorativos. O tema da aplicação é sempre claro
(`ThemeMode.light`).

## Tokens de cor (pt-AO microcopy, sem promessas enganosas)

| Token | Uso | Cor | Contraste |
|-------|-----|-----|-----------|
| `background` | Fundo ecrãs | Branco quente `#F7F3EC` | — |
| `surface` | Cartões e barras | `#FFFDF9` | ≥ 4.5:1 vs texto |
| `surface_muted` | Poços, chips, estados | `#EFE8DE` | — |
| `text_primary` | Texto principal | `#14110E` | ≥ 12:1 vs fundo |
| `text_secondary` | Texto secundário | `#6B6258` | ≥ 4.5:1 |
| `text_muted` | Legendas, cobertura | `#988F84` | ≥ 3:1 |
| `orange` | Identidade e seleção | `#F26B21` | Elementos grandes/ícones |
| `orange_soft` | Fundo de seleção | `#FFE7D8` | Texto escuro por cima |
| `border` | Divisórias | `#E4DCD0` | — |
| `success` | Confirmação, recuperável | `#2E7D4F` | ≥ 4.5:1 |
| `warning` | Avisos, cache | `#B26A00` | ≥ 4.5:1 |
| `error` | Apenas operações destrutivas | `#B3261E` | ≥ 4.5:1 |

O laranja nunca é o único sinal de seleção: cada item selecionado mostra também
uma marca explícita (visto) e um estado anunciado ao leitor de ecrã.

## Tipografia
- Tipografia de grande escala; texto escalado (font scale) respeitado.
- Espaço livre no Início: `displayLarge` (~56sp, peso 800).
- Títulos de secção: `headlineMedium` / `headlineLarge`.
- Labels de cartão: `titleLarge` ou `titleMedium`.
- Microcopy de estados: `bodyMedium` / `bodySmall`.

## Espaçamento, radius, elevação
- Espaçamento base: grelha de 8 (4, 8, 12, 16, 20, 24, 32, 48).
- Radius: 12–14 para cartões pequenos, 18–20 para entradas e folhas.
- Elevação: 0; a hierarquia vem do contraste, dos separadores e da tipografia.

## Estados obrigatórios em ecrãs de dados
`initial`, `loading`, `partial`, `success`, `empty`, `permission_denied`,
`permission_limited`, `offline`, `error`, `retrying`, `cancelled`,
`unsupported` (capacidade não disponível).

## Componentes reutilizáveis
- `StorageUsageCard` — total/utilizado/disponível por volume, barra proporcional.
- `CategoryTile` — categoria, contagem, bytes, ícone, navegação.
- `FileListTile` — miniatura, nome, tamanho, data, fonte, estado de proteção.
- `FileThumbnail` — miniatura via URI, cache LRU, sem BLOB na base.
- `RiskLabel` — etiqueta de sensibilidade/proteção (semântica, leitor de ecrã).
- `SelectionToolbar` — marcar/desmarcar, conservar/proteger, pré-visualizar, ação destrutiva.
- `AiConsentDialog` — consentimento Jev, opt-in, exemplo do que é enviado.
- `PermissionExplainer` — explicação just-in-time, revogação, modo limitado.
- `ProgressIndicator` — progresso real por fase, sem precisão global fingida.
- `EmptyState` — vazio, sem análise, sem dados da fonte.
- `CleanupSummary` — quantidade, tamanhos, proteção, método, recuperabilidade.
- `StatusBanner` — offline, permissão parcial, erro, Jev indisponível.
- `AppStorageCard` — app, ícone, consumo observado, fonte dos dados, botão de ação.

## Acessibilidade
- Labels semânticos em todos os elementos interativos.
- Área táctil mínima 48×48 dp.
- Contraste WCAG AA mínimo.
- Suporte a leitor de ecrã (TalkBack).
- Texto escalado (font scale).
- Seleção identificável sem depender apenas da cor.
- Modo offline e permissão parcial comunicados de forma clara.

## Microcopy PT-AO
Não usar promessas enganosas como «todos os ficheiros» ou «cache privada
eliminada». Usar «ficheiros a que tenho acesso», «cache reportada», «espaço
observado». Quando uma métrica não está disponível, mostrar **Indisponível**, nunca
zero.

## Navegação (mapeamento)
`Início -> Análise -> Para rever -> Biblioteca -> Revisão contextual -> Confirmação
do sistema -> Relatório`.
Vias laterais: `WhatsApp`, `Ficheiros grandes`, `Aplicações e cache`,
`Classificação inteligente`, `Definições/Privacidade`.
