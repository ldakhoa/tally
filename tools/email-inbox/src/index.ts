import { DurableObject } from "cloudflare:workers";
import { boundedJSON } from "../../worker-http.ts";

const ALERT_TTL = 7 * 86_400_000;

export interface Env {
  INBOX: DurableObjectNamespace<EmailInbox>;
  /** Shared bearer secret set via `wrangler secret put INBOX_SECRET`. */
  INBOX_SECRET: string;
  /** Separate write-only credential for the forwarding script. */
  INBOX_INGEST_SECRET?: string;
}

export interface BankAlertItem {
  id: string;
  subject: string;
  sender: string;
  body: string;
  member: string;
  receivedAt: string;
}

/**
 * SQLite-backed Durable Object holding pending bank alert emails until Tally iOS pulls
 * and acknowledges them (privacy-first: ack deletes items immediately).
 */
export class EmailInbox extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.blockConcurrencyWhile(async () => {
      ctx.storage.sql.exec(`
        CREATE TABLE IF NOT EXISTS alerts (
          id TEXT PRIMARY KEY,
          subject TEXT NOT NULL,
          sender TEXT NOT NULL,
          body TEXT NOT NULL,
          member TEXT NOT NULL,
          received_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS seen_ids (
          id TEXT PRIMARY KEY,
          seen_at TEXT NOT NULL
        );
      `);
      const columns = ctx.storage.sql.exec("PRAGMA table_info(alerts)").toArray();
      if (!columns.some(column => column.name === "expires_at")) {
        ctx.storage.sql.exec("ALTER TABLE alerts ADD COLUMN expires_at INTEGER NOT NULL DEFAULT 0");
        ctx.storage.sql.exec("UPDATE alerts SET expires_at = ?", Date.now() + ALERT_TTL);
      }
      await this.schedulePurge();
    });
  }

  async enqueue(item: BankAlertItem, force = false): Promise<{ accepted: boolean; duplicate: boolean }> {
    if (!force) {
      const existing = this.ctx.storage.sql
        .exec("SELECT 1 FROM seen_ids WHERE id = ? LIMIT 1", item.id)
        .toArray();
      if (existing.length > 0) {
        return { accepted: false, duplicate: true };
      }
    }

    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO alerts (id, subject, sender, body, member, received_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
      item.id,
      item.subject.slice(0, 300),
      item.sender.slice(0, 200),
      item.body.slice(0, 8000),
      item.member.slice(0, 80),
      item.receivedAt,
      Date.now() + ALERT_TTL
    );
    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO seen_ids (id, seen_at) VALUES (?, ?)",
      item.id,
      item.receivedAt
    );

    // Keep seen_ids bounded (latest 2000 message IDs)
    this.ctx.storage.sql.exec(`
      DELETE FROM seen_ids WHERE id NOT IN (
        SELECT id FROM seen_ids ORDER BY seen_at DESC LIMIT 2000
      )
    `);
    this.ctx.storage.sql.exec("DELETE FROM alerts WHERE id IN (SELECT id FROM alerts ORDER BY expires_at DESC LIMIT -1 OFFSET 2000)");
    await this.schedulePurge();
    return { accepted: true, duplicate: false };
  }

  private async schedulePurge(): Promise<void> {
    const next = this.ctx.storage.sql.exec("SELECT MIN(expires_at) AS next FROM alerts").one().next;
    if (typeof next === "number") await this.ctx.storage.setAlarm(next);
  }

  async alarm(): Promise<void> {
    this.ctx.storage.sql.exec("DELETE FROM alerts WHERE expires_at <= ?", Date.now());
    await this.schedulePurge();
  }

  async list(limit = 50): Promise<BankAlertItem[]> {
    const rows = this.ctx.storage.sql
      .exec(
        "SELECT id, subject, sender, body, member, received_at FROM alerts WHERE expires_at > ? ORDER BY received_at ASC LIMIT ?",
        Date.now(),
        Math.min(Math.max(limit, 1), 100)
      )
      .toArray();
    return rows.map((row) => ({
      id: String(row.id),
      subject: String(row.subject),
      sender: String(row.sender),
      body: String(row.body),
      member: String(row.member),
      receivedAt: String(row.received_at),
    }));
  }

  async ack(ids: string[]): Promise<number> {
    let removed = 0;
    for (const id of ids) {
      if (typeof id !== "string" || !id) continue;
      const cursor = this.ctx.storage.sql.exec("DELETE FROM alerts WHERE id = ?", id);
      removed += cursor.rowsWritten;
    }
    return removed;
  }
}

