---
paths:
  - "server/**"
---

# Room server rules

- **TypeScript strict, ES modules.** No new dependencies without asking (today: `ws`, and Node's built-in `node:sqlite` from Phase 13 Part S3).
- **Every timer goes through the injectable `Timers`,** so tests run on fake time.
- **Every inbound frame goes through `parseInbound`.** Nothing reads a raw client frame.
- **No game rules on the server.** It never parses a move; `next` and `winner` come from the phones' replay.
- **Tests first,** with fake timers and fake sockets, as in `server/test/room.test.ts`. No network in unit tests. Run `npm test` in `server/`.
- **Log lines are one JSON object each,** with no tokens or names.
- **Never deploy, SSH to or change the Droplet.** Tell Suman to run `server/deploy/deploy.sh` and what to check on `/health`.
