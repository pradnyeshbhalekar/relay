import { DurableObject } from "cloudflare:workers";

/**
 * Joins a phone and the Mac it's paired with when they aren't on the same network.
 *
 * What passes through is the same TLS connection they use at home, so this can't read it. Nothing is
 * stored or logged. Both show a key made from their pairing. The room's name is a hash of it, so only
 * they can get in, and even then the phone and the Mac still check each other.
 *
 * Messages to the phone and Mac: "open:N" when both are here, and "closed" when one leaves. Each piece
 * of data starts with the byte N, so a late piece of an old connection can't end up in a new one.
 */
export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/v1/link") return new Response("Not found", { status: 404 });
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") return new Response("WebSocket only", { status: 426 });
    const role = request.headers.get("Relay-Role");
    const key = request.headers.get("Relay-Key")?.match(/^[0-9a-f]{64}$/)?.[0];
    if (!key || !["phone", "mac"].includes(role)) return new Response("Not allowed", { status: 401 });
    const address = request.headers.get("CF-Connecting-IP") ?? "local";
    if (!(await env.CONNECTS.limit({ key: address })).success) return new Response("Too many tries", { status: 429 });
    const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(key));
    const room = [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, "0")).join("");
    return env.ROOMS.get(env.ROOMS.idFromName(room)).fetch(request);
  },
};

const MAX_PIECE = 65_537;
/** How much can pass at once, and how fast that fills up again. Plenty for texts, too little for big files. */
const BURST = 8_000_000;
const PER_SECOND = 50_000;

export class Room extends DurableObject {
  // Forgotten while nothing happens, which only makes it more generous.
  allowance = BURST;
  counted = Date.now();

  constructor(ctx, env) {
    super(ctx, env);
    // Answered without waking this up, so checking the connection is free.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(request) {
    const role = request.headers.get("Relay-Role");
    const { 0: client, 1: server } = new WebSocketPair();
    // A phone that changed networks comes back before its old connection is known to be gone.
    for (const old of this.ctx.getWebSockets(role)) this.end(old, 4000, "Replaced");
    this.ctx.acceptWebSocket(server, [role]);
    this.begin(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(from, message) {
    const me = from.deserializeAttachment();
    if (me?.ended) return;
    // One of them wants to start over, because its own part of the connection ended.
    if (message === "reset") return this.begin(from);
    if (typeof message === "string") return;
    if (message.byteLength > MAX_PIECE || !this.allows(message.byteLength)) {
      this.end(from, 1008, "Too much data");
      return this.left(from);
    }
    if (me?.session === undefined || new Uint8Array(message, 0, 1)[0] !== me.session) return;
    this.other(from)?.send(message);
  }

  webSocketClose(socket) { this.gone(socket); }
  webSocketError(socket) { this.gone(socket); }

  gone(socket) {
    // A replaced one leaving says nothing about the new one.
    const wasEnded = socket.deserializeAttachment()?.ended;
    // Also needed then, because the connection only closes once both sides have said so.
    this.end(socket, 1000, "");
    if (wasEnded) return;
    this.left(socket);
  }

  left(socket) {
    const other = this.other(socket);
    if (!other) return;
    other.serializeAttachment({ last: other.deserializeAttachment()?.last });
    other.send("closed");
  }

  /** Starts a new session if both are here. */
  begin(socket) {
    const other = this.other(socket);
    const last = other?.deserializeAttachment()?.last ?? socket.deserializeAttachment()?.last ?? -1;
    if (!other) return socket.serializeAttachment({ last });
    const session = (last + 1) % 256;
    for (const one of [socket, other]) {
      one.serializeAttachment({ session, last: session });
      one.send(`open:${session}`);
    }
  }

  end(socket, code, reason) {
    socket.serializeAttachment({ ended: true });
    try { socket.close(code, reason); } catch {}
  }

  other(socket) {
    const role = this.ctx.getTags(socket)[0] === "mac" ? "phone" : "mac";
    return this.ctx.getWebSockets(role).find((one) => !one.deserializeAttachment()?.ended);
  }

  allows(size) {
    const now = Date.now();
    this.allowance = Math.min(BURST, this.allowance + ((now - this.counted) / 1000) * PER_SECOND);
    this.counted = now;
    if (size > this.allowance) return false;
    this.allowance -= size;
    return true;
  }
}
