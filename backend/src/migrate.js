import { connectPg, migrate } from "./db.js";
const db = await connectPg(process.env.DATABASE_URL);
await migrate(db);
await db.close();
console.log("Database is up to date");
