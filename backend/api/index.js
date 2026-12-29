import { createApp } from "../src/app.js";
import { connectPg } from "../src/db.js";
import { secret, servers } from "../src/config.js";

let app;
export default async function handler(req, res) {
  app ??= createApp({ db: await connectPg(process.env.DATABASE_URL), secret, servers });
  return app(req, res);
}
