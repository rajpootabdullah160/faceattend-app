package edu.faceattend.classroom;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.*;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import org.json.JSONObject;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Iterator;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Compatible with 2.0 / 3.0 encrypted SQLite rows. Never recreate a key for existing records. */
final class Vault implements Portal.Store {
    private static final String ALIAS="faceattend.store.v2", DB="register.db";
    private final Context context;
    private SQLiteDatabase db;
    private SecretKey secret;
    private PasswordVault alternate;
    private boolean prepared;
    Vault(Context c){context=c;}
    private static Portal.Reject problem(String code,String msg){
        return new Portal.Reject("storage",msg+" ["+code+"]");
    }
    private static Portal.Reject databaseProblem(Exception e){
        if(e instanceof SQLiteFullException)
            return problem("DB-01","Phone storage is full. Free space outside FaceAttend and retry.");
        if(e instanceof SQLiteDatabaseLockedException||e instanceof SQLiteTableLockedException)
            return problem("DB-02","The register is busy. Close FaceAttend, reopen it and try again.");
        if(e instanceof SQLiteDatabaseCorruptException)
            return problem("DB-03","The existing database is damaged. Do not clear app data or reinstall.");
        if(e instanceof SQLiteReadOnlyDatabaseException)
            return problem("DB-04","The register is read-only. Restart the phone and try again.");
        return problem("DB-05","Cannot access the private register. Restart the phone. Keep app data intact.");
    }
    private static byte[] utf(String s){return s.getBytes(StandardCharsets.UTF_8);}
    static final class Blob {
        final byte[] iv,data;
        Blob(byte[] iv,byte[] data){this.iv=iv;this.data=data;}
    }
    private static Blob encrypt(SecretKey key,String name,byte[] value)throws Exception{
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE,key);
        // Some providers clear the operation state on doFinal. Read the IV first.
        byte[] nonce=cipher.getIV();
        if(nonce==null||nonce.length!=12)throw new java.security.InvalidAlgorithmParameterException();
        byte[] iv=nonce.clone();
        cipher.updateAAD(utf(name));
        return new Blob(iv,cipher.doFinal(value));
    }
    private static byte[] decrypt(SecretKey key,String name,byte[] iv,byte[] data)throws Exception{
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,iv));
        cipher.updateAAD(utf(name));
        return cipher.doFinal(data);
    }
    private SecretKey deviceKey(boolean empty)throws Exception{
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        if(ks.containsAlias(ALIAS)){
            SecretKey current=(SecretKey)ks.getKey(ALIAS,null);
            if(current==null)throw new java.security.UnrecoverableKeyException();
            return current;
        }
        if(!empty)throw problem("KEY-01","The original device key is unavailable. Unlock and restart this phone. Do not clear app data.");
        KeyGenerator generator=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setKeySize(256)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return generator.generateKey();
    }
    private static void testDeviceKey(SecretKey key)throws Exception{
        byte[] check=new byte[640];new SecureRandom().nextBytes(check);
        Blob test=encrypt(key,"account/admin",check);
        if(!MessageDigest.isEqual(check,decrypt(key,"account/admin",test.iv,test.data)))
            throw new java.security.InvalidKeyException();
    }
    private boolean openDatabase()throws Exception{
        if(db==null||!db.isOpen()){
            // Android's default corruption handler can delete a database. Preserve it for recovery.
            db=context.openOrCreateDatabase(DB,Context.MODE_PRIVATE,null,broken->{});
        }
        db.execSQL("CREATE TABLE IF NOT EXISTS vault (k TEXT PRIMARY KEY, iv BLOB NOT NULL, data BLOB NOT NULL)");
        try(Cursor cursor=db.rawQuery("SELECT 1 FROM vault LIMIT 1",null)){
            return !cursor.moveToFirst();
        }
    }
    private void useAlternate(File f,String user,String password)throws Exception{
        alternate=new PasswordVault(f);
        try{
            alternate.prepareLogin(user,password);
            prepared=true;
        }catch(Portal.Reject e){throw e;}
        catch(Exception unavailable){
            throw problem("KEY-05","The password-protected register could not open. Keep app data intact and restart the phone.");
        }
    }
    public synchronized void prepareLogin(String user,String password)throws Exception{
        if(prepared)return;
        File f=new File(context.getNoBackupFilesDir(),"faceattend-password-v1.enc");
        if(f.exists()){useAlternate(f,user,password);return;}
        File original=context.getDatabasePath(DB);
        boolean existed=original.exists(),empty;
        try{empty=openDatabase();}
        catch(Exception unavailable){
            if(!existed&&!(unavailable instanceof SQLiteFullException)){
                useAlternate(f,user,password);
                return;
            }
            throw databaseProblem(unavailable);
        }
        try{
            secret=deviceKey(empty);
            if(empty)testDeviceKey(secret);
            prepared=true;
        }catch(Portal.Reject reject){throw reject;}
        catch(Exception failure){
            secret=null;
            if(!empty)throw problem("KEY-02","Android could not open the existing device key. Unlock and restart this phone. Keep app data intact.");
            useAlternate(f,user,password);
        }
    }
    public synchronized String read()throws Exception{
        if(!prepared)throw new Portal.Reject("expired","Sign in to open the register.");
        if(alternate!=null)return alternate.read();
        JSONObject all=new JSONObject();
        try(Cursor c=db.rawQuery("SELECT k,iv,data FROM vault",null)){
            while(c.moveToNext()){
                String k=c.getString(0);
                byte[] iv=c.getBlob(1),data=c.getBlob(2);
                byte[] raw;
                try{raw=decrypt(secret,k,iv,data);}
                catch(Exception failure){
                    prepared=false;secret=null;
                    throw problem("KEY-03","A saved record could not be decrypted. Retry after unlocking this phone. Do not clear app data.");
                }
                all.put(k,new String(raw,StandardCharsets.UTF_8));
            }
            return all.toString();
        }catch(Portal.Reject reject){throw reject;}
        catch(Exception e){prepared=false;throw databaseProblem(e);}
    }
    public synchronized void write(String json)throws Exception{
        if(!prepared)throw new Portal.Reject("expired","Sign in again.");
        if(alternate!=null){
            try{alternate.write(json);return;}
            catch(Portal.Reject reject){throw reject;}
            catch(java.io.IOException e){throw problem("IO-02","Could not write the encrypted file. Check free space and retry.");}
            catch(Exception e){throw problem("KEY-07","Password-protected storage could not save. Restart this device and try again.");}
        }
        JSONObject diff=new JSONObject(json);
        try{
            db.beginTransaction();
            try{
                for(Iterator<String> it=diff.keys();it.hasNext();){
                    String k=it.next();
                    if(diff.isNull(k)){
                        db.delete("vault","k=?",new String[]{k});
                        continue;
                    }
                    byte[] plain=utf(diff.getString(k));
                    if(plain.length>1499984)throw problem("DB-06","This record is too large to save. Reduce its size and retry.");
                    Blob encrypted;
                    try{encrypted=encrypt(secret,k,plain);}
                    catch(Exception failure){
                        throw problem("KEY-04","Android could not encrypt the change. Reopen FaceAttend and try again.");
                    }
                    db.execSQL("INSERT OR REPLACE INTO vault(k,iv,data) VALUES (?,?,?)",new Object[]{k,encrypted.iv,encrypted.data});
                }
                db.setTransactionSuccessful();
            }finally{db.endTransaction();}
        }catch(Portal.Reject reject){throw reject;}
        catch(Exception failure){throw databaseProblem(failure);}
    }
    synchronized boolean passwordMode(){return alternate!=null;}
    synchronized void close(){
        if(db!=null)db.close();
        if(alternate!=null)alternate.close();
        db=null;alternate=null;secret=null;prepared=false;
    }
}
