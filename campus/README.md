# FaceAttend campus server, version 5

New: student sign-in, deleting accounts and students, campus area, and the administrator's dashboard at `/admin/`.

## Try it on this computer

```
cd campus
npm test
npm run demo
```

`demo` fills an empty database in memory with invented people and prints an address and a password. It never touches the real server.

## Free hosting: Vercel and Turso

For a new, empty campus. `api/index.js` and `turso.js` connect it to a Turso database.

1. `npm run secrets` once. It writes `.secrets/vercel.env` and `.secrets/first-password.txt`. Keep a copy of both in a safe place. **If `DATA_KEY` is lost, the records are lost.**
2. In Vercel choose Add New, Project, import this repository and set **Root Directory** to `campus`.
3. Paste the contents of `vercel.env` under Environment Variables, then Deploy.
4. In the project open Storage, create a **Turso** database in Mumbai on the free plan and connect it to the project.
5. Redeploy. The project's address must answer `"version":5,"ready":true`. The tables are made by the first request.
6. The dashboard is at `/admin/`. The app is built with the address in `MainActivity.kt` and `DeviceBridge.swift` (`CAMPUS`). To change it on one phone only: sign in as the offline administrator, Campus server.

One request may be at most 4.5 MB there. Free plans have monthly limits and are for non-commercial use.

## Move records from another campus server

```
npm run move -- https://old.example https://new.example
```

It asks for both administrator passwords and one first password for the moved teachers, then copies teachers, courses, students, attendance and batch rights and compares the copy. The old server is only read. Records that already differ on the new server are never replaced, and it may be run again.

Passwords cannot be moved. Neither can a face that is only in the campus list, because a server never gives those out: it prints who must be scanned again. The activity log stays behind.
