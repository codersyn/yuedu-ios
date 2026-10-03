// Test-only host. Operations and shared state are the actual pinned Hutool/JDK objects.
// As in the existing cipher oracle, use an explicit family SecretKey for SunJCE:
// Legado's factory uses a full transformation key name, which SunJCE rejects.
// This oracle does not prove the Android provider or that factory key-name behavior.
var java = {
  hexDecodeToByteArray: function(value) {
    return Packages.cn.hutool.core.util.HexUtil.decodeHex(String(value));
  },
  createSymmetricCrypto: function(transformation, key, iv) {
    transformation = String(transformation);
    if (typeof key === 'string') key = new Packages.java.lang.String(key).getBytes('UTF-8');
    if (typeof iv === 'string') iv = new Packages.java.lang.String(iv).getBytes('UTF-8');
    var family = transformation.split('/')[0];
    var native = new Packages.cn.hutool.crypto.symmetric.SymmetricCrypto(
      transformation, Packages.cn.hutool.crypto.KeyUtil.generateKey(family, key));
    if (iv != null && iv.length > 0) native.setIv(iv);
    return native;
  }
};
