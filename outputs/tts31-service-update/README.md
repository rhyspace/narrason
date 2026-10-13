# Qwen Audio 3.1 Flash service deployment — 2026-10-05

Updated the existing launchd-managed server at `~/.narrason/server`, listening on `127.0.0.1:17831`, from `dist/NarrasonServer`. Preserved the existing registration, credentials, reader settings and original Flash/Plus IDs. Added the 3.1 model to legacy enabled-model lists without changing the selected default or billing mode.

Verified health `ok`, the four public model aliases, configuration preservation under the current migration rules, unchanged credentials-file hash, and acceptance of the 3.1 clone model with a deliberately nonexistent reader (fails locally before any provider call). No cloud voice was generated.

Successful program/config backup: `/Users/caoyunyu/.narrason/update-backups/2026-10-05T04-31-16-341Z`.

Service tests: 56 passed. Existing Apple client builds and shared-core tests from the prior implementation remain applicable; this follow-up changed only server migration and its regression test. Native UI refresh could not be verified because the computer-use connection closed.
