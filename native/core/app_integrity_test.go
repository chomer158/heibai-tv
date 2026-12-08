package core

import (
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"
)

func testLengthPrefixed(value []byte) []byte {
	out := make([]byte, 4, 4+len(value))
	binary.LittleEndian.PutUint32(out, uint32(len(value)))
	return append(out, value...)
}

func testUint64(value uint64) []byte {
	out := make([]byte, 8)
	binary.LittleEndian.PutUint64(out, value)
	return out
}

// buildSyntheticAPK 拼一个只带签名块的最小文件，用来验证解析逻辑。
func buildSyntheticAPK(t *testing.T, cert []byte, magic string, includeSignatureBlock bool) string {
	t.Helper()
	// 前面垫一段字节，让文件大小超过最小长度检查（真实 APK 远大于此）。
	file := make([]byte, 2048)
	if includeSignatureBlock {
		certificates := testLengthPrefixed(cert)
		signedData := append(testLengthPrefixed([]byte{}), testLengthPrefixed(certificates)...)
		signedData = append(signedData, testLengthPrefixed([]byte{})...)
		signer := testLengthPrefixed(signedData)
		signer = append(signer, testLengthPrefixed([]byte{})...)
		signer = append(signer, testLengthPrefixed([]byte{})...)
		signers := testLengthPrefixed(signer)
		// value 是「签名者序列」：外层 lp 包整个序列，内层 lp 包单个签名者。
		value := testLengthPrefixed(signers)

		pairs := make([]byte, 0, 12+len(value))
		pairs = append(pairs, testUint64(uint64(4+len(value)))...)
		id := make([]byte, 4)
		binary.LittleEndian.PutUint32(id, apkSignatureSchemeV2ID)
		pairs = append(pairs, id...)
		pairs = append(pairs, value...)

		size := uint64(len(pairs) + 24)
		block := testUint64(size)
		block = append(block, pairs...)
		block = append(block, testUint64(size)...)
		block = append(block, []byte("APK Sig Block 42")...)
		file = append(file, block...)
	}
	// 中央目录为空，EOCD 紧跟在签名块后面。
	eocd := make([]byte, 22)
	binary.LittleEndian.PutUint32(eocd, apkEndOfCentralDirSignature)
	binary.LittleEndian.PutUint32(eocd[16:], uint32(len(file)))
	file = append(file, eocd...)
	path := filepath.Join(t.TempDir(), "synthetic.apk")
	if err := os.WriteFile(path, file, 0o600); err != nil {
		t.Fatalf("写入测试文件失败：%v", err)
	}
	return path
}

func TestApkCertificateSHA256(t *testing.T) {
	cert := []byte("test-certificate-der-bytes")
	path := buildSyntheticAPK(t, cert, "APK Sig Block 42", true)
	sum := sha256.Sum256(cert)
	want := hex.EncodeToString(sum[:])
	got, err := apkCertificateSHA256(path)
	if err != nil {
		t.Fatalf("解析失败：%v", err)
	}
	if got != want {
		t.Fatalf("证书指纹不一致：got %s want %s", got, want)
	}
}

func TestApkCertificateWithoutSignatureBlock(t *testing.T) {
	path := buildSyntheticAPK(t, []byte("x"), "APK Sig Block 42", false)
	if _, err := apkCertificateSHA256(path); err == nil {
		t.Fatal("没有签名块时应当报错")
	}
}

func TestNativeIntegrityExempt(t *testing.T) {
	if !nativeIntegrityExempt("initialize") || !nativeIntegrityExempt("integrity") {
		t.Fatal("初始化与自检本身必须放行")
	}
	if nativeIntegrityExempt("catalog") || nativeIntegrityExempt("resolve") {
		t.Fatal("业务请求不能绕过校验")
	}
}
