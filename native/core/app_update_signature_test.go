package core

import "testing"

// 这份签名由 E:\whale\tools\sign-manifest.py 用模块签名私钥生成，
// 用来锁住「Python 签名 / Go 验签」两边的原文格式一致。
func TestVerifyUpdateManifest(t *testing.T) {
	oldCert, oldKey := nativeExpectedCert, nativeModuleUpdatePublicKey
	nativeExpectedCert = "4d6ab51969e5066acb510b9d201dbc7cf2222efa7c3908bdc53f70b952461da7"
	nativeModuleUpdatePublicKey = "jJhUkSiMGt5zDTLmNnp5tVH1UEJIfyDrBywWj11nc38="
	defer func() {
		nativeExpectedCert, nativeModuleUpdatePublicKey = oldCert, oldKey
	}()

	manifest := nativeUpdate{
		Available: true,
		Version:   "1.1.98+293",
		URL:       "https://github.com/chomer158/heibai-tv/releases/tag/app-v1.1.98-293",
		Sig:       "nekJYjg7zbkDuGiaVYhU40wZOD9PPhdRONhkW4+wrRn1FBGVxcFo4CYa/c8G1RL1txdZI5fhKtGD2j+Ch53vBg==",
	}
	if err := verifyUpdateManifest(manifest); err != nil {
		t.Fatalf("正常签名的清单应当通过：%v", err)
	}

	tampered := manifest
	tampered.Version = "1.1.97+292"
	if err := verifyUpdateManifest(tampered); err == nil {
		t.Fatal("改过版本号的清单必须被拒")
	}

	unsigned := manifest
	unsigned.Sig = ""
	if err := verifyUpdateManifest(unsigned); err == nil {
		t.Fatal("发布构建必须要求签名")
	}
}
