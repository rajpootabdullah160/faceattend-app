package edu.faceattend.classroom;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.Mac;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * The part of the original Portal that the encrypted storage classes rely on, unchanged.
 * Accounts, permissions and attendance rules live in lib/services/portal.dart.
 */
final class Portal {
    public interface Store {
        default void prepareLogin(String user,String password) throws Exception {}
        String read() throws Exception;
        void write(String diff) throws Exception;
    }
    static final int ROUNDS=210000;
    static class Reject extends Exception {
        final String code;
        Reject(String code,String msg){super(msg);this.code=code;}
    }
    // Use the same PBKDF2-HMAC-SHA256 parameters on devices with incomplete PBE providers.
    static String hash(String password,String salt,int count) throws Exception {
        byte[] rawSalt=Base64.getDecoder().decode(salt);
        PBEKeySpec spec=new PBEKeySpec(password.toCharArray(),rawSalt,count,256);
        byte[] derived=null;
        try {
            try{
                derived=SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).getEncoded();
                if(derived==null||derived.length!=32)throw new GeneralSecurityException();
            }catch(GeneralSecurityException|RuntimeException unsupported){
                derived=pbkdf2Block(password,rawSalt,count);
            }
            return Base64.getEncoder().encodeToString(derived);
        }catch(GeneralSecurityException|RuntimeException failure){
            throw new Reject("crypto","Password verification is unavailable on this device. Restart the phone and retry. [AUTH-01]");
        }finally{
            spec.clearPassword();
            if(derived!=null)Arrays.fill(derived,(byte)0);
        }
    }
    // A 256-bit output is exactly one SHA-256 block. Never reduce the iteration count.
    static byte[] pbkdf2Block(String password,byte[] salt,int iterations)throws GeneralSecurityException{
        byte[] passwordBytes=password.getBytes(StandardCharsets.UTF_8);
        byte[] input=Arrays.copyOf(salt,salt.length+4),u=new byte[32],out=new byte[32];
        input[input.length-1]=1;
        try{
            Mac prf=Mac.getInstance("HmacSHA256");
            prf.init(new SecretKeySpec(passwordBytes.length==0?new byte[1]:passwordBytes,"HmacSHA256"));
            prf.update(input);prf.doFinal(u,0);
            System.arraycopy(u,0,out,0,32);
            for(int j=1;j<iterations;j++){
                prf.update(u);prf.doFinal(u,0);
                for(int k=0;k<32;k++)out[k]^=u[k];
            }
            return out;
        }finally{
            Arrays.fill(passwordBytes,(byte)0);Arrays.fill(u,(byte)0);
        }
    }
}
