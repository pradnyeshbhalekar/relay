// Needs `npm run dev` in another window. Node's own WebSocket can't set headers, so this uses ws.
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import test from "node:test";
import WebSocket from "ws";

const url = process.env.RELAY_URL ?? "ws://127.0.0.1:8787/v1/link";

function join(role, key) {
  const socket = new WebSocket(url, { headers: { "Relay-Key": key, "Relay-Role": role } });
  const inbox = [], waiting = [];
  const put = (item) => (waiting.length ? waiting.shift()(item) : inbox.push(item));
  socket.on("message", (data, isBinary) => put(isBinary ? data : data.toString()));
  // The message that says goodbye. The connection under it can take longer to go.
  socket.on("open", () => socket._receiver.on("conclude", (code) => put({ code })));
  socket.on("unexpected-response", (_, response) => { put({ status: response.statusCode }); });
  socket.on("error", () => {});
  return {
    socket,
    next: (ms = 3000) => inbox.length ? Promise.resolve(inbox.shift()) : new Promise((done, fail) => {
      const timer = setTimeout(() => fail(new Error("nothing came")), ms);
      waiting.push((item) => { clearTimeout(timer); done(item); });
    }),
    quiet: async (ms = 300) => { await new Promise((r) => setTimeout(r, ms)); assert.deepEqual(inbox, []); },
  };
}
const key = () => randomBytes(32).toString("hex");
const number = (message) => Number(/^open:(\d+)$/.exec(message)[1]);
async function pair(k = key()) {
  const phone = join("phone", k);
  await new Promise((r) => phone.socket.on("open", r));
  const mac = join("mac", k);
  const n = number(await phone.next());
  assert.equal(number(await mac.next()), n);
  return { phone, mac, n, k };
}
test.after(() => setTimeout(() => process.exit(), 100).unref());
const close = (...all) => all.forEach((one) => one.socket.terminate());

test("data passes both ways", async () => {
  const { phone, mac, n } = await pair();
  mac.socket.send(Buffer.from([n, 1, 2])); assert.deepEqual([...await phone.next()], [n, 1, 2]);
  const big = Buffer.concat([Buffer.from([n]), randomBytes(65_536)]);
  phone.socket.send(big); assert.ok(big.equals(await mac.next()));
  close(phone, mac);
});

test("a wrong key gets another room, and no key gets nothing", async () => {
  const { phone, mac, n } = await pair();
  const stranger = join("mac", key());
  await new Promise((r) => stranger.socket.on("open", r));
  stranger.socket.send(Buffer.from([n, 9]));
  await phone.quiet(); await stranger.quiet();
  assert.deepEqual(await join("mac", "nonsense").next(), { status: 401 });
  assert.deepEqual(await join("other", key()).next(), { status: 401 });
  close(phone, mac, stranger);
});

test("leaving and coming back starts a new session, without old data", async () => {
  const { phone, mac, n, k } = await pair();
  mac.socket.close(); assert.equal(await phone.next(), "closed");
  const again = join("mac", k);
  const m = number(await again.next()); assert.notEqual(m, n);
  assert.equal(number(await phone.next()), m);
  phone.socket.send(Buffer.from([n, 7])); await again.quiet();
  phone.socket.send(Buffer.from([m, 8])); assert.deepEqual([...await again.next()], [m, 8]);
  close(phone, again);
});

test("a new phone connection replaces the old one", async () => {
  const { phone, mac, n, k } = await pair();
  const again = join("phone", k);
  assert.deepEqual(await phone.next(), { code: 4000 });
  const m = number(await again.next());
  assert.equal(number(await mac.next()), m); assert.notEqual(m, n);
  await mac.quiet();
  close(again, mac);
});

test("a ping is answered, and not passed on", async () => {
  const { phone, mac } = await pair();
  phone.socket.send("ping"); assert.equal(await phone.next(), "pong"); await mac.quiet();
  close(phone, mac);
});

test("either side can start over", async () => {
  const { phone, mac, n } = await pair();
  mac.socket.send("reset");
  const m = number(await mac.next()); assert.notEqual(m, n); assert.equal(number(await phone.next()), m);
  close(phone, mac);
});

test("too much data ends the connection", async () => {
  const { phone, mac, n } = await pair();
  const piece = Buffer.concat([Buffer.from([n]), randomBytes(65_536)]);
  for (let i = 0; i < 140; i++) phone.socket.send(piece);
  let item; do item = await phone.next(); while (!item.code);
  assert.equal(item.code, 1008);
  do item = await mac.next(); while (typeof item !== "string");
  assert.equal(item, "closed");
  close(phone, mac);
});
