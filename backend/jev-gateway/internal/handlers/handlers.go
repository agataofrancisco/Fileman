package handlers

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"

	"ao.libre.fileman/backend/jev-gateway/internal/auth"
	"ao.libre.fileman/backend/jev-gateway/internal/consent"
	"ao.libre.fileman/backend/jev-gateway/internal/models"
	"ao.libre.fileman/backend/jev-gateway/internal/ratelimit"
)

var errMissingToken = errors.New("token de sessão em falta")

// GatewayService orquestra sessões, consentimento, orçamento, rate-limit e
// encaminhamento para Jev/TypeSafe.
type GatewayService struct {
	jevAPIKey        string
	store            auth.Store
	consentStore     *consent.Store
	limiter          *ratelimit.TokenBucket
	logger           *slog.Logger
	httpClient       *http.Client
	jevEndpoint      string
	jwtSecret        []byte
	budgetMu         sync.Mutex
	spentCents       map[string]int
	budgetLimitCents int
	classifyCostCents int
}

// NewGatewayService cria uma instância do serviço gateway.
func NewGatewayService(jevAPIKey string, store auth.Store, consentStore *consent.Store, limiter *ratelimit.TokenBucket, logger *slog.Logger) *GatewayService {
	return &GatewayService{
		jevAPIKey:        jevAPIKey,
		store:            store,
		consentStore:     consentStore,
		limiter:          limiter,
		logger:           logger,
		httpClient:       &http.Client{Timeout: 30 * time.Second},
		jevEndpoint:      getEnv("JEV_API_ENDPOINT", "https://api.typesafe.ai/v1/classify"),
		jwtSecret:        []byte(getEnv("JEV_GATEWAY_JWT_SECRET", "")),
		spentCents:       make(map[string]int),
		budgetLimitCents: getEnvInt("JEV_BUDGET_LIMIT_CENTS", 200),
		classifyCostCents: getEnvInt("JEV_CLASSIFY_COST_CENTS", 5),
	}
}

// CreateSession cria uma sessão anónima e devolve um JWT assinado (sid + exp).
func (s *GatewayService) CreateSession(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "método não permitido", http.StatusMethodNotAllowed)
		return
	}
	session, err := s.store.CreateSession(24 * time.Hour)
	if err != nil {
		s.logger.Error("falha ao criar sessão", "err", err)
		http.Error(w, "erro interno", http.StatusInternalServerError)
		return
	}
	token, err := auth.IssueJWT(session.ID, session.ExpiresAt, s.jwtSecret)
	if err != nil {
		s.logger.Error("falha ao assinar JWT", "err", err)
		http.Error(w, "erro interno", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusCreated)
	_ = json.NewEncoder(w).Encode(models.SessionResponse{
		Token:     token,
		ExpiresAt: session.ExpiresAt.UTC().Format(time.RFC3339),
	})
}

// Consent regista ou revoga o consentimento da sessão para envio ao Jev.
// Corpo: { "sessionToken": "<JWT>", "scope": "none|ocr|image" }.
func (s *GatewayService) Consent(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "método não permitido", http.StatusMethodNotAllowed)
		return
	}
	sessionID, err := s.sessionIDFromRequest(r)
	if err != nil {
		http.Error(w, errMissingToken.Error(), http.StatusUnauthorized)
		return
	}
	body, err := io.ReadAll(r.Body)
	if err != nil {
		http.Error(w, "corpo inválido", http.StatusBadRequest)
		return
	}
	defer r.Body.Close()
	var payload struct {
		Scope string `json:"scope"`
	}
	if err := json.Unmarshal(body, &payload); err != nil {
		http.Error(w, "payload inválido", http.StatusBadRequest)
		return
	}
	s.consentStore.Grant(sessionID, payload.Scope)
	writeJSON(w, http.StatusOK, map[string]string{
		"sessionId": sessionID,
		"scope":     s.consentStore.Scope(sessionID),
		"granted":   "true",
	})
}

