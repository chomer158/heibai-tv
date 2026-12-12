package core

import (
	"crypto/ed25519"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// 兜底证书清单：AIA 自动补链解决不了时（拉不到、或系统根缺根），
// 用服务端下发、带签名的中间证书清单补信任池。
// 清单走签名校验，服务端换了证书只需要更新 JSON，不用重新发版。
var trustedCertListURLs = []string{
	"https://api.huajijiang.app/ds/trusted-certs",
	"https://f.huajijiang.app/ds/trusted-certs",
}

const (
	trustedCertCacheName = "trusted-certs.json"
	trustedCertMaxBytes  = 512 << 10
)

// 清单签名公钥（ed25519 PKIX DER，base64）。私钥只在服务器端。
const trustedCertPublicKeyBase64 = "MCowBQYDK2VwAyEAMX5rxPsxromnsIzr7X2XLs6iKhq1SiLjXb716Lk6lww="

type trustedCertFile struct {
	Version   int      `json:"version"`
	UpdatedAt string   `json:"updatedAt"`
	Certs     []string `json:"certs"`
	Sig       string   `json:"sig"`
}

func trustedCertSigContent(file *trustedCertFile) []byte {
	return []byte(fmt.Sprintf("%d\n%s\n%s", file.Version, file.UpdatedAt, strings.Join(file.Certs, "\n")))
}

func verifyTrustedCertFile(file *trustedCertFile) error {
	if file == nil || len(file.Certs) == 0 || file.Sig == "" {
		return errors.New("证书清单为空")
	}
	rawPub, err := base64.StdEncoding.DecodeString(trustedCertPublicKeyBase64)
	if err != nil {
		return err
	}
	key, err := x509.ParsePKIXPublicKey(rawPub)
	if err != nil {
		return err
	}
	publicKey, ok := key.(ed25519.PublicKey)
	if !ok {
		return errors.New("证书清单公钥类型不正确")
	}
	signature, err := base64.StdEncoding.DecodeString(file.Sig)
	if err != nil {
		return err
	}
	if !ed25519.Verify(publicKey, trustedCertSigContent(file), signature) {
		return errors.New("证书清单签名无效")
	}
	return nil
}

// loadTrustedCerts 读取本地缓存并验签，返回可直接补进根池的证书。
func loadTrustedCerts(dataDir string) []*x509.Certificate {
	if dataDir == "" {
		return nil
	}
	raw, err := os.ReadFile(filepath.Join(dataDir, trustedCertCacheName))
	if err != nil || len(raw) > trustedCertMaxBytes {
		return nil
	}
	var file trustedCertFile
	if json.Unmarshal(raw, &file) != nil || verifyTrustedCertFile(&file) != nil {
		return nil
	}
	result := make([]*x509.Certificate, 0, len(file.Certs))
	for _, item := range file.Certs {
		der, err := base64.StdEncoding.DecodeString(item)
		if err != nil {
			continue
		}
		if cert, err := x509.ParseCertificate(der); err == nil {
			result = append(result, cert)
		}
	}
	return result
}

// refreshTrustedCerts 拉取并验签远端清单，成功才落盘。任何失败都静默忽略。
func refreshTrustedCerts(dataDir string) {
	if dataDir == "" {
		return
	}
	client := &http.Client{Timeout: 8 * time.Second, Transport: &http.Transport{Proxy: nil}}
	var raw []byte
	for _, url := range trustedCertListURLs {
		raw = fetchTrustedCertList(client, url)
		if raw != nil {
			break
		}
	}
	if raw == nil {
		return
	}
	var file trustedCertFile
	if json.Unmarshal(raw, &file) != nil || verifyTrustedCertFile(&file) != nil {
		return
	}
	_ = os.WriteFile(filepath.Join(dataDir, trustedCertCacheName), raw, 0600)
}

// fetchTrustedCertList 拉一个地址的清单，拿不到返回 nil。
func fetchTrustedCertList(client *http.Client, url string) []byte {
	response, err := client.Get(url)
	if err != nil {
		return nil
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, trustedCertMaxBytes))
	if err != nil {
		return nil
	}
	return raw
}
