import { createServer } from "node:http";
import { createApp } from "./app.js";
import { connectPg } from "./db.js";
import { secret, servers } from "./config.js";

if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is required");
const db = await connectPg(process.env.DATABASE_URL);
const port = Number(process.env.PORT ?? 8080);
createServer(createApp({ db, secret, servers })).listen(port, () => console.log(`API on ${port}`));
