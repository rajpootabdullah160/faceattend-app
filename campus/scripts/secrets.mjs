// Makes the secrets of a NEW campus server. Run once:  npm run secrets
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {existsSync,mkdirSync,writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
const dir=fileURLToPath(new URL('../.secrets/',import.meta.url));
if(existsSync(dir+'vercel.env')){console.error('The secrets already exist in '+dir+'\nNothing was changed. A new DATA_KEY would make saved records unreadable.');process.exit(1)}
const password=randomBytes(12).toString('base64url'),salt=randomBytes(16);
mkdirSync(dir,{recursive:true});
writeFileSync(dir+'vercel.env',`DATA_KEY=${randomBytes(32).toString('base64')}\nINITIAL_SALT=${salt.toString('base64')}\nINITIAL_VERIFIER=${pbkdf2Sync(password,salt,100000,32,'sha256').toString('base64')}\n`,{flag:'wx'});
writeFileSync(dir+'first-password.txt',`Username: admin\nFirst password: ${password}\n\nThe app asks for a new password at the first sign-in.\n`);
console.log('Saved in '+dir+'\n  vercel.env          paste into Vercel, Environment Variables\n  first-password.txt  first sign-in as administrator\nKeep a copy in a safe place. Never send these files to anyone.');
