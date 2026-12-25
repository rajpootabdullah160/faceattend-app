CREATE TABLE accounts(
 user TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL,
 active INTEGER NOT NULL DEFAULT 1, temp INTEGER NOT NULL DEFAULT 1,
 salt TEXT NOT NULL, verifier TEXT NOT NULL, epoch INTEGER NOT NULL DEFAULT 1,
 fails INTEGER NOT NULL DEFAULT 0, untilms INTEGER NOT NULL DEFAULT 0,
 revision INTEGER NOT NULL DEFAULT 0, created INTEGER NOT NULL, lastLogin INTEGER,
 tag TEXT, nclasses INTEGER DEFAULT 0, npeople INTEGER DEFAULT 0, nsessions INTEGER DEFAULT 0
);
--> statement-breakpoint
CREATE TABLE tokens(
 id TEXT PRIMARY KEY, user TEXT NOT NULL, epoch INTEGER NOT NULL, expires INTEGER NOT NULL,
 kiosk TEXT NOT NULL DEFAULT '', owner TEXT NOT NULL DEFAULT ''
);
--> statement-breakpoint
CREATE INDEX token_expiry ON tokens(expires);
--> statement-breakpoint
CREATE TABLE registers(
 owner TEXT NOT NULL, part INTEGER NOT NULL, box TEXT NOT NULL, PRIMARY KEY(owner,part)
);
--> statement-breakpoint
CREATE TABLE audit(id INTEGER PRIMARY KEY AUTOINCREMENT,at INTEGER NOT NULL,action TEXT NOT NULL,user TEXT NOT NULL);
