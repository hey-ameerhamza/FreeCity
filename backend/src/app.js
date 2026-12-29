import { createHash, createHmac, randomBytes, randomInt, scrypt, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";

const kdf = promisify(scrypt);
const SIZES = { solo: 1, duo: 2, squad: 4 };
const CODE = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
const SESSION_DAYS = 30;
const MATCH_WAIT_S = 25;

class Fail extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
const need = (ok, status, message) => {
  if (!ok) throw new Fail(status, message);
};
const sha = (s) => createHash("sha256").update(s).digest("hex");
const one = async (db, q, a) => (await db.query(q, a)).rows[0];
const all = async (db, q, a) => (await db.query(q, a)).rows;

async function hashPassword(pw, salt = randomBytes(16)) {
  return `${salt.toString("hex")}:${(await kdf(pw, salt, 32)).toString("hex")}`;
}
async function checkPassword(pw, stored) {
  const [salt, hash] = stored.split(":");
  return timingSafeEqual(await kdf(pw, Buffer.from(salt, "hex"), 32), Buffer.from(hash, "hex"));
}
const DUMMY = hashPassword("not a real password");

/** Signed, short-lived proof that a user may enter one game session. */
export function signTicket(secret, payload) {
  const body = Buffer.from(JSON.stringify(payload)).toString("base64url");
  return `${body}.${createHmac("sha256", secret).update(body).digest("hex")}`;
}

export function createApp({ db, secret, servers }) {
  if (!secret || secret.length < 16) throw new Error("FREECITY_TICKET_SECRET must be at least 16 characters");

  async function throttle(key, max, seconds) {
    const r = await one(db, `insert into attempts(key, count, reset_at) values ($1, 1, now() + make_interval(secs => $2))
      on conflict (key) do update set
        count = case when attempts.reset_at < now() then 1 else attempts.count + 1 end,
        reset_at = case when attempts.reset_at < now() then excluded.reset_at else attempts.reset_at end
      returning count`, [key, seconds]);
    need(r.count <= max, 429, "Too many attempts. Wait a few minutes and try again.");
  }

  async function openSession(userId) {
    const token = randomBytes(32).toString("base64url");
    await db.query("delete from sessions where user_id = $1 and expires_at < now()", [userId]);
    await db.query("insert into sessions values ($1, $2, now() + make_interval(days => $3))", [sha(token), userId, SESSION_DAYS]);
    return token;
  }

  async function auth(req) {
    const token = /^Bearer (.+)$/.exec(req.headers.authorization ?? "")?.[1];
    need(token, 401, "Sign in first.");
    const u = await one(db, `update users set last_seen = now() from sessions s
      where s.token_hash = $1 and s.expires_at > now() and users.id = s.user_id returning users.id, users.username`, [sha(token)]);
    need(u, 401, "Your sign-in has expired.");
    return u;
  }

  const findUser = (q, name) => one(q, "select id, username from users where username_key = $1", [String(name ?? "").toLowerCase()]);

  async function leave(q, userId) {
    const m = await one(q, "delete from party_members where user_id = $1 returning party_id", [userId]);
    if (!m) return;
    const next = await one(q, "select user_id from party_members where party_id = $1 order by joined_at limit 1", [m.party_id]);
    if (next) await q.query("update parties set host_id = $2 where id = $1 and host_id = $3", [m.party_id, next.user_id, userId]);
    else await q.query("delete from parties where id = $1", [m.party_id]);
  }

  async function newParty(q, userId, mode, searching) {
    for (let i = 0; i < 6; i++) {
      const code = Array.from({ length: 6 }, () => CODE[randomInt(CODE.length)]).join("");
      const p = await one(q, `insert into parties(code, mode, size, host_id, searching) values ($1,$2,$3,$4,$5)
        on conflict (code) do nothing returning *`, [code, mode, SIZES[mode], userId, searching]);
      if (p) {
        await q.query("insert into party_members(user_id, party_id, ready) values ($1,$2,true)", [userId, p.id]);
        return p;
      }
    }
    throw new Fail(503, "Couldn't create a party. Try again.");
  }

  async function begin(q, partyId) {
    need(servers.length, 503, "No game servers are running.");
    await q.query("update parties set match_id = gen_random_uuid(), server = $2, searching = false where id = $1 and match_id is null",
      [partyId, servers[randomInt(servers.length)]]);
  }

  async function partyView(u) {
    const p = await one(db, `select p.*, h.username as host, extract(epoch from now() - p.created_at)::int as age
      from parties p join party_members m on m.party_id = p.id join users h on h.id = p.host_id where m.user_id = $1`, [u.id]);
    if (!p) return null;
    const members = await all(db, `select u.username, m.ready, u.id = $2 as host from party_members m join users u on u.id = m.user_id
      where m.party_id = $1 order by m.joined_at`, [p.id, p.host_id]);
    // A partial match starts once people have waited long enough.
    if (p.searching && !p.match_id && members.length > 1 && p.age > MATCH_WAIT_S) {
      await begin(db, p.id);
      return partyView(u);
    }
    const out = { code: p.code, mode: p.mode, size: p.size, host: p.host, searching: p.searching, members };
    if (p.match_id) {
      const [host, port] = p.server.split(":");
      out.match = { id: p.match_id, host, port: Number(port), ticket: signTicket(secret, {
        session: p.match_id, mode: p.mode, uid: String(u.id), name: u.username, exp: Math.floor(Date.now() / 1000) + 120 }) };
    }
    return out;
  }

  const routes = {
    "GET /v1/health": async () => ({ status: "ok" }),

    "POST /v1/auth/register": async ({ body, ip }) => {
      const name = String(body.username ?? "").trim(), pw = String(body.password ?? "");
      need(/^[A-Za-z0-9_-]{3,20}$/.test(name), 400, "Usernames are 3 to 20 letters, numbers, dashes or underscores.");
      need(pw.length >= 8 && pw.length <= 200, 400, "Use a password of at least 8 characters.");
      await throttle(`reg:${ip}`, 10, 3600);
      const u = await one(db, `insert into users(username, username_key, password) values ($1,$2,$3)
        on conflict do nothing returning id, username`, [name, name.toLowerCase(), await hashPassword(pw)]);
      need(u, 409, "That username is taken.");
      return { token: await openSession(u.id), user: { username: u.username }, profile: null };
    },

    "POST /v1/auth/login": async ({ body, ip }) => {
      const key = String(body.username ?? "").trim().toLowerCase().slice(0, 40);
      await throttle(`login:${key}:${ip}`, 8, 600);
      const u = await one(db, "select * from users where username_key = $1", [key]);
      const ok = await checkPassword(String(body.password ?? "").slice(0, 200), u?.password ?? (await DUMMY));
      need(u && ok, 403, "That username and password don't match.");
      await db.query("delete from attempts where key = $1", [`login:${key}:${ip}`]);
      const p = await one(db, "select data from profiles where user_id = $1", [u.id]);
      return { token: await openSession(u.id), user: { username: u.username }, profile: p?.data ?? null };
    },

    "PUT /v1/profile": async ({ user, body }) => {
      need(body && typeof body === "object" && !Array.isArray(body) && Number.isInteger(body.version), 400, "That isn't a valid profile.");
      need(Number.isFinite(body.cash) && body.cash >= 0 && body.cash < 1e9 && Number.isFinite(body.xp) && body.xp >= 0, 400, "That isn't a valid profile.");
      await db.query(`insert into profiles(user_id, data) values ($1, $2::jsonb)
        on conflict (user_id) do update set data = excluded.data, updated_at = now()`, [user.id, JSON.stringify(body)]);
      return {};
    },

    "GET /v1/profile": async ({ user }) => ({ profile: (await one(db, "select data from profiles where user_id = $1", [user.id]))?.data ?? null }),

    "GET /v1/state": async ({ user }) => ({
      party: await partyView(user),
      friends: await all(db, `select u.username, u.last_seen > now() - interval '40 seconds' as online,
          case when f.accepted then 'friend' when f.user_id = $1 then 'outgoing' else 'incoming' end as status
        from friends f join users u on u.id = case when f.user_id = $1 then f.friend_id else f.user_id end
        where f.user_id = $1 or f.friend_id = $1 order by online desc, u.username`, [user.id]),
      invites: await all(db, `select u.username as from, p.code, p.mode from invites i join parties p on p.id = i.party_id join users u on u.id = i.from_id
        where i.user_id = $1 and i.created_at > now() - interval '10 minutes' and p.match_id is null`, [user.id]),
    }),

    "POST /v1/friends/add": async ({ user, body }) => {
      const f = await findUser(db, body.username);
      need(f, 404, "No player has that username.");
      need(f.id !== user.id, 400, "You can't add yourself.");
      const back = await db.query("update friends set accepted = true where user_id = $1 and friend_id = $2 returning 1", [f.id, user.id]);
      if (!back.rows.length) await db.query("insert into friends(user_id, friend_id) values ($1,$2) on conflict do nothing", [user.id, f.id]);
      return {};
    },

    "POST /v1/friends/remove": async ({ user, body }) => {
      const f = await findUser(db, body.username);
      need(f, 404, "No player has that username.");
      await db.query("delete from friends where (user_id = $1 and friend_id = $2) or (user_id = $2 and friend_id = $1)", [user.id, f.id]);
      return {};
    },

    "POST /v1/party/create": async ({ user, body }) => {
      need(Object.hasOwn(SIZES, body.mode), 400, "Choose solo, duo or squad.");
      const p = await db.tx(async (q) => {
        await leave(q, user.id);
        return newParty(q, user.id, body.mode, false);
      });
      return { code: p.code };
    },

    "POST /v1/party/join": async ({ user, body }) => {
      await throttle(`join:${user.id}`, 30, 60);
      await db.tx(async (q) => {
        // Locking the party row makes "last slot" races safe.
        const p = await one(q, "select * from parties where code = $1 for update", [String(body.code ?? "").trim().toUpperCase()]);
        need(p, 404, "No party has that code.");
        need(!p.match_id, 409, "That party has already started.");
        const members = await all(q, "select user_id from party_members where party_id = $1", [p.id]);
        if (members.some((m) => m.user_id === user.id)) return;
        need(members.length < p.size, 409, "That party is full.");
        await leave(q, user.id);
        await q.query("insert into party_members(user_id, party_id) values ($1,$2)", [user.id, p.id]);
        await q.query("delete from invites where party_id = $1 and user_id = $2", [p.id, user.id]);
      });
      return {};
    },

    "POST /v1/party/ready": async ({ user, body }) => {
      const r = await db.query("update party_members set ready = $2 where user_id = $1 returning 1", [user.id, body.ready === true]);
      need(r.rows.length, 409, "You aren't in a party.");
      return {};
    },

    "POST /v1/party/invite": async ({ user, body }) => {
      const m = await one(db, "select party_id from party_members where user_id = $1", [user.id]);
      need(m, 409, "Create a party first.");
      const f = await findUser(db, body.username);
      const pals = f && (await one(db, `select 1 from friends where accepted and ((user_id=$1 and friend_id=$2) or (user_id=$2 and friend_id=$1))`, [user.id, f.id]));
      need(pals, 403, "You can only invite friends.");
      await db.query(`insert into invites(party_id, user_id, from_id) values ($1,$2,$3)
        on conflict (party_id, user_id) do update set created_at = now(), from_id = excluded.from_id`, [m.party_id, f.id, user.id]);
      return {};
    },

    "POST /v1/party/start": async ({ user }) => {
      await db.tx(async (q) => {
        const p = await one(q, "select * from parties where host_id = $1 and id = (select party_id from party_members where user_id = $1) for update", [user.id]);
        need(p, 403, "Only the host can start.");
        const waiting = await one(q, "select 1 from party_members where party_id = $1 and not ready and user_id <> $2", [p.id, user.id]);
        need(!waiting, 409, "Someone isn't ready yet.");
        await begin(q, p.id);
      });
      return {};
    },

    "POST /v1/party/leave": async ({ user }) => {
      await db.tx((q) => leave(q, user.id));
      return {};
    },

    "POST /v1/matchmaking/join": async ({ user, body }) => {
      need(Object.hasOwn(SIZES, body.mode), 400, "Choose solo, duo or squad.");
      await db.tx(async (q) => {
        await leave(q, user.id);
        const open = body.mode === "solo" ? null : await one(q, `select p.* from parties p
          where p.mode = $1 and p.searching and p.match_id is null
            and (select count(*) from party_members m where m.party_id = p.id) < p.size
            and exists (select 1 from party_members m join users u on u.id = m.user_id where m.party_id = p.id and u.last_seen > now() - interval '30 seconds')
          order by p.created_at limit 1 for update skip locked`, [body.mode]);
        const p = open ?? (await newParty(q, user.id, body.mode, true));
        if (open) await q.query("insert into party_members(user_id, party_id, ready) values ($1,$2,true)", [user.id, p.id]);
        const n = await one(q, "select count(*)::int as n from party_members where party_id = $1", [p.id]);
        if (n.n >= p.size) await begin(q, p.id);
      });
      return {};
    },
  };
  const open = new Set(["GET /v1/health", "POST /v1/auth/register", "POST /v1/auth/login"]);

  async function readBody(req) {
    if (req.method === "GET") return {};
    if (req.body !== undefined) return typeof req.body === "string" ? JSON.parse(req.body || "{}") : req.body ?? {};
    const parts = [];
    let size = 0;
    for await (const c of req) {
      size += c.length;
      need(size <= 256 * 1024, 413, "That request is too large.");
      parts.push(c);
    }
    try {
      return JSON.parse(Buffer.concat(parts).toString() || "{}") ?? {};
    } catch {
      throw new Fail(400, "That request isn't valid JSON.");
    }
  }

  return async function handle(req, res) {
    let status = 200, out;
    try {
      const key = `${req.method} ${new URL(req.url, "http://x").pathname}`;
      const route = Object.hasOwn(routes, key) ? routes[key] : null;
      need(route, 404, "Not found.");
      const user = open.has(key) ? null : await auth(req);
      const ip = (process.env.VERCEL ? req.headers["x-real-ip"] : null) ?? req.socket?.remoteAddress ?? "local";
      out = await route({ user, body: await readBody(req), ip });
    } catch (e) {
      status = e instanceof Fail ? e.status : 500;
      out = { error: e instanceof Fail ? e.message : "The service had a problem. Try again shortly." };
      if (status === 500) console.error(e);
    }
    res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
    res.end(JSON.stringify(out));
  };
}
