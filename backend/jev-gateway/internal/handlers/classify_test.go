package handlers

import (
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"ao.libre.fileman/backend/jev-gateway/internal/auth"
	"ao.libre.fileman/backend/jev-gateway/internal/consent"
	"ao.libre.fileman/backend/jev-gateway/internal/models"
	"ao.libre.fileman/backend/jev-gateway/internal/ratelimit"
)

const (
	testJWTSecret = "unit-test-secret"
	testSessionID = "session-1"
)

// fakeProvider records every body the gateway forwards.
type fakeProvider struct {
	server *httptest.Server
	bodies [][]byte
}

func newFakeProvider(t *testing.T, status int, body string) *fakeProvider {
	t.Helper()
	p := &fakeProvider{}
	p.server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, err := io.ReadAll(r.Body)
		if err != nil {
			t.Errorf("read provider body: %v", err)
		}
		p.bodies = append(p.bodies, raw)
		if status == http.StatusTooManyRequests {
			w.Header().Set("Retry-After", "17")
		}
		w.WriteHeader(status)
		_, _ = io.WriteString(w, body)
	}))
	t.Cleanup(p.server.Close)
	return p
}

func newTestService(t *testing.T, endpoint, scope string) *GatewayService {
	t.Helper()
	t.Setenv("JEV_API_ENDPOINT", endpoint)
	t.Setenv("JEV_GATEWAY_JWT_SECRET", testJWTSecret)
	consents := consent.NewStore()
	consents.Grant(testSessionID, scope)
	return NewGatewayService(
		"unit-test-key",
		auth.NewMemoryStore(testJWTSecret),
		consents,
		ratelimit.NewTokenBucket(ratelimit.Config{RequestsPerMinute: 60, Burst: 10}),
		slog.New(slog.NewTextHandler(io.Discard, nil)),
	)
}

func classify(t *testing.T, svc *GatewayService, changes ...func(*models.ClassifyRequest)) (*httptest.ResponseRecorder, string) {
	t.Helper()
	token, err := auth.IssueJWT(testSessionID, time.Now().Add(time.Hour), []byte(testJWTSecret))
	if err != nil {
		t.Fatalf("issue token: %v", err)
	}
	req := models.ClassifyRequest{
		SessionToken: token,
		FileRef:      "content://media/external/images/media/42",
		Mime:         "image/x-private",
		SizeBytes:    987654321,
		ModifiedAt:   "2024-07-06T10:00:00Z",
		SourceKind:   "whatsapp_media",
		OCRText:      "authorised text",
	}
	for _, change := range changes {
		change(&req)
	}
	payload, err := json.Marshal(req)
	if err != nil {
		t.Fatalf("marshal request: %v", err)
	}
	rec := httptest.NewRecorder()
	svc.Classify(rec, httptest.NewRequest(http.MethodPost, "/v1/classify", strings.NewReader(string(payload))))
	return rec, token
}

func decodeForwarded(t *testing.T, raw []byte) map[string]any {
	t.Helper()
	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("decode forwarded body: %v", err)
	}
	return got
}

