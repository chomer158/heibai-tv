package core

import (
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

// TLS 证书链补齐：部分 CDN 节点给移动网络下发的证书链会缺中间证书，
// 浏览器的证书验证器会顺着证书里的 AIA 地址（IssuingCertificateURL）自动把中间证书拉下来补上，
// 而 Go 标准库不会主动联网补链。这里做和浏览器一样的事：链不完整时按 AIA 拉取中间证书，
// 用它重建一个信任池，交给浏览器指纹客户端重试。
const (
	tlsRepairTimeout  = 8 * time.Second
	tlsRepairMaxBytes = 1 << 20
	tlsRepairMaxCerts = 8
)

// isCertificateError 判断错误是否来自 TLS 证书验证（而不是网络超时、连接被拒等）。
func isCertificateError(err error) bool {
	if err == nil {
		return false
	}
	var verifyErr *tls.CertificateVerificationError
	if errors.As(err, &verifyErr) {
		return true
	}
	var unknownAuth x509.UnknownAuthorityError
	if errors.As(err, &unknownAuth) {
		return true
	}
	var invalid x509.CertificateInvalidError
	if errors.As(err, &invalid) {
		return true
	}
	var hostname x509.HostnameError
	if errors.As(err, &hostname) {
		return true
	}
	text := strings.ToLower(err.Error())
	return strings.Contains(text, "x509:") || strings.Contains(text, "failed to verify certificate")
}

// buildRepairedRoots 探测对端证书链，缺失时按 AIA 补齐，返回可用于重试的根证书池。
// 返回 (nil, nil) 表示证书链本身完整、无需补齐。
func buildRepairedRoots(host string, proxy string, dataDir string) (*x509.CertPool, error) {
	return buildRepairedRootsWithAddress(net.JoinHostPort(host, "443"), host, proxy, dataDir)
}

func buildRepairedRootsWithAddress(address, host, proxy, dataDir string) (*x509.CertPool, error) {
	if host == "" {
		return nil, errors.New("empty host")
	}
	if proxy != "" {
		// 探测连接暂时只走直连；走代理时保持原样，不做补链。
		return nil, nil
	}
	dialer := &net.Dialer{Timeout: tlsRepairTimeout}
	conn, err := tls.DialWithDialer(dialer, "tcp", address, &tls.Config{
		ServerName:         host,
		InsecureSkipVerify: true,
		MinVersion:         tls.VersionTLS12,
	})
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	chain := conn.ConnectionState().PeerCertificates
	if len(chain) == 0 {
		return nil, errors.New("empty certificate chain")
	}
	trusted, sysErr := x509.SystemCertPool()
	if sysErr != nil || trusted == nil {
		trusted = x509.NewCertPool()
	}
	pool, err := repairChain(chain, trusted, host)
	if err == nil {
		return pool, nil
	}
	// AIA 补不出来时，用服务端签名的兜底清单再试一次。
	if certs := loadTrustedCerts(dataDir); len(certs) > 0 {
		intermediates := x509.NewCertPool()
		for _, cert := range chain[1:] {
			intermediates.AddCert(cert)
		}
		for _, cert := range certs {
			trusted.AddCert(cert)
		}
		if _, verifyErr := chain[0].Verify(x509.VerifyOptions{
			Roots: trusted, Intermediates: intermediates, DNSName: host,
		}); verifyErr == nil {
			return trusted, nil
		}
	}
	return nil, err
}

// repairChain 用给定的信任池校验链；缺中间证书时顺着 AIA 补齐后再校验。
// 返回 nil, nil 表示原链本身就能验证通过。
func repairChain(chain []*x509.Certificate, trusted *x509.CertPool, host string) (*x509.CertPool, error) {
	if len(chain) == 0 {
		return nil, errors.New("empty certificate chain")
	}
	intermediates := x509.NewCertPool()
	for _, cert := range chain[1:] {
		intermediates.AddCert(cert)
	}
	verify := func() error {
		_, err := chain[0].Verify(x509.VerifyOptions{
			Roots:         trusted,
			Intermediates: intermediates,
			DNSName:       host,
		})
		return err
	}
	if err := verify(); err == nil {
		return nil, nil
	}

	seenURL := make(map[string]bool)
	seenRaw := make(map[string]bool, len(chain))
	for _, cert := range chain {
		seenRaw[string(cert.Raw)] = true
	}
	var extras []*x509.Certificate

	// 顺着 AIA 一层层往上拉，最多拉 tlsRepairMaxCerts 张；拉到的先放一边，不直接信任。
	for round := 0; round < tlsRepairMaxCerts; round++ {
		var urls []string
		for _, cert := range chain {
			for _, raw := range cert.IssuingCertificateURL {
				key := strings.TrimSpace(raw)
				if key != "" && !seenURL[key] {
					seenURL[key] = true
					urls = append(urls, key)
				}
			}
		}
		if len(urls) == 0 {
			break
		}
		fetched := false
		for _, target := range urls {
			cert, err := fetchCertificate(target)
			if err != nil || cert == nil || seenRaw[string(cert.Raw)] {
				continue
			}
			seenRaw[string(cert.Raw)] = true
			fetched = true
			chain = append(chain, cert) // 让下一轮能顺着它的 AIA 继续往上
			extras = append(extras, cert)
		}
		if !fetched {
			break
		}
	}

	// 只有能验证到受信根的证书才被接纳，不因为「联网拉到了」就无条件信任。
	// 迭代到没有新证书能接入为止（中间证书往往要自下而上逐层验证）。
	accepted := make(map[string]bool)
	added := true
	for added {
		added = false
		for _, cert := range extras {
			key := string(cert.Raw)
			if accepted[key] {
				continue
			}
			if _, err := cert.Verify(x509.VerifyOptions{Roots: trusted, Intermediates: intermediates}); err != nil {
				continue
			}
			intermediates.AddCert(cert)
			trusted.AddCert(cert) // 一并放进根池，供重试客户端验证对端证书
			accepted[key] = true
			added = true
		}
	}
	if err := verify(); err != nil {
		return nil, fmt.Errorf("证书链补齐失败：%w", err)
	}
	return trusted, nil
}

// fetchCertificate 从 AIA 地址拉取一张 DER 证书。
func fetchCertificate(address string) (*x509.Certificate, error) {
	// 拉证书必须直连，别走系统代理（代理会改写或卡住本机/内网请求）。
	client := &http.Client{Timeout: tlsRepairTimeout, Transport: &http.Transport{Proxy: nil}}
	response, err := client.Get(address)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("AIA 证书下载失败：%s", response.Status)
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, tlsRepairMaxBytes))
	if err != nil {
		return nil, err
	}
	cert, err := x509.ParseCertificate(raw)
	if err != nil {
		// 有些 AIA 返回的是 PEM 或带多余头的文件，尽量从 DER 包里找证书。
		if candidates, perr := x509.ParseCertificates(raw); perr == nil && len(candidates) > 0 {
			return candidates[0], nil
		}
		return nil, err
	}
	return cert, nil
}
