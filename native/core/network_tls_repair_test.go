package core

import (
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"math/big"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func makeTestCert(t *testing.T, cn string, isCA bool, parent *x509.Certificate, parentKey *rsa.PrivateKey, aiaURL string) (*x509.Certificate, *rsa.PrivateKey) {
	t.Helper()
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	serial, err := rand.Int(rand.Reader, big.NewInt(1<<62))
	if err != nil {
		t.Fatal(err)
	}
	tpl := &x509.Certificate{
		SerialNumber:          serial,
		Subject:               pkix.Name{CommonName: cn},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(24 * time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		BasicConstraintsValid: true,
		IsCA:                  isCA,
	}
	if !isCA {
		tpl.DNSNames = []string{"test.local"}
	}
	if aiaURL != "" {
		tpl.IssuingCertificateURL = []string{aiaURL}
	}
	parentCert, signer := tpl, key
	if parent != nil {
		parentCert, signer = parent, parentKey
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, parentCert, &key.PublicKey, signer)
	if err != nil {
		t.Fatal(err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	return cert, key
}

// 链里只有叶子证书时，应能顺着 AIA 拉回中间证书并让叶子通过验证。
func TestRepairChainFetchesMissingIntermediate(t *testing.T) {
	root, rootKey := makeTestCert(t, "Test Root", true, nil, nil, "")
	var intermediateDER []byte
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(intermediateDER)
	}))
	defer server.Close()

	intermediate, interKey := makeTestCert(t, "Test Intermediate", true, root, rootKey, "")
	intermediateDER = intermediate.Raw
	leaf, _ := makeTestCert(t, "test.local", false, intermediate, interKey, server.URL+"/inter.der")

	trusted := x509.NewCertPool()
	trusted.AddCert(root)

	pool, err := repairChain([]*x509.Certificate{leaf}, trusted, "test.local")
	if err != nil {
		t.Fatalf("repairChain failed: %v", err)
	}
	if pool == nil {
		t.Fatal("expected a repaired pool")
	}
	if _, err := leaf.Verify(x509.VerifyOptions{Roots: pool, DNSName: "test.local"}); err != nil {
		t.Fatalf("leaf not verifiable after repair: %v", err)
	}
}

// 完整链时不应做任何补链动作。
func TestRepairChainSkipsWhenComplete(t *testing.T) {
	root, rootKey := makeTestCert(t, "Test Root", true, nil, nil, "")
	intermediate, interKey := makeTestCert(t, "Test Intermediate", true, root, rootKey, "")
	leaf, _ := makeTestCert(t, "test.local", false, intermediate, interKey, "")

	trusted := x509.NewCertPool()
	trusted.AddCert(root)
	pool, err := repairChain([]*x509.Certificate{leaf, intermediate}, trusted, "test.local")
	if err != nil {
		t.Fatalf("repairChain failed: %v", err)
	}
	if pool != nil {
		t.Fatal("expected no repair for a complete chain")
	}
}

// AIA 指向的中间证书如果接不到受信根，必须拒绝，不能因为「联网拉到了」就信任。
func TestRepairChainRejectsUnrelatedIssuer(t *testing.T) {
	trustedRoot, _ := makeTestCert(t, "Trusted Root", true, nil, nil, "")
	otherRoot, otherKey := makeTestCert(t, "Other Root", true, nil, nil, "")
	rogueIntermediate, rogueKey := makeTestCert(t, "Rogue Intermediate", true, otherRoot, otherKey, "")

	var rogueDER []byte
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(rogueDER)
	}))
	defer server.Close()
	rogueDER = rogueIntermediate.Raw
	leaf, _ := makeTestCert(t, "test.local", false, rogueIntermediate, rogueKey, server.URL+"/rogue.der")

	trusted := x509.NewCertPool()
	trusted.AddCert(trustedRoot)
	pool, err := repairChain([]*x509.Certificate{leaf}, trusted, "test.local")
	if err == nil && pool != nil {
		if _, verr := leaf.Verify(x509.VerifyOptions{Roots: pool, DNSName: "test.local"}); verr == nil {
			t.Fatal("rogue chain was accepted, trust must not be widened")
		}
	}
	if err == nil && pool == nil {
		t.Fatal("unexpected: chain reported complete")
	}
}
