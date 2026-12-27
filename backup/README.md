# The database's copies, and how to bring it back

- Each night at 12:30 this Mac copies every document and sign-in account of `tasmee3-4541c`, encrypted, to
  `~/tasmee3-backups`, to the external disk when it is in, and to the locked bucket `tasmee3-backups`.
- Most that can be lost: what was written since the last copy, up to a day. (Longer if the Mac stayed off:
  the check tells after 36 hours.)
- Recordings have their own copies: `worker/pull.mjs`. They are not locked, because a reader may delete theirs at any time.

## Set up once (done 27 December 2026; restore tried the same day: 279 documents, 16 s)
1. A second Firebase project for trying things, with this repository's `firebase/firestore.rules`.
2. In the real project, a service account with only *Cloud Datastore Viewer* and *Firebase Authentication Viewer*;
   its key at `~/.tasmee3-backup-key.json` (chmod 600).
3. A random secret of 32 letters or more at `~/.tasmee3-backup-secret` (chmod 600) **and in a password manager**.
4. The bucket: `wrangler r2 bucket create tasmee3-backups`, a lock of 30 days, a lifecycle rule deleting after 35,
   `wrangler deploy`, `wrangler secret put UPLOAD_KEY`; the address and key at `~/.tasmee3-backup-upload`.
5. `backup.mjs` copied to `~/Library/Application Support/tasmee3/`, `nightly.plist` to `~/Library/LaunchAgents/`.
6. The repository variable `BACKUP_STATUS_URL` = the worker's address + `/status`.

## Bring it back
Always into the trial project first, and open both apps and the panel on it:

    RESTORE_KEY=trial-key.json node backup.mjs restore ~/tasmee3-backups/FILE.bak TRIAL-PROJECT

It reads everything back and compares. Into the real database it refuses, and says what the owner must agree to;
it writes over what is there and does not remove what was added since. Sign-in accounts are in the copy but this
does not bring them back yet: that needs the project's password hash settings, and has not been tried.

Accounts deleted by their readers after the copy was made come back with it: delete them again (deletions since then: compare with
the newest copy before restoring an older one).

## Changing how data is stored
Bring last night's copy into the trial project, run the change there, open both apps and the panel, and only then
ask the owner about the real one. The trial copy holds readers' data: wipe it when done.
