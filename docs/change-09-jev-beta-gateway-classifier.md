# Change 09 — Cliente Jev/TypeSafe (beta), consentimento e orçamento

**Estado:** implementado; validação física `PENDING_DEVICE_VALIDATION` (dispositivo desconectado; gateway não está a correr neste ambiente).

## Objetivo
Integrar o gateway Jev/TypeSafe (backend Go) como o **único fornecedor comercial de IA** (beta, feature flag, visão experimental), com consentimento explícito do utilizador, orçamento por sessão e sem chaves de API no APK/repo. O OCR local e as regras determinísticas continuam a não ser considerados "outros LLMs".

## Implementação

### Backend Go (`backend/jev-gateway/`)
- `CreateSession` foi corrigido para devolver um **JWT assinado** (claims `sid` + `exp`), em vez de um ID de sessão bruto. O cliente autentica-se com este JWT.
- Novo endpoint `POST /v1/consent`: regista/revogar o escopo de consentimento da sessão (`none`, `ocr`, `image`). Não guarda dados pessoais.
- Novo endpoint `GET /v1/budget`: devolve o estado do orçamento da sessão (gasto, limite, restante, esgotado).
- `POST /v1/classify`:
  - Valida o JWT da sessão (apenas `sid`, sem dados pessoais).
  - Rate-limit por sessão.
  - Sem imagem nem texto OCR → classificação local por regras (fallback, não é outro LLM), sem consentimento nem orçamento.
  - Envio de imagem requer consentimento `image`; envio de texto OCR requer consentimento `ocr`. Sem consentimento → 403.
  - Orçamento por sessão (custo estimado por classificação); esgotado → 429.
  - Encaminha para a Jev/TypeSafe apenas com consentimento explícito; a chave de API nunca sai do gateway.
  - `deleteAuthorized` sempre false (regra de negócio: a Jev nunca autoriza eliminação).
- `go build ./...` e `go vet ./...` passam.

### Flutter (Dart)
- `lib/features/jev/jev_models.dart`: `JevClassifyRequest`, `JevClassifyResponse`, `JevBudget`, `JevConsentScope` (none/ocr/image).
- `lib/features/jev/jev_client.dart`: `JevClient` (createSession, grantConsent, budget, classify) sobre o gateway. Trata 403 (consentimento) e 429 (limite/orçamento).
- `lib/features/jev/jev_service.dart`: `JevService` (partilhado) — feature flag desligada por defeito, sessão JWT, consentimento, orçamento, `classifyDocument` com graceful fallback para local se o gateway falhar.
- `lib/features/ocr/classification_screen.dart`: integra a classificação comercial:
  - Switch "Classificação comercial Jev/TypeSafe (beta, opt-in)" (desligado por defeito).
  - Seletor de consentimento (nenhum / texto OCR / imagem).
  - Orçamento da sessão.
  - Botão "Classificar via Jev/TypeSafe" (só com consentimento e orçamento disponível).
  - Resultado: categoria, confiança, modelo, sensível, razões. Nota: nunca autoriza eliminação.

### Decisões
- **Jev/TypeSafe é o único fornecedor comercial de IA** (beta, feature flag, vision experimental). OCR local (ML Kit) + regras determinísticas não são "outros LLMs" e não requerem consentimento Jev.
- **Sem API keys no APK nem no repo**: a chave do Jev está apenas no backend Go; o cliente usa um JWT de sessão.
- **Nenhum envio de IA sem opt-in explícito**: a feature flag começa desligada e o consentimento é necessário por escopo (texto/imagem).
- **Orçamento por sessão** para evitar custos imprevistos; excedido bloqueia a classificação comercial (cai para local).
- **`deleteAuthorized` sempre false** em todas as respostas de classificação.

### Validação
- Backend Go: `go build ./...` e `go vet ./...` OK.
- `flutter analyze`: sem erros nem avisos (apenas infos de estilo).
- `flutter test`: 25 testes passam.
- `flutter build apk --debug`: sucesso.
- **PENDING_DEVICE_VALIDATION** (dispositivo `112111543J002747` desconectado):
  - O gateway não está a correr neste ambiente; a classificação Jev cai para o fallback local/graceful sem rede.
  - URL do gateway configurável (default `http://10.0.2.2:8080`); em dispositivo real usar IP real e HTTPS em produção.
  - Cleartext HTTP para desenvolvimento; em produção usar HTTPS.

### Checklist manual (quando o dispositivo e o gateway estiverem disponíveis)
1. Configurar `JEV_GATEWAY_BASE_URL`, `JEV_API_KEY`, `JEV_GATEWAY_JWT_SECRET` no backend e iniciar o gateway.
2. `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.
3. Ir a `/classification`, extrair texto via OCR local.
4. Ativar o switch Jev (beta) e conceder consentimento (texto OCR).
5. Tocar em "Classificar via Jev/TypeSafe" e confirmar o resultado (categoria, confiança, modelo).
6. Confirmar que, sem consentimento, a chamada ao Jev é bloqueada (403) e cai para local.
7. Confirmar que o orçamento é descontado e que, esgotado, a classificação comercial é bloqueada.
8. Confirmar que `deleteAuthorized` é false em todas as classificações.

### Limitações conhecidas
- Sem gateway a correr, a classificação comercial não é executada (fallback local silencioso).
- A URL do gateway é fixa por compilação/ambiente; não há ainda UI de configuração no ecrã.
- Cleartext HTTP só para desenvolvimento; produção requer HTTPS.
