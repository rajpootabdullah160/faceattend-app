package edu.faceattend.classroom;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import org.json.JSONObject;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.Base64;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Serialized by MainActivity's native request executor. One authenticated teacher per queue. */
final class Outbox {
    private static final String ALIAS="faceattend.outbox.v4";
    private static SecretKey key(boolean create)throws Exception{
        KeyStore keys=KeyStore.getInstance("AndroidKeyStore");
        keys.load(null);
        if(keys.containsAlias(ALIAS))return (SecretKey)keys.getKey(ALIAS,null);
        if(!create)throw new IOException();
        KeyGenerator kg=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        kg.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setKeySize(256)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return kg.generateKey();
    }
    static JSONObject request(Context app,String campus,String user,String op,JSONObject args)throws Exception{
        byte[] aad=(campus+"\n"+user).getBytes(StandardCharsets.UTF_8);
        String name=Base64.getUrlEncoder().withoutPadding().encodeToString(MessageDigest.getInstance("SHA-256").digest(aad));
        AtomicFile file=new AtomicFile(new File(app.getNoBackupFilesDir(),"pending-"+name+".bin"));
        JSONObject result=new JSONObject().put("ok",true);
        if("draftClear".equals(op)){file.delete();return result;}
        boolean read="draftRead".equals(op);
        File target=file.getBaseFile();
        boolean exists=target.exists()||new File(target.getPath()+".bak").exists();
        if(!exists&&read)return result;
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        if(read){
            byte[] blob=file.readFully();
            if(blob.length<28)throw new IOException();
            cipher.init(Cipher.DECRYPT_MODE,key(false),new GCMParameterSpec(128,Arrays.copyOf(blob,12)));
            cipher.updateAAD(aad);
            return result.put("value",new String(cipher.doFinal(blob,12,blob.length-12),StandardCharsets.UTF_8));
        }
        if(!"draftWrite".equals(op))throw new IOException();
        byte[] raw=args.getString("value").getBytes(StandardCharsets.UTF_8);
        if(raw.length>48000000)throw new IOException();
        cipher.init(Cipher.ENCRYPT_MODE,key(!exists));
        byte[] iv=cipher.getIV().clone();
        if(iv.length!=12)throw new IOException();
        cipher.updateAAD(aad);
        byte[] ciphertext=cipher.doFinal(raw);
        FileOutputStream out=file.startWrite();
        try{
            out.write(iv);out.write(ciphertext);file.finishWrite(out);
        }catch(Exception e){file.failWrite(out);throw e;}
        return result;
    }
}
