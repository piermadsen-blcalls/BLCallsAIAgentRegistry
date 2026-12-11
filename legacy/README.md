# legacy/

**Status: retired. Nothing links to or runs anything here.** (Netlify publishes the whole repo
root, so the file is reachable at its path, but it is markup only, with no script.)

- `manual-upload.html`: the manual CSV-upload panel removed from `index.html` on 2026-08-10, when
  calls started syncing automatically from Canoe (`scripts/sync.js`). Its leftover JavaScript was
  deleted later; the file's header says which commit to recover it from. Kept so it can be restored;
  the restore steps are in the file's header comment. A comment in `index.html` points here, so the
  file stays at this path.