async function constantTimeEqual(a: string, b: string): Promise<boolean> {
  const enc = new TextEncoder();
  const ha = await crypto.subtle.digest("SHA-256", enc.encode(a));
  const hb = await crypto.subtle.digest("SHA-256", enc.encode(b));
  const va = new Uint8Array(ha);
  const vb = new Uint8Array(hb);
  let diff = 0;
  for (let i = 0; i < va.length; i++) diff |= va[i] ^ vb[i];
  return diff === 0;
}

async function isAuthorized(request: Request, secret: string | undefined): Promise<boolean> {
  const expected = secret?.trim() ?? "";
  if (!expected) return false;
  const auth = request.headers.get("authorization") ?? "";
  if (!auth.toLowerCase().startsWith("bearer ")) return false;
  const token = auth.slice(7).trim();
  return token.length > 0 && constantTimeEqual(token, expected);
}

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

function normalizedDate(input: string | undefined): string {
  const date = new Date(input ?? "");
  return Number.isFinite(date.getTime()) ? date.toISOString() : new Date().toISOString();
}

function getInboxStub(env: Env): DurableObjectStub<EmailInbox> {
  const id = env.INBOX.idFromName("household-default");
  return env.INBOX.get(id);
}

export default {
  /**
   * HTTPS API for Google Apps Script (`POST /v1/ingest`) and Tally iOS (`GET /v1/inbox`, `POST /v1/ack`).
   */
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "GET" && url.pathname === "/v1/health") {
      return json({ ok: true, service: "tally-email-inbox" });
    }

    const ingest = request.method === "POST" && url.pathname === "/v1/ingest";
    const secret = ingest ? env.INBOX_INGEST_SECRET ?? env.INBOX_SECRET : env.INBOX_SECRET;
    if (!(await isAuthorized(request, secret))) {
      return json({ error: "unauthorized" }, 401);
    }

    const stub = getInboxStub(env);

    if (ingest) {
      const payload = await boundedJSON(request, 48_000) as (Partial<BankAlertItem> & { force?: boolean }) | null;
      if (!payload || typeof payload !== "object" || Array.isArray(payload) ||
          [payload.id, payload.subject, payload.sender, payload.body, payload.member, payload.receivedAt].some(
            value => value !== undefined && typeof value !== "string"
          ) || (!payload.body?.trim() && !payload.subject?.trim())) {
        return json({ error: "missing subject or body" }, 400);
      }
      const item: BankAlertItem = {
        id: payload.id?.trim().slice(0, 200) || crypto.randomUUID(),
        subject: payload.subject?.trim() || "Bank Alert",
        sender: payload.sender?.trim() || "",
        body: payload.body?.trim() || payload.subject?.trim() || "",
        member: payload.member?.trim() || "",
        receivedAt: normalizedDate(payload.receivedAt),
      };
      const result = await stub.enqueue(item);
      return json({ ok: true, id: item.id, ...result });
    }

    if (request.method === "GET" && url.pathname === "/v1/inbox") {
      const items = await stub.list(50);
      return json({ items });
    }

    if (request.method === "POST" && url.pathname === "/v1/ack") {
      const payload = await boundedJSON(request, 24_000) as { ids?: string[] } | null;
      if (!Array.isArray(payload?.ids) || payload.ids.length > 100) return json({ error: "invalid ids" }, 400);
      const ids = payload.ids;
      const removed = await stub.ack(ids);
      return json({ ok: true, removed });
    }

    return json({ error: "not_found" }, 404);
  },
};
