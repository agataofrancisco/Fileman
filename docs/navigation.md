# Navegação — Espaceiro (LIVRE)

## Fluxo principal
Início → Análise → Para rever → Biblioteca → Revisão contextual → Confirmação do sistema → Relatório

O Início abre com o espaço livre, o acesso ao WhatsApp, **Para rever** e **Todos os
ficheiros**. A última análise concluída é mostrada mesmo offline; a análise em
curso apresenta progresso sem bloquear a navegação.

## Vias laterais
- WhatsApp (tipos, meses, comprovativos por ano e correção local da data)
- Ficheiros grandes
- Aplicações e cache
- Classificação inteligente (Jev beta, opt-in)
- Definições/Privacidade

## Rotas go_router
| Rota | Ecrã |
|------|------|
| `/` e `/dashboard` | Início (`HomeScreen`; `/dashboard` é alias legado) |
| `/onboarding` | Boas-vindas (placeholder) |
| `/permissions` | Centro de permissões |
| `/scan` | Análise (progresso por fase) |
| `/results` | Início (compatibilidade) |
| `/library` | Biblioteca com categorias, filtros e ordenação |
| `/review/context` | Revisão contextual (item atual, deslize, desfazer) |
| `/review` | Fila de revisão legada |
| `/cleanup-report` | Relatório pós-operação |
| `/whatsapp` | Hub WhatsApp agrupado por mês |
| `/whatsapp/folders` | Gestor de pastas WhatsApp (legado) |
| `/whatsapp/review-images` | Revisão visual de imagens WhatsApp |
| `/large-files` e `/results/largeFiles` | Ficheiros grandes |
| `/duplicates` | Grupos de duplicados |
| `/results/:category` | Explorador por categoria (legado) |
| `/apps` | Aplicações e cache |
| `/classification` | OCR local e classificação (aceita `uri`/`fileId`) |
| `/settings` | Definições (placeholder) |

## Estados por ecrã
Todos os ecrãs de dados devem renderizar: `initial`, `loading`, `partial`,
`success`, `empty`, `permission_denied`, `permission_limited`, `offline`, `error`,
`retrying`, `cancelled`, `unsupported`.
