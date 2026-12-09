package core

import (
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"os"
	"runtime"
	"strings"
)

// nativeExpectedCert 是发布证书的 SHA-256（小写、无冒号），由构建脚本通过
// -ldflags -X duanjuapp/native/core.nativeExpectedCert=... 写进来。
// 为空表示本地构建，不做安装包校验。
var nativeExpectedCert = ""

var errPackageUntrusted = errors.New("安装包校验未通过，请从官方渠道重新下载安装")

var errPackageNoSignature = errors.New("安装包缺少签名块")

const (
	apkEndOfCentralDirSignature = 0x06054b50
	apkSigningBlockMagic        = "APK Sig Block 42"
	apkSignatureSchemeV2ID      = 0x7109871a
	apkSignatureSchemeV3ID      = 0xf05368c0
)

// nativeIntegrityExempt 是校验失败也允许通过的请求：初始化、自检本身、
// 写诊断日志、取消读请求。其余一律拦下。
func nativeIntegrityExempt(action string) bool {
	switch action {
	case "initialize", "integrity", "recordVideoDiagnostic", "cancelRead":
		return true
	}
	return false
}

// ensureIntegrity 在每次请求前调用，校验不过就不让核心干活。
func (engine *nativeEngine) ensureIntegrity() error {
	engine.integrityOnce.Do(func() {
		engine.integrityErr = engine.checkPackageIntegrity()
	})
	return engine.integrityErr
}

// checkPackageIntegrity 只对 Android 发布包生效：找到自己安装的 APK，
// 读出签名块里的证书，和构建时写入的证书指纹比对。
func (engine *nativeEngine) checkPackageIntegrity() error {
	if nativeExpectedCert == "" || runtime.GOOS != "android" {
		return nil
	}
	path := engine.apkPath
	if path == "" {
		path = packageAPKPath()
	}
	if path == "" {
		// 映射里找不到安装包时放行：宁可少拦一次，也不能让正常用户打不开。
		return nil
	}
	cert, err := apkCertificateSHA256(path)
	if err != nil {
		return errPackageUntrusted
	}
	engine.integrityCert = cert
	if !strings.EqualFold(cert, nativeExpectedCert) {
		return errPackageUntrusted
	}
	return nil
}

// packageAPKPath 从 /proc/self/maps 里找当前进程映射的安装包路径。
func packageAPKPath() string {
	data, err := os.ReadFile("/proc/self/maps")
	if err != nil {
		return ""
	}
	fallback := ""
	for _, line := range strings.Split(string(data), "\n") {
		index := strings.Index(line, "/")
		if index < 0 {
			continue
		}
		path := strings.TrimSpace(line[index:])
		if cut := strings.Index(path, " (deleted)"); cut >= 0 {
			path = path[:cut]
		}
		if !strings.HasSuffix(path, ".apk") || strings.ContainsAny(path, " \t") {
			continue
		}
		if strings.HasSuffix(path, "/base.apk") {
			return path
		}
		if fallback == "" {
			fallback = path
		}
	}
	return fallback
}

// apkCertificateSHA256 解析 APK 签名块，返回第一张签名证书的 SHA-256。
func apkCertificateSHA256(path string) (string, error) {
	file, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return "", err
	}
	size := info.Size()
	if size < 1024 {
		return "", errPackageNoSignature
	}
	tailLength := int64(65557)
	if size < tailLength {
		tailLength = size
	}
	tail := make([]byte, tailLength)
	if _, err = file.ReadAt(tail, size-tailLength); err != nil {
		return "", err
	}
	eocd := -1
	for index := len(tail) - 22; index >= 0; index-- {
		if binary.LittleEndian.Uint32(tail[index:]) == apkEndOfCentralDirSignature {
			eocd = index
			break
		}
	}
	if eocd < 0 {
		return "", errPackageNoSignature
	}
	centralDir := int64(binary.LittleEndian.Uint32(tail[eocd+16:]))
	if centralDir < 24 || centralDir >= size {
		return "", errPackageNoSignature
	}
	header := make([]byte, 24)
	if _, err = file.ReadAt(header, centralDir-24); err != nil {
		return "", err
	}
	if string(header[8:24]) != apkSigningBlockMagic {
		return "", errPackageNoSignature
	}
	blockSize := int64(binary.LittleEndian.Uint64(header[0:8]))
	blockStart := centralDir - 8 - blockSize
	if blockStart < 0 || blockSize < 32 {
		return "", errPackageNoSignature
	}
	first := make([]byte, 8)
	if _, err = file.ReadAt(first, blockStart); err != nil {
		return "", err
	}
	if int64(binary.LittleEndian.Uint64(first)) != blockSize {
		return "", errPackageNoSignature
	}
	pairs := make([]byte, blockSize-24)
	if _, err = file.ReadAt(pairs, blockStart+8); err != nil {
		return "", err
	}
	for _, id := range []uint32{apkSignatureSchemeV2ID, apkSignatureSchemeV3ID} {
		if value, ok := apkSigningPairValue(pairs, id); ok {
			cert, parseErr := firstCertificate(value)
			if parseErr != nil {
				return "", parseErr
			}
			sum := sha256.Sum256(cert)
			return hex.EncodeToString(sum[:]), nil
		}
	}
	return "", errPackageNoSignature
}

// apkSigningPairValue 在签名块里取出指定 ID 的值。
func apkSigningPairValue(pairs []byte, want uint32) ([]byte, bool) {
	position := 0
	for position+12 <= len(pairs) {
		length := int(binary.LittleEndian.Uint64(pairs[position:]))
		if length < 4 || position+8+length > len(pairs) {
			return nil, false
		}
		id := binary.LittleEndian.Uint32(pairs[position+8:])
		value := pairs[position+12 : position+8+length]
		if id == want {
			return value, true
		}
		position += 8 + length
	}
	return nil, false
}

// firstCertificate 从签名方案数据里取出第一张证书的 DER 字节。
func firstCertificate(value []byte) ([]byte, error) {
	signers, _, err := readLengthPrefixed(value, 0)
	if err != nil {
		return nil, err
	}
	signer, _, err := readLengthPrefixed(signers, 0)
	if err != nil {
		return nil, err
	}
	signedData, _, err := readLengthPrefixed(signer, 0)
	if err != nil {
		return nil, err
	}
	// 跳过摘要序列，下一段就是证书序列。
	_, position, err := readLengthPrefixed(signedData, 0)
	if err != nil {
		return nil, err
	}
	certificates, _, err := readLengthPrefixed(signedData, position)
	if err != nil {
		return nil, err
	}
	certificate, _, err := readLengthPrefixed(certificates, 0)
	if err != nil {
		return nil, err
	}
	if len(certificate) == 0 {
		return nil, errPackageNoSignature
	}
	return certificate, nil
}

// readLengthPrefixed 读一个小端 uint32 长度前缀的字段。
func readLengthPrefixed(data []byte, position int) ([]byte, int, error) {
	if position+4 > len(data) {
		return nil, position, errPackageNoSignature
	}
	length := int(binary.LittleEndian.Uint32(data[position:]))
	if length < 0 || position+4+length > len(data) {
		return nil, position, errPackageNoSignature
	}
	end := position + 4 + length
	return data[position+4 : end], end, nil
}
