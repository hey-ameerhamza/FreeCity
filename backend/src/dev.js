// Local API with an embedded PostgreSQL, so nothing else needs installing.
import { mkdirSync } from "node:fs";
import { createServer } from "node:http";
import { createApp } from "./app.js";
import { connectLocal, migrate } from "./db.js";

mkdirSync(".data", { recursive: true });
const db = await connectLocal(process.env.FREECITY_DB_PATH ?? ".data/pg");
await migrate(db);
const secret = process.env.FREECITY_TICKET_SECRET ?? "local-development-only";
const servers = (process.env.FREECITY_GAME_SERVERS ?? "127.0.0.1:24680").split(",");
const port = Number(process.env.PORT ?? 8080);
createServer(createApp({ db, secret, servers })).listen(port, "127.0.0.1", () => console.log(`Dev API on http://127.0.0.1:${port}`));
