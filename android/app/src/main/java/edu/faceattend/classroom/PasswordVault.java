package edu.faceattend.classroom;

import org.json.JSONObject;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import java.util.Iterator;
import javax.crypto.BadPaddingException;
import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Only for a previously empty installation without a working device key.
 * A new AES key protects every snapshot. It is wrapped for each enabled account
 * using its password-derived secret. Neither password hashes nor plaintext keys
 * are written outside the encrypted payload. Android Keystore rows never enter
 * this file. Only the normal Portal can authorize access to records.
 */
final class PasswordVault implements Portal.Store {
    private final File file;
    private final SecureRandom random=new SecureRandom();
    private JSONObject rows;
    private static final String LABEL="FaceAttend/3.0.1/register";
    PasswordVault(File file){this.file=file;}
    boolean exists(){return file.exists();}
    private byte[] random(int length){
        byte[] b=new byte[length];random.nextBytes(b);return b;
    }
    private static byte[] utf(String s){return s.getBytes(StandardCharsets.UTF_8);}
    private static byte[] un64(String value){return Base64.getDecoder().decode(value);}
    private static String b64(byte[] value){return Base64.getEncoder().encodeToString(value);}
    private static byte[] wrappingKey(String hash,String user)throws Exception{
        byte[] material=un64(hash);
        try{
            Mac mac=Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(material,"HmacSHA256"));
            return mac.doFinal(utf(LABEL+"/key/"+user));
        }finally{Arrays.fill(material,(byte)0);}
    }
    private JSONObject seal(byte[] secret,String purpose,byte[] value)throws Exception{
        byte[] iv=random(12);
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.ENCRYPT_MODE,new SecretKeySpec(secret,"AES"),new GCMParameterSpec(128,iv));
        c.updateAAD(utf(purpose));
        return new JSONObject().put("iv",b64(iv)).put("box",b64(c.doFinal(value)));
    }
    private static byte[] open(byte[] secret,String purpose,JSONObject value)throws Exception{
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE,new SecretKeySpec(secret,"AES"),new GCMParameterSpec(128,un64(value.getString("iv"))));
        c.updateAAD(utf(purpose));
        return c.doFinal(un64(value.getString("box")));
    }
    private void persist(JSONObject body)throws Exception{
        File next=new File(file.getParentFile(),file.getName()+".new");
        try{
            try(FileOutputStream out=new FileOutputStream(next)){
                out.write(utf(body.toString()));out.getFD().sync();
            }
            Files.move(next.toPath(),file.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
        }finally{if(next.exists())next.delete();}
    }
    private static Portal.Reject badLogin(){
        return new Portal.Reject("auth","Invalid login or password, or account disabled.");
    }
    public synchronized void prepareLogin(String user,String password)throws Exception{
        if(rows!=null)return;
        if(!file.exists()){
            rows=new JSONObject();
            return;
        }
        JSONObject body=new JSONObject(new String(Files.readAllBytes(file.toPath()),StandardCharsets.UTF_8));
        if(body.getInt("version")!=1)throw new Portal.Reject("storage","Unsupported encrypted register. Update FaceAttend. [DATA-02]");
        JSONObject slot=body.getJSONObject("accounts").optJSONObject(user);
        if(slot==null)throw badLogin();
        long wait=slot.optLong("until")-System.currentTimeMillis();
        if(wait>0)throw new Portal.Reject("auth","Try again in "+(wait/1000+1)+" seconds.");
        String salt=slot.getString("salt");
        byte[] wrapping=wrappingKey(Portal.hash(password,salt,Portal.ROUNDS),user),master=null;
        try{
            try{master=open(wrapping,LABEL+"/"+user+"/"+salt,slot);}
            catch(BadPaddingException wrong){
                int n=Math.min(12,slot.optInt("fail")+1);
                slot.put("fail",n);
                if(n>=5)slot.put("until",System.currentTimeMillis()+Math.min(300000,30000L<<Math.min(4,n-5)));
                persist(body);
                if(n>=5)throw new Portal.Reject("auth","Too many attempts. Try again later.");
                throw badLogin();
            }
            byte[] plain=open(master,LABEL,body.getJSONObject("payload"));
            try{
                JSONObject parsed=new JSONObject(new String(plain,StandardCharsets.UTF_8));
                if(!parsed.has("account/admin")||!parsed.has("account/"+user))
                    throw new Portal.Reject("storage","Incomplete account records. Do not clear app data. [DATA-03]");
                rows=parsed;
            }finally{Arrays.fill(plain,(byte)0);}
        }finally{
            Arrays.fill(wrapping,(byte)0);
            if(master!=null)Arrays.fill(master,(byte)0);
        }
    }
    public synchronized String read()throws Exception{
        if(rows==null)throw new Portal.Reject("expired","Sign in to open this register.");
        return rows.toString();
    }
    public synchronized void write(String json)throws Exception{
        if(rows==null)throw new Portal.Reject("expired","Sign in again.");
        JSONObject next=new JSONObject(),diff=new JSONObject(json);
        for(Iterator<String> it=rows.keys();it.hasNext();){
            String k=it.next();next.put(k,rows.getString(k));
        }
        for(Iterator<String> it=diff.keys();it.hasNext();){
            String k=it.next();
            if(diff.isNull(k))next.remove(k);else next.put(k,diff.getString(k));
        }
        JSONObject admin=new JSONObject(next.getString("account/admin"));
        if(admin.getBoolean("temp")&&next.length()!=1)
            throw new Portal.Reject("denied","Change the administrator password before adding records.");
        JSONObject slots=new JSONObject();
        byte[] master=random(32);
        try{
            for(Iterator<String> it=next.keys();it.hasNext();){
                String key=it.next();if(!key.startsWith("account/"))continue;
                JSONObject account=new JSONObject(next.getString(key));
                if(!account.getBoolean("active"))continue;
                String user=account.getString("user"),salt=account.getString("salt");
                byte[] wrapping=wrappingKey(account.getString("hash"),user);
                try{
                    JSONObject slot=seal(wrapping,LABEL+"/"+user+"/"+salt,master);
                    slot.put("salt",salt).put("until",account.optLong("until")).put("fail",account.optInt("fail"));
                    slots.put(user,slot);
                }finally{Arrays.fill(wrapping,(byte)0);}
            }
            if(!slots.has("admin"))throw new IllegalStateException();
            byte[] data=utf(next.toString());
            try{
                JSONObject payload=seal(master,LABEL,data);
                persist(new JSONObject().put("version",1).put("accounts",slots).put("payload",payload));
            }finally{Arrays.fill(data,(byte)0);}
            rows=next;
        }finally{Arrays.fill(master,(byte)0);}
    }
    synchronized void close(){rows=null;}
}
