// The campus server on Vercel, with its records in Turso.
import {createClient} from '@libsql/client/web';
import worker from '../worker/index.js';
import {database} from '../turso.js';
const {DATA_KEY,INITIAL_SALT,INITIAL_VERIFIER}=process.env;
// Vercel may put a prefix of the user's choice before the names Turso gives.
const setting=name=>process.env[Object.keys(process.env).find(k=>k.endsWith(name))];
const url=setting('TURSO_DATABASE_URL'),authToken=setting('TURSO_AUTH_TOKEN');
const env={DATA_KEY,INITIAL_SALT,INITIAL_VERIFIER,DB:url&&database(createClient({url,authToken}))};
export const GET=request=>worker.fetch(new Request(new URL('/',request.url)),env);
// shortcut: Vercel accepts and returns at most 4.5 MB per request, move hosts when one teacher's register gets that large.
export const POST=async request=>worker.fetch(new Request(new URL('/api',request.url),{method:'POST',headers:request.headers,body:await request.arrayBuffer()}),env);
