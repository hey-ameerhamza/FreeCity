import { readFile, readdir } from "node:fs/promises";

const dir = new URL("../migrations/", import.meta.url);

/** Real PostgreSQL through a pool. tx() runs a callback in one transaction. */
export async function connectPg(url) {
  const { default: pg } = await import("pg");
  const pool = new pg.Pool({ connectionString: url, max: 5, idleTimeoutMillis: 10_000 });
  return {
    query: (text, args) => pool.query(text, args),
    async tx(fn) {
      const c = await pool.connect();
      try {
        await c.query("begin");
        const out = await fn(c);
        await c.query("commit");
        return out;
      } catch (e) {
        await c.query("rollback");
        throw e;
      } finally {
        c.release();
      }
    },
    close: () => pool.end(),
  };
}

/** In-process PostgreSQL (PGlite) for local development and tests. */
export async function connectLocal(path) {
  const { PGlite } = await import("@electric-sql/pglite");
  const db = await PGlite.create(path);
  return { query: (t, a) => db.query(t, a), tx: (fn) => db.transaction(fn), exec: (t) => db.exec(t), close: () => db.close() };
}

export async function migrate(db) {
  for (const f of (await readdir(dir)).filter((n) => n.endsWith(".sql")).sort()) {
    const sql = await readFile(new URL(f, dir), "utf8");
    if (db.exec) await db.exec(sql);
    else await db.query(sql);
  }
}
