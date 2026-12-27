# Tasmee3: rules for the real data

The real data: Firebase project `tasmee3-4541c`, the Cloudflare buckets `tasmee3-recordings` and `tasmee3-backups`,
and the copies in `~/tasmee3-recordings`, `~/tasmee3-backups` and on the external disk.

- Never delete, overwrite, restore into, or migrate real data, in any way (script, console, API, wrangler, gcloud),
  without the owner's yes in chat to that exact action. Say first how many records it touches and whether it can be undone.
- One yes covers one action. Publishing rules, the panel or the privacy page needs its own yes.
- Try every such change on the emulator, then on the trial project (backup/README.md), before asking.
- Never use the real project's keys for trials, and never print a key.
- `firebase/firestore.rules` allows no permanent delete from the panel. Keep it so; run `python3 firebase/rules_test.py` after any change.
