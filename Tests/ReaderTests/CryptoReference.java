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
import javax.crypto.spec.SecretKeySpec;
import java.util.*;

// Executes the actual pinned Hutool library. Android's encoder override is checked separately.
public class CryptoReference {
    static byte[] hex(String text) { return HexUtil.decodeHex(text); }
    static Map<String,Object> map(Object... pairs) {
        Map<String,Object> value=new LinkedHashMap<>();
        for(int i=0;i<pairs.length;i+=2)value.put((String)pairs[i],pairs[i+1]);
        return value;
    }
    public static void main(String[] args) throws Exception {
        Map<String,Object> existing=args.length==0?null:(Map<String,Object>)JSONValue.parse(Files.readString(Path.of(args[0])));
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
        System.out.println(JSONValue.toJSONString(map("symmetric",cases,"rsa",r)));
    }
}
