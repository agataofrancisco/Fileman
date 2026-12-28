package models

// HealthResponse resposta do endpoint de saúde.
type HealthResponse struct {
	Status string `json:"status"`
}

// SessionResponse resposta da criação de sessão anónima.
// O campo Token é um JWT assinado (contém o sid da sessão e expiração), não um
// identificador bruto. A chave de assinatura fica apenas no gateway.
type SessionResponse struct {
	Token    string `json:"token"`
	ExpiresAt string `json:"expiresAt"`
}

// ClassifyRequest requisição do cliente para classificação (sanitizada).
type ClassifyRequest struct {
	SessionToken string `json:"sessionToken"` // JWT de sessão
	FileRef     string `json:"fileRef"`       // ID opaco local, nunca caminho real
	Mime        string `json:"mime"`
	SizeBytes   int64  `json:"sizeBytes"`
	ModifiedAt  string `json:"modifiedAt"`
	SourceKind  string `json:"sourceKind"`    // ex.: whatsapp_media
	OCRText     string `json:"ocrText,omitempty"` // apenas com consentimento
	SendImage   bool   `json:"sendImage"`      // opt-in explícito de envio de imagem
}

// BudgetResponse devolve o estado do orçamento de uma sessão.
type BudgetResponse struct {
	SessionID    string `json:"sessionId"`
	SpentCents   int    `json:"spentCents"`
	LimitCents   int    `json:"limitCents"`
	RemainingCents int  `json:"remainingCents"`
	Exceeded     bool   `json:"exceeded"`
}

// ClassifyResponse resposta normalizada devolvida ao cliente.
type ClassifyResponse struct {
	FileRef          string   `json:"fileRef"`
	Status           string   `json:"status"`            // classified | unknown | failed | pending
	Category         string   `json:"category"`
	Subcategory      string   `json:"subcategory,omitempty"`
	Confidence       *float64 `json:"confidence,omitempty"`
	Sensitive        bool     `json:"sensitive"`
	SuggestedView    string   `json:"suggestedView"`     // ex.: review
	ModelID          string   `json:"modelId"`
	TaxonomyVersion  string   `json:"taxonomyVersion"`
	ReasonCodes      []string `json:"reasonCodes,omitempty"`
	DeleteAuthorized bool     `json:"deleteAuthorized"`  // sempre false
}

// JevClassifyRequest envio para a API TypeSafe/Jev (preenchido pelo gateway).
// É a lista de campos autorizados a sair: nada do pedido do cliente segue para o
// fornecedor sem estar aqui.
type JevClassifyRequest struct {
	RequestID    string `json:"requestId"`
	Taxonomy     string `json:"taxonomyVersion"`
	ConsentScope string `json:"consentScope"`
	OCRText      string `json:"ocrText,omitempty"` // apenas com consentimento
}

// JevClassifyResponse resposta bruta da TypeSafe/Jev (mapeada pelo gateway).
type JevClassifyResponse struct {
	Status      string   `json:"status"`
	Category    string   `json:"category"`
	Subcategory string   `json:"subcategory,omitempty"`
	Confidence  *float64 `json:"confidence,omitempty"`
	Sensitive   bool     `json:"sensitive"`
	ReasonCodes []string `json:"reasonCodes,omitempty"`
	ModelID     string   `json:"modelId"`
}
