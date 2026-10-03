// Test-only host: actual Hutool Sign, plus the pinned Legado DER setter overloads.
// KeyUtil performs the same byte[] import used by the original Kotlin subclass.
var java = {
  hexDecodeToByteArray: function(value) {
    return Packages.cn.hutool.core.util.HexUtil.decodeHex(String(value));
  },
  createSign: function(algorithm) {
    algorithm = String(algorithm);
    var native = new Packages.cn.hutool.crypto.asymmetric.Sign(algorithm), object = {};
    ['sign', 'signHex', 'verify', 'getSignature', 'getPrivateKey', 'getPublicKey'].forEach(function(name) {
      object[name] = function() { return native[name].apply(native, arguments); };
    });
    ['setPrivateKey', 'setPublicKey'].forEach(function(name) {
      object[name] = function(value) {
        if (value instanceof Packages.java.security.Key) native[name](value);
        else native[name](Packages.cn.hutool.crypto.KeyUtil[name === 'setPrivateKey' ? 'generatePrivateKey' : 'generatePublicKey'](algorithm, value));
        return object;
      };
    });
    object.setSignature = function(value) { native.setSignature(value); return object; };
    return object;
  }
};