// Budget devolve o estado do orçamento da sessão.
// Requer Authorization: Bearer <JWT> ou query ?sessionToken=<JWT>.
func (s *GatewayService) Budget(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "método não permitido", http.StatusMethodNotAllowed)
		return
	}
	sessionID, err := s.sessionIDFromRequest(r)
	if err != nil {
		http.Error(w, errMissingToken.Error(), http.StatusUnauthorized)
		return
	}
	s.budgetMu.Lock()
	spent := s.spentCents[sessionID]
	s.budgetMu.Unlock()
	remaining := s.budgetLimitCents - spent
	if remaining < 0 {
		remaining = 0
	}
	writeJSON(w, http.StatusOK, models.BudgetResponse{
		SessionID:       sessionID,
		SpentCents:      spent,
		LimitCents:      s.budgetLimitCents,
		RemainingCents:  remaining,
		Exceeded:        spent >= s.budgetLimitCents,
	})
}

// Classify recebe requisição de classificação do cliente, valida sessão,
// consentimento, rate-limit e orçamento e encaminha (ou não) para a Jev/TypeSafe.
func (s *GatewayService) Classify(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "método não permitido", http.StatusMethodNotAllowed)
		return
	}

	body, err := io.ReadAll(r.Body)
	if err != nil {
		http.Error(w, "corpo inválido", http.StatusBadRequest)
		return
	}
	defer r.Body.Close()

	var req models.ClassifyRequest
	if err := json.Unmarshal(body, &req); err != nil {
		http.Error(w, "payload inválido", http.StatusBadRequest)
		return
	}

	sessionID, err := auth.ValidateJWT(req.SessionToken, s.jwtSecret)
	if err != nil {
		http.Error(w, "sessão inválida", http.StatusUnauthorized)
		return
	}

	// Rate limit por sessão.
	if !s.limiter.Allow(sessionID) {
		w.Header().Set("Retry-After", "60")
		http.Error(w, "limite de requisições excedido", http.StatusTooManyRequests)
		return

	}

	// Sem imagem nem texto OCR autorizado => classificação local (regras, não outro LLM).
	// Não requer consentimento nem consome orçamento.
	if !req.SendImage && req.OCRText == "" {
		writeJSON(w, http.StatusOK, models.ClassifyResponse{
			FileRef:          req.FileRef,
			Status:           "unknown",
			Category:         "unknown",
			Sensitive:        false,
			SuggestedView:    "review",
			ModelID:          "local-fallback-rules",
			TaxonomyVersion:  "1.0.0",
			DeleteAuthorized: false,
		})
		return
	}

	// Consentimento explícito necessário para enviar ao fornecedor comercial.
	// O escopo é lido uma só vez: o verificado é o declarado ao fornecedor.
	scope := s.consentStore.Scope(sessionID)
	if req.SendImage && !consent.Covers(scope, consent.ScopeImage) {
		http.Error(w, "consentimento necessario para enviar imagem", http.StatusForbidden)
		return
	}
	if req.OCRText != "" && !consent.Covers(scope, consent.ScopeOCR) {
		http.Error(w, "consentimento necessario para enviar texto OCR", http.StatusForbidden)
		return
	}

	// Orçamento por sessão.
	s.budgetMu.Lock()
	spent := s.spentCents[sessionID]
	if spent+s.classifyCostCents > s.budgetLimitCents {
		s.budgetMu.Unlock()
		http.Error(w, "orcamento da sessao esgotado", http.StatusTooManyRequests)
		return
	}
	s.budgetMu.Unlock()

	// Encaminhar para Jev/TypeSafe apenas com consentimento explícito.
	// A chave da API nunca sai deste gateway.
	jeVReq := models.JevClassifyRequest{
		RequestID:    uuid.NewString(),
		Taxonomy:     "1.0.0",
		ConsentScope: scope,
		OCRText:      req.OCRText,
	}

	jeVBody, err := json.Marshal(jeVReq)
	if err != nil {
		s.logger.Error("falha ao montar requisicao Jev", "err", err)
		http.Error(w, "erro interno", http.StatusInternalServerError)
		return
	}

	httpReq, err := http.NewRequest(http.MethodPost, s.jevEndpoint, bytes.NewReader(jeVBody))
	if err != nil {
		s.logger.Error("falha ao montar requisicao HTTP", "err", err)
		http.Error(w, "erro interno", http.StatusInternalServerError)
		return
	}
	httpReq.Header.Set("Content-Type", "application/json")
	httpReq.Header.Set("Authorization", "Bearer "+s.jevAPIKey)
	if req.SendImage {
		httpReq.Header.Set("TypeSafe-Danger-Zone-Images", "true")
	}

	resp, err := s.httpClient.Do(httpReq)
	if err != nil {
		// Falha de IA nao bloqueia o cliente; devolve unknown localmente
		s.logger.Error("fornecedor Jev indisponível", "err", err)
		writeJSON(w, http.StatusOK, models.ClassifyResponse{
			FileRef:          req.FileRef,
			Status:           "failed",
			Category:         "unknown",
			Sensitive:        false,
			SuggestedView:    "review",
			ModelID:          "jev-unavailable",
			TaxonomyVersion:  "1.0.0",
			DeleteAuthorized: false,
		})
		return
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusTooManyRequests {
		w.Header().Set("Retry-After", resp.Header.Get("Retry-After"))
		http.Error(w, "limite do fornecedor excedido", http.StatusTooManyRequests)
		return
	}
	if resp.StatusCode != http.StatusOK {
		s.logger.Error("resposta nao-OK do Jev", "status", resp.StatusCode)
		writeJSON(w, http.StatusOK, models.ClassifyResponse{
			FileRef:          req.FileRef,
			Status:           "failed",
			Category:         "unknown",
			Sensitive:        false,
			SuggestedView:    "review",
			ModelID:          "jev-error",
			TaxonomyVersion:  "1.0.0",
			DeleteAuthorized: false,
		})
		return
	}

	var jevResp models.JevClassifyResponse
	if err := json.NewDecoder(resp.Body).Decode(&jevResp); err != nil {
		s.logger.Error("falha ao decodificar resposta Jev", "err", err)
		writeJSON(w, http.StatusOK, models.ClassifyResponse{
			FileRef:          req.FileRef,
			Status:           "failed",
			Category:         "unknown",
			Sensitive:        false,
			SuggestedView:    "review",
			ModelID:          "jev-parse-error",
			TaxonomyVersion:  "1.0.0",
			DeleteAuthorized: false,
		})
		return
	}

	// Consome orçamento apenas em chamada bem-sucedida ao fornecedor.
	s.budgetMu.Lock()
	s.spentCents[sessionID] = spent + s.classifyCostCents
	s.budgetMu.Unlock()

	writeJSON(w, http.StatusOK, models.ClassifyResponse{
		FileRef:          req.FileRef,
		Status:           jevResp.Status,
		Category:         jevResp.Category,
		Subcategory:      jevResp.Subcategory,
		Confidence:       jevResp.Confidence,
		Sensitive:        jevResp.Sensitive,
		SuggestedView:    "review",
		ModelID:          jevResp.ModelID,
		TaxonomyVersion:  "1.0.0",
		ReasonCodes:      jevResp.ReasonCodes,
		DeleteAuthorized: false, // regra de negócio: Jev nunca autoriza eliminação
	})
}

func (s *GatewayService) sessionIDFromRequest(r *http.Request) (string, error) {
	token := ""
	if authHeader := r.Header.Get("Authorization"); authHeader != "" {
		parts := strings.SplitN(authHeader, " ", 2)
		if len(parts) == 2 && strings.EqualFold(parts[0], "Bearer") {
			token = parts[1]
		}
	}
	if token == "" {
		token = r.URL.Query().Get("sessionToken")
	}
	if token == "" {
		return "", errMissingToken
	}
	return auth.ValidateJWT(token, s.jwtSecret)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func getEnvInt(key string, fallback int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return fallback
}
