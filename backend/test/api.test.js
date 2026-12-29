import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { createServer } from "node:http";
import { after, before, test } from "node:test";
import { createApp } from "../src/app.js";
import { connectLocal, migrate } from "../src/db.js";

const secret = "test-secret-0123456789";
let db, srv, base;
before(async () => {
  db = await connectLocal();
  await migrate(db);
  srv = createServer(createApp({ db, secret, servers: ["10.0.0.1:24680"] }));
  await new Promise((r) => srv.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${srv.address().port}`;
});
after(async () => {
  srv.close();
  await db.close();
});
const call = async (method, path, body, token) => {
  const r = await fetch(base + path, { method, headers: { "Content-Type": "application/json", ...(token && { Authorization: `Bearer ${token}` }) }, body: body && JSON.stringify(body) });
  return { status: r.status, ...(await r.json()) };
};
const user = async (n) => {
  // Every test user shares one address; the sign-up limit has its own test.
  await db.query("delete from attempts where key like 'reg:%'");
  const r = await call("POST", "/v1/auth/register", { username: n, password: "correct horse" });
  assert.equal(r.status, 200, r.error);
  return { name: n, token: r.token, post: (p, b = {}) => call("POST", p, b, r.token), state: () => call("GET", "/v1/state", null, r.token) };
};

test("accounts: register, duplicate, login, wrong password, no token", async () => {
  await user("Ada");
  assert.equal((await call("POST", "/v1/auth/register", { username: "ADA", password: "correct horse" })).status, 409);
  assert.equal((await call("POST", "/v1/auth/register", { username: "x", password: "correct horse" })).status, 400);
  assert.equal((await call("POST", "/v1/auth/login", { username: "ada", password: "correct horse" })).status, 200);
  assert.equal((await call("POST", "/v1/auth/login", { username: "ada", password: "nope nope" })).status, 403);
  assert.equal((await call("GET", "/v1/state")).status, 401);
  assert.equal((await call("GET", "/v1/constructor")).status, 404);
});

test("login is throttled", async () => {
  let last;
  for (let i = 0; i < 9; i++) last = await call("POST", "/v1/auth/login", { username: "ghost", password: "whatever1" });
  assert.equal(last.status, 429);
});

test("profiles round-trip and reject nonsense", async () => {
  const u = await user("Saver");
  assert.equal((await call("PUT", "/v1/profile", { version: 1, cash: 1234, xp: 50, found: ["pier"] }, u.token)).status, 200);
  assert.equal((await call("POST", "/v1/auth/login", { username: "saver", password: "correct horse" })).profile.cash, 1234);
  assert.equal((await call("PUT", "/v1/profile", { version: 1, cash: -5, xp: 0 }, u.token)).status, 400);
});

test("friends then invite then private duo starts with a valid ticket", async () => {
  const a = await user("Host"), b = await user("Guest"), c = await user("Third");
  await a.post("/v1/friends/add", { username: "guest" });
  assert.equal((await b.state()).friends[0].status, "incoming");
  await b.post("/v1/friends/add", { username: "host" });
  assert.equal((await a.state()).friends[0].status, "friend");
  const { code } = await a.post("/v1/party/create", { mode: "duo" });
  assert.match(code, /^[A-Z2-9]{6}$/);
  assert.equal((await a.post("/v1/party/invite", { username: "third" })).status, 403);
  assert.equal((await a.post("/v1/party/invite", { username: "guest" })).status, 200);
  assert.equal((await b.state()).invites[0].code, code);
  assert.equal((await b.post("/v1/party/join", { code: code.toLowerCase() })).status, 200);
  assert.equal((await c.post("/v1/party/join", { code })).status, 409);
  assert.equal((await a.post("/v1/party/start")).status, 409);
  await b.post("/v1/party/ready", { ready: true });
  assert.equal((await b.post("/v1/party/start")).status, 403);
  assert.equal((await a.post("/v1/party/start")).status, 200);
  const [pa, pb] = [(await a.state()).party, (await b.state()).party];
  assert.equal(pa.match.id, pb.match.id);
  const [body, sig] = pb.match.ticket.split(".");
  assert.equal(sig, createHmac("sha256", secret).update(body).digest("hex"));
  assert.equal(JSON.parse(Buffer.from(body, "base64url")).name, "Guest");
});

test("host leaving hands the party over", async () => {
  const a = await user("Leaver"), b = await user("Stayer");
  const { code } = await a.post("/v1/party/create", { mode: "squad" });
  await b.post("/v1/party/join", { code });
  await a.post("/v1/party/leave");
  assert.equal((await b.state()).party.host, "Stayer");
});

test("only one of two racers gets the last slot", async () => {
  const a = await user("RaceHost"), b = await user("RaceOne"), c = await user("RaceTwo");
  const { code } = await a.post("/v1/party/create", { mode: "duo" });
  const r = await Promise.all([b, c].map((u) => u.post("/v1/party/join", { code })));
  assert.deepEqual(r.map((x) => x.status).sort(), [200, 409]);
});

test("matchmaking pairs strangers; solo starts at once", async () => {
  const a = await user("Mm1"), b = await user("Mm2"), s = await user("Alone");
  await a.post("/v1/matchmaking/join", { mode: "duo" });
  assert.equal((await a.state()).party.match, undefined);
  await b.post("/v1/matchmaking/join", { mode: "duo" });
  assert.equal((await a.state()).party.match.id, (await b.state()).party.match.id);
  await s.post("/v1/matchmaking/join", { mode: "solo" });
  assert.ok((await s.state()).party.match);
});

test("sign-ups are limited per address", async () => {
  await user("Limit0");
  let last;
  for (let i = 1; i <= 10; i++) last = await call("POST", "/v1/auth/register", { username: `Limit${i}`, password: "correct horse" });
  assert.equal(last.status, 429);
});
