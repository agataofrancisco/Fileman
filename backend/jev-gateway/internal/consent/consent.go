package consent

import (
	"sync"
)

// Escopo de consentimento para envio ao fornecedor comercial (Jev/TypeSafe).
// "none" = sem envio; "ocr" = apenas texto extraído localmente; "image" = imagem
// (implica também envio de metadados/texto quando aplicável).
const (
	ScopeNone  = "none"
	ScopeOCR   = "ocr"
	ScopeImage = "image"
)

// scopeOrder define a hierarquia: um escopo maior inclui os menores.
var scopeOrder = map[string]int{
	ScopeNone:  0,
	ScopeOCR:   1,
	ScopeImage: 2,
}

// Store regista o escopo de consentimento por sessão (memória; substituir por
// Redis/DynamoDB em produção). Não guarda dados pessoais.
type Store struct {
	mu     sync.RWMutex
	scopes map[string]string
}

func NewStore() *Store {
	return &Store{scopes: make(map[string]string)}
}

func (s *Store) Grant(sessionID, scope string) {
	if _, ok := scopeOrder[scope]; !ok {
		scope = ScopeNone
	}
	s.mu.Lock()
	s.scopes[sessionID] = scope
	s.mu.Unlock()
}

func (s *Store) Revoke(sessionID string) {
	s.mu.Lock()
	delete(s.scopes, sessionID)
	s.mu.Unlock()
}

// Scope devolve o escopo concedido para a sessão (padrão "none").
func (s *Store) Scope(sessionID string) string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if scope, ok := s.scopes[sessionID]; ok {
		return scope
	}
	return ScopeNone
}

// Covers indica se o escopo concedido cobre o escopo exigido.
func Covers(granted, required string) bool {
	return scopeOrder[granted] >= scopeOrder[required]
}
