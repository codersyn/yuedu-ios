import cn.hutool.crypto.symmetric.SymmetricCrypto;
import cn.hutool.crypto.asymmetric.AsymmetricCrypto;
import cn.hutool.crypto.asymmetric.KeyType;
import cn.hutool.crypto.asymmetric.Sign;
import cn.hutool.core.util.HexUtil;
import net.minidev.json.JSONValue;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.KeyFactory;
import java.security.spec.PKCS8EncodedKeySpec;
import java.security.spec.X509EncodedKeySpec;
import java.security.spec.ECGenParameterSpec;
import java.security.interfaces.ECKey;
import javax.crypto.spec.SecretKeySpec;
import java.util.*;

// Executes the actual pinned Hutool library. Android's encoder override is checked separately.
public class CryptoReference {
    static byte[] hex(String text) { return text.isEmpty()?new byte[0]:HexUtil.decodeHex(text); }
    static Map<String,Object> map(Object... pairs) {
        Map<String,Object> value=new LinkedHashMap<>();
        for(int i=0;i<pairs.length;i+=2)value.put((String)pairs[i],pairs[i+1]);
        return value;
    }
    public static void main(String[] args) throws Exception {
        Map<String,Object> existing=args.length==0?null:(Map<String,Object>)JSONValue.parse(Files.readString(Path.of(args[0])));
        if(args.length==2){
            Map<String,Object> nativeOutput=(Map<String,Object>)JSONValue.parse(Files.readString(Path.of(args[1])));
            List<Map<String,Object>> signatures=(List<Map<String,Object>>)nativeOutput.get("signatures");
            if(signatures.size()!=60)throw new AssertionError("Expected 54 imported-key and 6 generated-key signature cases");
            for(Map<String,Object> item:signatures){
                String algorithm=(String)item.get("algorithm");byte[] plain=hex((String)item.get("plain"));
                Sign sign=new Sign(algorithm,null,hex((String)item.get("publicKey")));
                if(!sign.verify(plain,hex((String)item.get("signature"))))throw new AssertionError("Native signature rejected: "+algorithm);
                if(item.containsKey("privateKey")){
                    Sign imported=new Sign(algorithm,hex((String)item.get("privateKey")),hex((String)item.get("publicKey")));
                    if(!imported.verify(plain,imported.sign(plain)))throw new AssertionError("Native generated key envelopes rejected");
                }
            }
            System.out.println("PASS original Hutool verifies 60 native ECDSA signatures and imports generated keys");
            return;
        }
        List<Object> cases=new ArrayList<>();
        for(String algorithm:List.of("AES","DES","DESede","Blowfish")){
            int n=algorithm.equals("AES")?16:algorithm.equals("DESede")?24:algorithm.equals("DES")?8:16;
            byte[] key=new byte[n]; for(int i=0;i<n;i++)key[i]=(byte)(i+1);
            int block=algorithm.equals("AES")?16:8;
            byte[] iv=new byte[block]; for(int i=0;i<block;i++)iv[i]=(byte)(i+33);
            for(String mode:List.of("ECB","CBC","CFB","CFB8","OFB")){
                for(String padding:List.of("NoPadding","PKCS5Padding","ZeroPadding")){
                    for(byte[] plain:List.of(new byte[0],"0123456789abcdef".getBytes("UTF-8"),"中文正文，自产测试。".getBytes("UTF-8"))){
                        String transformation=algorithm+"/"+mode+"/"+padding;
                        // SunJCE rejects the transformation stored as the SecretKey algorithm by
                        // KeyUtil.generateKey(String, byte[]). Android's provider differs here.
                        // Use an explicit algorithm key for cipher/padding vectors; retain this
                        // distinction instead of presenting JVM factory failures as Android rules.
                        SymmetricCrypto cipher=algorithm.startsWith("DES")?new SymmetricCrypto(transformation,key):
                            new SymmetricCrypto(transformation,new SecretKeySpec(key,algorithm));
                        if(!mode.equals("ECB"))cipher.setIv(iv);
                        Map<String,Object> value=map("transformation",transformation,"key",HexUtil.encodeHexStr(key),
                            "iv",mode.equals("ECB")?"":HexUtil.encodeHexStr(iv),"plain",HexUtil.encodeHexStr(plain));
                        try {
                            byte[] encrypted=cipher.encrypt(plain);
                            value.put("cipher",HexUtil.encodeHexStr(encrypted));
                            value.put("decrypted",HexUtil.encodeHexStr(cipher.decrypt(encrypted)));
                        } catch(Exception error){value.put("error",true);value.put("errorType",error.getClass().getName());value.put("errorMessage",error.getMessage());}
                        cases.add(value);
                    }
                }
            }
        }
        KeyPair keys;
        if(existing==null){KeyPairGenerator generator=KeyPairGenerator.getInstance("RSA");generator.initialize(1024);keys=generator.generateKeyPair();}
        else {
            Map<String,Object> r=(Map<String,Object>)existing.get("rsa");KeyFactory factory=KeyFactory.getInstance("RSA");
            keys=new KeyPair(factory.generatePublic(new X509EncodedKeySpec(hex((String)r.get("publicKey")))),
                factory.generatePrivate(new PKCS8EncodedKeySpec(hex((String)r.get("privateKey")))));
        }
        byte[] plain="自产 RSA 测试，非用户数据。".getBytes("UTF-8");
        AsymmetricCrypto rsa=new AsymmetricCrypto("RSA",keys.getPrivate(),keys.getPublic());
        byte[] encrypted=existing==null?rsa.encrypt(plain,KeyType.PublicKey):hex((String)((Map<?,?>)existing.get("rsa")).get("publicCipher"));
        Sign sign=new Sign("SHA256withRSA",keys.getPrivate(),keys.getPublic());
        Map<String,Object> r=map("privateKey",HexUtil.encodeHexStr(keys.getPrivate().getEncoded()),"publicKey",HexUtil.encodeHexStr(keys.getPublic().getEncoded()),
            "plain",HexUtil.encodeHexStr(plain),"publicCipher",HexUtil.encodeHexStr(encrypted),
            "decrypted",HexUtil.encodeHexStr(rsa.decrypt(encrypted,KeyType.PrivateKey)),
            "privateCipher",HexUtil.encodeHexStr(rsa.encrypt(plain,KeyType.PrivateKey)),"signature",HexUtil.encodeHexStr(sign.sign(plain)));
        List<Object> ec=new ArrayList<>();
        List<Map<String,Object>> prior=existing==null?null:(List<Map<String,Object>>)existing.get("ec");
        int curveIndex=0;
        for(String curve:List.of("secp256r1","secp384r1","secp521r1")){
            Map<String,Object> old=prior==null?null:prior.get(curveIndex++);
            KeyPair pair;
            if(old==null){KeyPairGenerator g=KeyPairGenerator.getInstance("EC");g.initialize(new ECGenParameterSpec(curve));pair=g.generateKeyPair();}
            else {
                KeyFactory factory=KeyFactory.getInstance("EC");
                pair=new KeyPair(factory.generatePublic(new X509EncodedKeySpec(hex((String)old.get("publicKey")))),
                    factory.generatePrivate(new PKCS8EncodedKeySpec(hex((String)old.get("privateKey")))));
            }
            List<Object> signatures=new ArrayList<>();int index=0;
            for(String algorithm:List.of("SHA1withECDSA","SHA224withECDSA","SHA256withECDSA","SHA384withECDSA","SHA512withECDSA","NONEwithECDSA")){
                Sign defaultSign=new Sign(algorithm);
                if(((ECKey)defaultSign.getPrivateKey()).getParams().getCurve().getField().getFieldSize()!=256)throw new AssertionError("Default EC curve changed");
                Sign ecSign=new Sign(algorithm,pair.getPrivate().getEncoded(),pair.getPublic().getEncoded());
                for(byte[] message:List.of(new byte[0],"ASCII signing fixture".getBytes("UTF-8"),"中文签名，自产测试。".getBytes("UTF-8"))){
                    List<Map<String,Object>> saved=old==null?null:(List<Map<String,Object>>)old.get("cases");
                    byte[] sig=saved==null || index>=saved.size()?ecSign.sign(message):hex((String)saved.get(index).get("signature"));index++;
                    if(!ecSign.verify(message,sig))throw new AssertionError("Reference EC signature rejected");
                    signatures.add(map("algorithm",algorithm,"plain",HexUtil.encodeHexStr(message),"signature",HexUtil.encodeHexStr(sig)));
                }
                for(byte[] invalid:List.of(new byte[0],new byte[]{0,1,2})){
                    boolean failed=false;try{ecSign.verify(new byte[]{1},invalid);}catch(cn.hutool.crypto.CryptoException error){failed=true;}
                    if(!failed)throw new AssertionError("Malformed DER signature did not throw");
                }
                if(ecSign.verify(new byte[]{1},new byte[]{0x30,6,2,1,0,2,1,0}))throw new AssertionError("Zero signature accepted");
                if(algorithm.equals("NONEwithECDSA")){
                    boolean failed=false;try{ecSign.sign(new byte[65]);}catch(cn.hutool.crypto.CryptoException error){failed=true;}
                    if(!failed)throw new AssertionError("Raw signature input limit changed");
                }
            }
            ec.add(map("curve",curve,"privateKey",HexUtil.encodeHexStr(pair.getPrivate().getEncoded()),"publicKey",HexUtil.encodeHexStr(pair.getPublic().getEncoded()),
                "privateAlgorithm",pair.getPrivate().getAlgorithm(),"publicAlgorithm",pair.getPublic().getAlgorithm(),
                "privateFormat",pair.getPrivate().getFormat(),"publicFormat",pair.getPublic().getFormat(),"cases",signatures));
        }
        System.out.println(JSONValue.toJSONString(map("symmetric",cases,"rsa",r,"ec",ec)));
    }
}
