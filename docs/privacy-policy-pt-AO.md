# Política de Privacidade — LIVRE (Gestor de Armazenamento Android)

**Versão:** 1.0  
**Data:** 28 de novembro de 2026  
**Idioma:** português de Angola (pt-AO)

## 1. Quem somos

A LIVRE é uma aplicação Android-first (Flutter + Kotlin nativo) que ajuda o
utilizador a descobrir onde o armazenamento do dispositivo é consumido, encontrar
ficheiros grandes/antigos/duplicados, analisar multimédia acessível do WhatsApp
e classificar documentos com processamento local. O identificador da aplicação
é `ao.libre.fileman`.

## 2. Princípio de privacidade

A LIVRE é **privacy-first e offline-first**:

- Não cria conta de utilizador obrigatória.
- Não recolhe nem transmite dados pessoais para servidores próprios.
- Não acede a diretórios privados de outras aplicações nem a `/Android/data`.
- Não lê conversas, mensagens nem bases de dados do WhatsApp; apenas acede a
  ficheiros de média que o Android indexou via MediaStore, com permissão do
  utilizador.
- Não solicita `QUERY_ALL_PACKAGES` nem serviços de acessibilidade. O acesso de
  utilização (`PACKAGE_USAGE_STATS`) é opcional: só é usado para medir a cache de
  outras aplicações depois de o utilizador o conceder explicitamente nas
  Definições do Android. Sem essa autorização, a aplicação mostra
  **Indisponível** e não apresenta zero como se fosse uma medição.

## 3. Dados que a aplicação acede (apenas no dispositivo)

| Fonte | O que é acedido | Para quê | Sai do dispositivo? |
|-------|----------------|----------|---------------------|
| MediaStore (imagens, vídeo, áudio, documentos) | Metadados e URIs de ficheiros partilhados, com permissão do utilizador | Listar, pré-visualizar, mover para lixo | Não (exceto se o utilizador consentir explicitamente no Jev/TypeSafe — ver secção 5) |
| WhatsApp media (via MediaStore) | Imagens/vídeos/áudio/indexados do WhatsApp | Gestão de média do WhatsApp | Não (exceto consentimento explícito no Jev) |
| Cache/dados da própria LIVRE | `cacheDir`, `externalCacheDir`, `filesDir`, APK da própria app | Medir e limpar apenas a cache da LIVRE | Não |
| Aplicações instaladas | Lista de apps com lançador (via `<queries>`), tamanho do APK | Ecrã "Aplicações e cache" | Não |
| Acesso de utilização (opcional) | Estatísticas de armazenamento agregadas por app (cache/dados), após autorização nas Definições | Medir cache de outras apps com consentimento | Não |
| URI de conteúdo selecionado | Ficheiro escolhido pelo utilizador para OCR | Extrair texto localmente (ML Kit) | Não (exceto consentimento explícito no Jev) |

## 4. Classificação de documentos (OCR local)

A extração de texto (OCR) usa o **ML Kit Text Recognition** localmente no
dispositivo. O modelo do ML Kit pode ser descarregado na primeira utilização
(ligação pontual à Internet); depois funciona offline. O texto extraído **não é
enviado para qualquer servidor**, a menos que o utilizador conceda consentimento
explícito para classificação comercial via Jev/TypeSafe (ver secção 5).

## 5. Classificação comercial opcional (Jev/TypeSafe, beta)

A classificação comercial via **Jev/TypeSafe** é:

- **Opt-in:** desligada por defeito; o utilizador deve ativar explicitamente.
- **Consentimento por escopo:** o utilizador escolhe se permite enviar apenas
  texto extraído (OCR) ou também a imagem. Sem consentimento, nada é enviado.
- **Chave de API:** fica apenas no backend gateway em Go; nunca no APK nem no
  repositório. A aplicação envia apenas um JWT de sessão (sem dados pessoais).
- **Orçamento por sessão:** existe um limite de custos por sessão; quando esgotado,
  a classificação comercial é bloqueada e a aplicação recorre à classificação
  local por regras (não é outro modelo de IA).
- `deleteAuthorized` é sempre `false`: a classificação **nunca autoriza**
  eliminação de ficheiros. O utilizador decide sempre o destino dos ficheiros.

## 6. Eliminação de ficheiros

A LIVRE **não elimina ficheiros automaticamente**:

- Qualquer operação de lixo/eliminação requer confirmação do utilizador e, em
  seguida, confirmação no diálogo do sistema Android (MediaStore).
- Não existe `autoDelete` de ficheiros pessoais.
- A aplicação apenas pode limpar a **própria cache** (com confirmação do
  utilizador); nunca limpa cache nem dados de outras aplicações diretamente.
- Outras aplicações são encaminhadas para as definições oficiais do Android.

## 7. Partilha com terceiros

Não partilhamos dados pessoais com terceiros. A única exceção é o envio opcional
de texto/imagem para a Jev/TypeSafe, **apenas com consentimento explícito do
utilizador** e através do gateway Go (que detém a chave de API).

## 8. Retenção e eliminação dos seus dados

- Os dados de inventário (lista de ficheiros, pastas, operações de limpeza) são
  mantidos apenas em memória durante a sessão da aplicação e são perdidos ao
  reiniciar (não há persistência em base de dados ainda — Drift/SQLite não está
  gerado).
- Pode eliminar ficheiros através do diálogo do sistema Android a qualquer
  momento.
- Para solicitar a eliminação de quaisquer dados associados à sua conta de
  classificação Jev (se aplicável), contacte o suporte indicado na aplicação.

## 9. Segurança

- Comunicação com o gateway Jev via JWT de sessão (sem dados pessoais no payload).
- Rate limit, orçamento por sessão e trava global de custos no gateway.
- Nenhum registo de parâmetros, cabeçalhos de autorização ou corpos de
  requisição/resposta no gateway.

## 10. Alterações a esta política

Esta política pode ser atualizada. Alterações significativas serão comunicadas
dentro da aplicação.

## 11. Contacto

Para questões sobre privacidade, contacte o suporte da LIVRE através da
aplicação.

---

*Esta política está em português de Angola (pt-AO). Identificadores técnicos
mantêm-se em inglês.*