func TestClassifyForwardsOnlyAllowedFields(t *testing.T) {
	provider := newFakeProvider(t, http.StatusOK, `{"status":"classified","category":"receipt"}`)
	svc := newTestService(t, provider.server.URL, consent.ScopeOCR)

	rec, token := classify(t, svc)

	if rec.Code != http.StatusOK || len(provider.bodies) != 1 {
		t.Fatalf("status = %d, forwarded = %d; want 200 and 1", rec.Code, len(provider.bodies))
	}
	got := decodeForwarded(t, provider.bodies[0])
	keys := make([]string, 0, len(got))
	for k := range got {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	want := []string{"consentScope", "ocrText", "requestId", "taxonomyVersion"}
	if !reflect.DeepEqual(keys, want) {
		t.Errorf("forwarded keys = %v, want %v", keys, want)
	}
	if got["ocrText"] != "authorised text" {
		t.Errorf("ocrText = %v", got["ocrText"])
	}
	for _, private := range []string{token, "content://", "image/x-private", "987654321", "2024-07-06", "whatsapp_media"} {
		if strings.Contains(string(provider.bodies[0]), private) {
			t.Errorf("forwarded body leaks %q", private)
		}
	}
}

func TestClassifyUsesRandomRequestID(t *testing.T) {
	provider := newFakeProvider(t, http.StatusOK, `{"status":"classified"}`)
	svc := newTestService(t, provider.server.URL, consent.ScopeOCR)

	classify(t, svc)
	classify(t, svc)

	if len(provider.bodies) != 2 {
		t.Fatalf("forwarded = %d, want 2", len(provider.bodies))
	}
	first, _ := decodeForwarded(t, provider.bodies[0])["requestId"].(string)
	second, _ := decodeForwarded(t, provider.bodies[1])["requestId"].(string)
	for _, id := range []string{first, second} {
		if _, err := uuid.Parse(id); err != nil {
			t.Errorf("requestId %q is not a UUID", id)
		}
	}
	if first == second {
		t.Errorf("requestId repeated: %q", first)
	}
}

func TestClassifyForwardsGrantedScope(t *testing.T) {
	for _, scope := range []string{consent.ScopeOCR, consent.ScopeImage} {
		t.Run(scope, func(t *testing.T) {
			provider := newFakeProvider(t, http.StatusOK, `{"status":"classified"}`)
			svc := newTestService(t, provider.server.URL, scope)
			classify(t, svc)
			if len(provider.bodies) != 1 {
				t.Fatalf("forwarded = %d, want 1", len(provider.bodies))
			}
			if got := decodeForwarded(t, provider.bodies[0])["consentScope"]; got != scope {
				t.Errorf("consentScope = %v, want %q", got, scope)
			}
		})
	}
}

func TestClassifyWithoutConsentForwardsNothing(t *testing.T) {
	provider := newFakeProvider(t, http.StatusOK, `{}`)
	svc := newTestService(t, provider.server.URL, consent.ScopeNone)

	rec, _ := classify(t, svc)

	if rec.Code != http.StatusForbidden || len(provider.bodies) != 0 {
		t.Errorf("status = %d, forwarded = %d; want 403 and 0", rec.Code, len(provider.bodies))
	}
}

func TestClassifyImageNeedsImageScope(t *testing.T) {
	provider := newFakeProvider(t, http.StatusOK, `{}`)
	svc := newTestService(t, provider.server.URL, consent.ScopeOCR)

	rec, _ := classify(t, svc, func(r *models.ClassifyRequest) { r.SendImage = true })

	if rec.Code != http.StatusForbidden || len(provider.bodies) != 0 {
		t.Errorf("status = %d, forwarded = %d; want 403 and 0", rec.Code, len(provider.bodies))
	}
}

func TestClassifyMapsProviderResponse(t *testing.T) {
	confidence := 0.91
	failed := func(model string) models.ClassifyResponse {
		return models.ClassifyResponse{Status: "failed", Category: "unknown", ModelID: model}
	}
	tests := []struct {
		name   string
		status int
		body   string
		want   models.ClassifyResponse
	}{
		{
			"classified", http.StatusOK,
			`{"status":"classified","category":"receipt","subcategory":"transfer","confidence":0.91,"sensitive":true,"reasonCodes":["R1"],"modelId":"jev-1"}`,
			models.ClassifyResponse{Status: "classified", Category: "receipt", Subcategory: "transfer", Confidence: &confidence, Sensitive: true, ReasonCodes: []string{"R1"}, ModelID: "jev-1"},
		},
		{"provider error", http.StatusInternalServerError, "", failed("jev-error")},
		{"invalid json", http.StatusOK, "not json", failed("jev-parse-error")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			provider := newFakeProvider(t, tt.status, tt.body)
			rec, _ := classify(t, newTestService(t, provider.server.URL, consent.ScopeOCR))
			assertResponse(t, rec, tt.want)
		})
	}
	t.Run("unreachable", func(t *testing.T) {
		provider := newFakeProvider(t, http.StatusOK, "")
		provider.server.Close()
		rec, _ := classify(t, newTestService(t, provider.server.URL, consent.ScopeOCR))
		assertResponse(t, rec, failed("jev-unavailable"))
	})
}

func assertResponse(t *testing.T, rec *httptest.ResponseRecorder, want models.ClassifyResponse) {
	t.Helper()
	want.FileRef = "content://media/external/images/media/42"
	want.SuggestedView = "review"
	want.TaxonomyVersion = "1.0.0"
	var got models.ClassifyResponse
	if err := json.NewDecoder(rec.Body).Decode(&got); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if rec.Code != http.StatusOK || !reflect.DeepEqual(got, want) {
		t.Errorf("status %d, response = %+v, want %+v", rec.Code, got, want)
	}
}

func TestClassifyPropagatesProviderRateLimit(t *testing.T) {
	provider := newFakeProvider(t, http.StatusTooManyRequests, "")
	rec, _ := classify(t, newTestService(t, provider.server.URL, consent.ScopeOCR))
	if rec.Code != http.StatusTooManyRequests || rec.Header().Get("Retry-After") != "17" {
		t.Errorf("status = %d, Retry-After = %q; want 429 and 17", rec.Code, rec.Header().Get("Retry-After"))
	}
}
