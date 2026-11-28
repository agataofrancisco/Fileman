# LIVRE — Gestor Inteligente de Armazenamento Android

App Android-first em Flutter + Kotlin nativo que ajuda o utilizador a descobrir onde o armazenamento é consumido, encontrar ficheiros grandes/antigos/duplicados, analisar multimédia acessível do WhatsApp e classificar documentos com processamento local + classificação Jev/TypeSafe opcional (beta).

> **O utilizador decide o destino dos seus ficheiros pessoais.** Jev classifica, nunca executa eliminação. Sem `autoDelete` de dados pessoais.

## Idioma
UI e documentação em português de Angola (pt-AO). Identificadores técnicos em inglês.

## Stack
- Flutter/Dart (Material 3, Riverpod, go_router, Drift/SQLite)
- Kotlin nativo Android (MediaStore, SAF, StorageStatsManager, StorageManager, DocumentsContract)
- **Go** backend gateway (Jev/TypeSafe autenticado, rate-limit, quotas, consentimento)
- ML Kit Text Recognition (OCR local)

## Estado
Implementação incremental concluída. Concluídos: change 00 (fundação/OpenSpec),
01 (PoC Android validada em dispositivo), 02 (permissões + índice), 03
(dashboard + explorer), 04 (duplicados + ficheiros grandes), 05 (gestor de
média do WhatsApp), 06 (aplicações e cache, com limpeza apenas da cache da
própria LIVRE), 07 (fila de revisão, histórico e relatório de limpeza),
08 (OCR local e taxonomia de documentos), 09 (cliente Jev/TypeSafe beta,
consentimento e orçamento) e 10 (hardening/Play). Ver `docs/` e `openspec/`.

> Validação física dos changes 05 a 10 marcada `PENDING_DEVICE_VALIDATION`
> enquanto o dispositivo de teste estiver desconectado.

## Licença
Privado — uso interno.
