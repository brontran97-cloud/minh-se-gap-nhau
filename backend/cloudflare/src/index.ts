import { DurableObject } from "cloudflare:workers";
import { isTokenVersionCurrent } from "./auth-version";
import { isValidIanaTimeZone, localDateTimeMatchesInstant } from "./datetime-validation";
import { hashPassword, needsPasswordRehash, verifyPassword } from "./password-hasher";
import { readPrivateMedia } from "./media-access";
import { enforceIdentityRateLimit, enforceRequestRateLimit, type RateLimitBinding } from "./rate-limit";
import {
  enqueueMediaCleanup,
  enqueueProfileMediaCleanup,
  processCleanupJob,
  processCleanupJobs,
  processMediaCleanupJob,
  processProfileMediaCleanupJob,
  processProfileMediaCleanupJobs,
  type MediaCleanupEnvironment
} from "./media-cleanup";

interface Env extends MediaCleanupEnvironment {
  REALTIME: DurableObjectNamespace<CoupleRealtimeRoom>;
  AUTH_IP_LIMITER: RateLimitBinding;
  AUTH_IDENTITY_LIMITER: RateLimitBinding;
  JWT_SECRET: string;
  APPLE_CLIENT_ID?: string;
  GOOGLE_CLIENT_ID?: string;
  GOOGLE_CLIENT_SECRET?: string;
  GOOGLE_REDIRECT_URI?: string;
  EMAIL?: { send(message: { from: string; to: string; subject: string; text: string; html: string }): Promise<{ messageId: string }> };
  EMAIL_FROM?: string;
  APP_ORIGIN?: string;
}

interface AuthUser {
  id: string;
  email: string;
  auth_version?: number;
}

interface JwtClaims {
  sub: string;
  email: string;
  iss: string;
  aud: string;
  iat: number;
  exp: number;
  auth_version?: number;
}

interface CoupleRow {
  couple_id: string;
  member_count: number;
}

interface MomentUploadIntent {
  key: string;
  momentId: string;
  createdAt: number;
}

const ACCESS_TOKEN_SECONDS = 15 * 60;
const REFRESH_TOKEN_SECONDS = 60 * 60 * 24 * 30;
const MAX_IMAGE_BYTES = 5 * 1024 * 1024;
const ISSUER = "minh-se-gap-nhau";
const DUMMY_PASSWORD_HASH = "pbkdf2-sha256$600000$oVsvyNBHmjFM5WK3CPnTIg$NwqzUf_s_XIB9XSrOTJR0J0wZfA9IWaTsVlA0ZsjiRY";

export class CoupleRealtimeRoom extends DurableObject<Env> {
  private serial: Promise<void> = Promise.resolve();

  private runExclusive<T>(operation: () => Promise<T>): Promise<T> {
    const result = this.serial.then(operation, operation);
    this.serial = result.then(() => undefined, () => undefined);
    return result;
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    if (request.method === "POST" && url.pathname === "/publish") {
      const payload = await request.json<{ type: string; coupleId: string; actorId: string; createdAt: string }>();
      this.broadcast(payload);
      return Response.json({ delivered: true });
    }

    // These internal routes are reachable only through the Worker binding, never as public routes.
    if (request.method === "POST" && url.pathname === "/internal/moments/create") {
      return this.runExclusive(() => this.createMoment(request));
    }
    if (request.method === "POST" && url.pathname.startsWith("/internal/moments/delete/")) {
      const momentId = url.pathname.split("/").pop() ?? "";
      return this.runExclusive(() => this.deleteMoment(momentId, request));
    }
    if (request.method === "POST" && url.pathname === "/internal/couple/close") {
      return this.runExclusive(() => this.closeCouple(request));
    }
    if (request.method === "POST" && url.pathname === "/internal/couple/reopen") {
      return this.runExclusive(() => this.reopenCouple(request));
    }

    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("WebSocket upgrade required", { status: 426 });
    }

    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1]);
    pair[1].send(JSON.stringify({ type: "connected", at: new Date().toISOString() }));
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async alarm(): Promise<void> {
    await this.runExclusive(async () => {
      const intents = await this.ctx.storage.list<MomentUploadIntent>({ prefix: "upload:" });
      let retryRequired = false;
      for (const [intentKey, intent] of intents) {
        try {
          const committed = await this.env.DB.prepare(
            "SELECT 1 FROM moments WHERE id=? AND storage_key=?"
          ).bind(intent.momentId, intent.key).first();
          if (!committed) await this.env.MEDIA.delete(intent.key);
          await this.ctx.storage.delete(intentKey);
        } catch (error) {
          retryRequired = true;
          console.error(JSON.stringify({
            level: "error",
            event: "moment_upload_intent_recovery_failed",
            momentId: intent.momentId,
            error: String(error)
          }));
        }
      }
      const remaining = await this.ctx.storage.list<MomentUploadIntent>({ prefix: "upload:" });
      if (retryRequired || remaining.size > 0) {
        await this.ctx.storage.setAlarm(Date.now() + 60_000);
      }
    });
  }

  private broadcast(payload: { type: string; coupleId: string; actorId: string; createdAt: string }): void {
    const message = JSON.stringify(payload);
    for (const socket of this.ctx.getWebSockets()) {
      try { socket.send(message); } catch { socket.close(1011, "delivery_failed"); }
    }
  }

  private async createMoment(request: Request): Promise<Response> {
    const coupleId = request.headers.get("X-Couple-Id") ?? "";
    const actorId = request.headers.get("X-Actor-Id") ?? "";
    const contentType = request.headers.get("Content-Type") ?? "";
    const caption = request.headers.get("X-Moment-Caption");
    const placeLabel = request.headers.get("X-Moment-Place");
    const locationShared = request.headers.get("X-Location-Shared") === "true";
    if (!validUUID(coupleId) || !validUUID(actorId)) return json({ error: "invalid_request" }, 400);
    if (await this.isClosed()) return json({ error: "couple_unavailable" }, 409);
    const membership = await this.env.DB.prepare(
      "SELECT 1 FROM couple_members WHERE couple_id=? AND user_id=? AND is_active=1"
    ).bind(coupleId, actorId).first();
    if (!membership) return json({ error: "couple_required" }, 409);
    const bytes = await readLimitedBody(request, MAX_IMAGE_BYTES);
    if (!bytes || bytes.byteLength === 0 || !isValidImageBytes(new Uint8Array(bytes), contentType)) {
      return json({ error: "invalid_image_content" }, 415);
    }
    const momentId = crypto.randomUUID();
    const key = "moments/" + coupleId + "/" + momentId + extensionFor(contentType);
    const intentKey = "upload:" + momentId;
    const now = new Date().toISOString();
    // Durable write-ahead intent closes the R2/D1 crash window.
    await this.ctx.storage.put<MomentUploadIntent>(intentKey, { key, momentId, createdAt: Date.now() });
    try {
      await this.ctx.storage.setAlarm(Date.now() + 60_000);
      await this.env.MEDIA.put(key, bytes, {
        httpMetadata: { contentType },
        customMetadata: { coupleId, authorId: actorId, momentId }
      });
      await this.env.DB.prepare(
        "INSERT INTO moments (id,couple_id,author_user_id,storage_key,content_type,caption,place_label,location_shared,created_at) VALUES (?,?,?,?,?,?,?,?,?)"
      ).bind(momentId, coupleId, actorId, key, contentType, caption, locationShared ? placeLabel : null, locationShared ? 1 : 0, now).run();
    } catch (error) {
      try {
        await this.env.MEDIA.delete(key);
        await this.ctx.storage.delete(intentKey);
      } catch (cleanupError) {
        try { await enqueueMediaCleanup(this.env, key, coupleId, actorId); } catch { /* Durable Object intent remains the fallback queue. */ }
        await this.ctx.storage.setAlarm(Date.now() + 60_000);
        console.error(JSON.stringify({ level: "error", event: "moment_upload_compensation_queued", momentId, error: String(cleanupError) }));
      }
      throw error;
    }
    // A stale intent is safe: alarm recovery checks D1 before touching the object.
    try {
      await this.ctx.storage.delete(intentKey);
    } catch (error) {
      await this.ctx.storage.setAlarm(Date.now() + 60_000);
      console.error(JSON.stringify({ level: "warn", event: "moment_upload_intent_finalize_deferred", momentId, error: String(error) }));
    }
    this.broadcast({ type: "moment_created", coupleId, actorId, createdAt: now });
    return json({
      id: momentId, author_user_id: actorId, storage_key: key, caption,
      place_label: locationShared ? placeLabel : null, location_shared: locationShared, created_at: now
    }, 201);
  }

  private async deleteMoment(momentId: string, request: Request): Promise<Response> {
    const coupleId = request.headers.get("X-Couple-Id") ?? "";
    const actorId = request.headers.get("X-Actor-Id") ?? "";
    if (!validUUID(momentId) || !validUUID(coupleId) || !validUUID(actorId)) return json({ error: "invalid_request" }, 400);
    if (await this.isClosed()) return json({ error: "couple_unavailable" }, 409);
    const membership = await this.env.DB.prepare(
      "SELECT 1 FROM couple_members WHERE couple_id=? AND user_id=? AND is_active=1"
    ).bind(coupleId, actorId).first();
    if (!membership) return json({ error: "couple_required" }, 409);
    const moment = await this.env.DB.prepare(
      "SELECT storage_key FROM moments WHERE id=? AND couple_id=? AND author_user_id=? AND deleted_at IS NULL"
    ).bind(momentId, coupleId, actorId).first<{ storage_key: string }>();
    if (!moment) return json({ error: "moment_not_found" }, 404);
    const now = new Date().toISOString();
    const jobId = crypto.randomUUID();
    await this.env.DB.batch([
      this.env.DB.prepare("UPDATE moments SET deleted_at=? WHERE id=? AND couple_id=? AND author_user_id=? AND deleted_at IS NULL")
        .bind(now, momentId, coupleId, actorId),
      this.env.DB.prepare("INSERT INTO media_cleanup_jobs (id,couple_id,object_key,requested_by,status,created_at,updated_at) VALUES (?,?,?,?,'pending',?,?)")
        .bind(jobId, coupleId, moment.storage_key, actorId, now, now)
    ]);
    const complete = await processMediaCleanupJob(this.env, jobId);
    this.broadcast({ type: "moment_deleted", coupleId, actorId, createdAt: now });
    return json({ deleted: true, media_cleanup_complete: complete, cleanup_job_id: jobId }, complete ? 200 : 202);
  }

  private async closeCouple(request: Request): Promise<Response> {
    const coupleId = request.headers.get("X-Couple-Id") ?? "";
    const actorId = request.headers.get("X-Actor-Id") ?? "";
    if (!validUUID(coupleId) || !validUUID(actorId)) return json({ error: "invalid_request" }, 400);
    if (await this.isClosed()) return json({ error: "couple_already_closing" }, 409);
    const membership = await this.env.DB.prepare(
      "SELECT 1 FROM couple_members WHERE couple_id=? AND user_id=? AND is_active=1"
    ).bind(coupleId, actorId).first();
    if (!membership) return json({ error: "couple_required" }, 409);
    await this.ctx.storage.put("closed", true);
    await this.ctx.storage.put("closed_at", Date.now());
    await this.ctx.storage.put("couple_id", coupleId);
    return json({ closed: true });
  }

  private async reopenCouple(request: Request): Promise<Response> {
    const coupleId = request.headers.get("X-Couple-Id") ?? "";
    if (!validUUID(coupleId)) return json({ error: "invalid_request" }, 400);
    const active = await this.env.DB.prepare(
      "SELECT 1 FROM couple_members WHERE couple_id=? AND is_active=1 LIMIT 1"
    ).bind(coupleId).first();
    if (active) {
      await this.ctx.storage.delete("closed");
      await this.ctx.storage.delete("closed_at");
      await this.ctx.storage.delete("couple_id");
    }
    return json({ reopened: Boolean(active) });
  }

  private async isClosed(): Promise<boolean> {
    if (!(await this.ctx.storage.get<boolean>("closed"))) return false;
    const closedAt = await this.ctx.storage.get<number>("closed_at") ?? Date.now();
    if (Date.now() - closedAt < 5 * 60_000) return true;
    // Recover a stale close gate only if the unlink transaction never removed membership.
    const coupleId = await this.ctx.storage.get<string>("couple_id");
    if (!coupleId) return true;
    const active = await this.env.DB.prepare(
      "SELECT 1 FROM couple_members WHERE is_active=1 AND couple_id=? LIMIT 1"
    ).bind(coupleId).first();
    if (active) {
      await this.ctx.storage.delete("closed");
      await this.ctx.storage.delete("closed_at");
      await this.ctx.storage.delete("couple_id");
      return false;
    }
    return true;
  }

  webSocketMessage(socket: WebSocket, message: string | ArrayBuffer): void {
    if (typeof message !== "string" || message.length > 1024) {
      socket.close(1009, "message_too_large");
      return;
    }
    try {
      const value = JSON.parse(message) as { type?: string };
      if (value.type === "ping") socket.send(JSON.stringify({ type: "pong", at: new Date().toISOString() }));
    } catch {
      socket.close(1007, "invalid_message");
    }
  }

  webSocketClose(socket: WebSocket): void {
    try { socket.close(); } catch { /* Socket is already closed. */ }
  }
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    const cors = corsHeaders(request);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (url.pathname === "/health" && request.method === "GET") {
      return json({ status: "ok", service: "minh-se-gap-nhau-api" }, 200, cors);
    }

    if (url.pathname.startsWith("/v1/auth/")) {
      const clientAddress = request.headers.get("CF-Connecting-IP") ?? "unknown";
      try {
        const allowed = await enforceRequestRateLimit(env.AUTH_IP_LIMITER, url.pathname, clientAddress);
        if (!allowed) return json({ error: "rate_limit_exceeded" }, 429, cors);
      } catch (error) {
        console.error(JSON.stringify({ level: "error", event: "auth_rate_limit_unavailable", path: url.pathname, error: String(error) }));
        return json({ error: "auth_protection_unavailable" }, 503, cors);
      }
    }

    try {
      const response = await route(request, env, ctx, url);
      cors.forEach((value, key) => response.headers.set(key, value));
      return response;
    } catch (error) {
      const message = error instanceof Error ? error.message : "internal_error";
      console.error(JSON.stringify({ level: "error", message, path: url.pathname }));
      return json({ error: publicError(message) }, statusForError(message), cors);
    }
  },

  async scheduled(_event: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(Promise.all([processCleanupJobs(env, 10), pruneExpiredAuthData(env)]).then(() => undefined));
  }
};

async function route(request: Request, env: Env, ctx: ExecutionContext, url: URL): Promise<Response> {
  const path = url.pathname;
  if (path === "/v1/auth/register" && request.method === "POST") return register(request, env);
  if (path === "/v1/auth/login" && request.method === "POST") return login(request, env);
  if (path === "/v1/auth/apple" && request.method === "POST") return signInApple(request, env);
  if (path === "/v1/auth/google/start" && request.method === "GET") return startGoogleOAuth(url, env);
  if (path === "/v1/auth/google/callback" && request.method === "GET") return googleOAuthCallback(url, env);
  if (path === "/v1/auth/google/exchange" && request.method === "POST") return exchangeGoogleOAuth(request, env);
  if (path === "/v1/auth/refresh" && request.method === "POST") return refreshSession(request, env);
  if (path === "/v1/auth/logout" && request.method === "POST") return logout(request, env);
  if (path === "/v1/auth/verify-email" && request.method === "POST") return verifyEmail(request, env);
  if (path === "/v1/auth/password-reset/request" && request.method === "POST") return requestPasswordReset(request, env);
  if (path === "/v1/auth/password-reset/complete" && request.method === "POST") return completePasswordReset(request, env);
  if (path === "/v1/auth/password/update" && request.method === "POST") {
    const user = await requireUser(request, env);
    return updatePassword(request, env, user);
  }

  const user = await requireUser(request, env);
  if (path === "/v1/me" && request.method === "GET") return getProfile(env, user);
  if (path === "/v1/me" && request.method === "PATCH") return saveProfile(request, env, user);
  if (path === "/v1/me/avatar" && request.method === "POST") return uploadProfileAvatar(request, env, user);
  if (path === "/v1/me/avatar" && request.method === "DELETE") return deleteProfileAvatar(env, user);
  if (path === "/v1/me/location" && request.method === "PUT") return saveProfileLocation(request, env, user, ctx);
  if (path === "/v1/me/location" && request.method === "DELETE") return deleteProfileLocation(env, user, ctx);
  if (path === "/v1/couples" && request.method === "POST") return createCouple(env, user);
  if (path === "/v1/couples/me" && request.method === "GET") return currentCouple(env, user);
  if (path === "/v1/couples/me" && request.method === "DELETE") return unlinkCouple(env, user, ctx);
  if (path === "/v1/invitations" && request.method === "POST") return createInvitation(env, user);
  if (path === "/v1/invitations/redeem" && request.method === "POST") return redeemInvitation(request, env, user);
  if (path === "/v1/reunion" && request.method === "GET") return getReunion(env, user);
  if (path === "/v1/reunion" && request.method === "PUT") return saveReunion(request, env, user, ctx);
  if (path === "/v1/relationship" && request.method === "GET") return getRelationship(env, user);
  if (path === "/v1/relationship" && request.method === "PUT") return saveRelationship(request, env, user, ctx);
  if (path === "/v1/history" && request.method === "GET") return getHistory(env, user);
  if (path === "/v1/moments" && request.method === "GET") return getMoments(env, user);
  if (path === "/v1/moments" && request.method === "POST") return createMoment(request, env, user, ctx);
  if (path.startsWith("/v1/moments/") && request.method === "DELETE") return deleteMoment(path.split("/").pop()!, env, user, ctx);
  if (path.startsWith("/v1/media/") && request.method === "GET") return readMedia(decodeURIComponent(path.slice("/v1/media/".length)), env, user);
  if (path === "/v1/realtime" && request.method === "GET") return connectRealtime(request, env, user);
  if (path === "/v1/cleanup/retry" && request.method === "POST") return retryCleanup(env, user);
  return json({ error: "not_found" }, 404);
}

async function register(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ email?: string; password?: string }>(request);
  const email = normalizeEmail(body.email);
  const password = validatePassword(body.password);
  if (!(await enforceIdentityRateLimit(env.AUTH_IDENTITY_LIMITER, "register", email))) {
    return json({ error: "rate_limit_exceeded" }, 429);
  }
  if (!env.EMAIL || !env.EMAIL_FROM) return json({ error: "email_delivery_not_configured" }, 503);
  const existing = await env.DB.prepare("SELECT id FROM users WHERE email = ?").bind(email).first<{ id: string }>();
  // Do not reveal whether an address already has an account.
  if (existing) return json({ verification_required: true }, 202);

  const userId = crypto.randomUUID();
  const now = new Date().toISOString();
  const passwordHash = await hashPassword(password);
  const token = randomToken(32);
  const tokenHash = await sha256(token);
  const tokenId = crypto.randomUUID();
  const expiresAt = new Date(Date.now() + 30 * 60 * 1000).toISOString();

  await env.DB.batch([
    env.DB.prepare("INSERT INTO users (id,email,password_hash,created_at,updated_at) VALUES (?,?,?,?,?)")
      .bind(userId, email, passwordHash, now, now),
    env.DB.prepare("INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)")
      .bind(userId, email.split("@")[0].slice(0, 40) || "Bạn", now),
    env.DB.prepare("INSERT INTO email_tokens (id,user_id,token_hash,purpose,created_at,expires_at) VALUES (?,?,?,?,?,?)")
      .bind(tokenId, userId, tokenHash, "verify_email", now, expiresAt)
  ]);

  try {
    await sendEmail(env, email, "Xác minh tài khoản Mình Sẽ Gặp Nhau", token, "verify");
  } catch {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM email_tokens WHERE id = ?").bind(tokenId),
      env.DB.prepare("DELETE FROM users WHERE id = ?").bind(userId)
    ]);
    throw new Error("email_delivery_failed");
  }
  return json({ verification_required: true }, 202);
}

async function login(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ email?: string; password?: string }>(request);
  const email = normalizeEmail(body.email);
  const password = validatePassword(body.password);
  if (!(await enforceIdentityRateLimit(env.AUTH_IDENTITY_LIMITER, "login", email))) {
    return json({ error: "rate_limit_exceeded" }, 429);
  }
  const user = await env.DB.prepare(
    "SELECT id,email,password_hash,email_verified_at,disabled_at,auth_version FROM users WHERE email = ?"
  ).bind(email).first<{ id: string; email: string; password_hash: string | null; email_verified_at: string | null; disabled_at: string | null; auth_version: number }>();
  // Perform the same current-cost KDF for unknown accounts to reduce timing-based account enumeration.
  const verified = await verifyPassword(password, user?.password_hash ?? DUMMY_PASSWORD_HASH);
  if (!user || !user.password_hash || !verified) {
    return json({ error: "invalid_credentials" }, 401);
  }
  if (user.disabled_at) return json({ error: "account_disabled" }, 403);
  if (!user.email_verified_at) return json({ error: "email_not_verified" }, 403);
  if (needsPasswordRehash(user.password_hash)) {
    const upgradedHash = await hashPassword(password);
    await env.DB.prepare("UPDATE users SET password_hash=?,updated_at=? WHERE id=? AND password_hash=?")
      .bind(upgradedHash, new Date().toISOString(), user.id, user.password_hash).run();
  }
  return issueSession(env, { id: user.id, email: user.email, auth_version: user.auth_version });
}

async function signInApple(request: Request, env: Env): Promise<Response> {
  if (!env.APPLE_CLIENT_ID) return json({ error: "apple_sign_in_not_configured" }, 503);
  const body = await bodyJson<{ identity_token?: string; nonce?: string }>(request);
  if (!body.identity_token || !body.nonce) return json({ error: "invalid_identity_token" }, 400);
  const claims = await verifyIdentityToken(body.identity_token, "apple", env.APPLE_CLIENT_ID);
  const expectedNonce = await sha256(body.nonce);
  if (!constantTimeEqual(String(claims.nonce ?? ""), expectedNonce)) return json({ error: "invalid_identity_nonce" }, 401);
  const email = typeof claims.email === "string" ? claims.email : "";
  const emailVerified = claims.email_verified === true || claims.email_verified === "true";
  const user = await findOrCreateOAuthUser(env, "apple", String(claims.sub), email, emailVerified);
  return issueSession(env, user);
}

async function startGoogleOAuth(url: URL, env: Env): Promise<Response> {
  if (!env.GOOGLE_CLIENT_ID || !env.GOOGLE_REDIRECT_URI) return json({ error: "google_sign_in_not_configured" }, 503);
  const state = url.searchParams.get("state") ?? "";
  if (state.length < 32 || state.length > 128) return json({ error: "invalid_oauth_state" }, 400);
  const verifier = randomToken(48);
  const nonce = randomToken(32);
  const stateHash = await sha256(state);
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO oauth_states (state_hash,code_verifier,nonce,created_at,expires_at) VALUES (?,?,?,?,?)"
  ).bind(stateHash, verifier, nonce, now, new Date(Date.now() + 5 * 60 * 1000).toISOString()).run();

  const authorizationURL = new URL("https://accounts.google.com/o/oauth2/v2/auth");
  authorizationURL.search = new URLSearchParams({
    client_id: env.GOOGLE_CLIENT_ID,
    redirect_uri: env.GOOGLE_REDIRECT_URI,
    response_type: "code",
    scope: "openid email profile",
    state,
    nonce,
    code_challenge: await sha256Base64Url(verifier),
    code_challenge_method: "S256",
    prompt: "select_account"
  }).toString();
  return Response.redirect(authorizationURL.toString(), 302);
}

async function googleOAuthCallback(url: URL, env: Env): Promise<Response> {
  const state = url.searchParams.get("state") ?? "";
  const code = url.searchParams.get("code") ?? "";
  const fail = (reason: string) => new Response(null, { status: 302, headers: { Location: "minhsegapnhau://auth-callback?error=" + encodeURIComponent(reason) + "&state=" + encodeURIComponent(state) } });
  if (!state || !code || !env.GOOGLE_CLIENT_ID || !env.GOOGLE_CLIENT_SECRET || !env.GOOGLE_REDIRECT_URI) return fail("google_oauth_invalid_callback");

  const stateHash = await sha256(state);
  const stateNow = new Date().toISOString();
  const stored = await env.DB.prepare(
    "UPDATE oauth_states SET consumed_at=? WHERE state_hash=? AND consumed_at IS NULL AND expires_at>? RETURNING code_verifier,nonce"
  ).bind(stateNow, stateHash, stateNow).first<{ code_verifier: string; nonce: string }>();
  if (!stored) return fail("google_oauth_state_expired");

  let tokenResponse: Response;
  try {
    tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        code,
        client_id: env.GOOGLE_CLIENT_ID,
        client_secret: env.GOOGLE_CLIENT_SECRET,
        redirect_uri: env.GOOGLE_REDIRECT_URI,
        grant_type: "authorization_code",
        code_verifier: stored.code_verifier
      }),
      signal: AbortSignal.timeout(5000)
    });
  } catch {
    return fail("google_token_exchange_failed");
  }
  if (!tokenResponse.ok) return fail("google_token_exchange_failed");
  const tokens = await tokenResponse.json() as { id_token?: string };
  if (!tokens.id_token) return fail("google_identity_token_missing");

  const claims = await verifyIdentityToken(tokens.id_token, "google", env.GOOGLE_CLIENT_ID);
  if (!constantTimeEqual(String(claims.nonce ?? ""), stored.nonce)) return fail("google_identity_nonce_invalid");
  const email = typeof claims.email === "string" ? claims.email : "";
  const emailVerified = claims.email_verified === true || claims.email_verified === "true";
  if (!emailVerified) return fail("google_email_not_verified");
  const user = await findOrCreateOAuthUser(env, "google", String(claims.sub), email, true);

  const exchangeCode = randomToken(32);
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO oauth_codes (code_hash,state_hash,user_id,created_at,expires_at) VALUES (?,?,?,?,?)"
  ).bind(await sha256(exchangeCode), stateHash, user.id, now, new Date(Date.now() + 60 * 1000).toISOString()).run();
  return new Response(null, { status: 302, headers: { Location: "minhsegapnhau://auth-callback?code=" + encodeURIComponent(exchangeCode) + "&state=" + encodeURIComponent(state) } });
}

async function exchangeGoogleOAuth(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ code?: string; state?: string }>(request);
  if (!body.code || !body.state) return json({ error: "google_oauth_exchange_invalid" }, 400);
  const now = new Date().toISOString();
  const codeHash = await sha256(body.code);
  const stateHash = await sha256(body.state);
  const claimed = await env.DB.prepare(
    "UPDATE oauth_codes SET consumed_at=? WHERE code_hash=? AND state_hash=? AND consumed_at IS NULL AND expires_at>? RETURNING user_id"
  ).bind(now, codeHash, stateHash, now).first<{ user_id: string }>();
  if (!claimed) return json({ error: "google_oauth_code_expired_or_used" }, 401);
  const user = await env.DB.prepare("SELECT id,email,auth_version FROM users WHERE id=? AND disabled_at IS NULL")
    .bind(claimed.user_id).first<AuthUser>();
  if (!user) return json({ error: "account_disabled" }, 403);
  const refreshToken = randomToken(48);
  await env.DB.prepare("INSERT INTO sessions (id,user_id,refresh_token_hash,created_at,expires_at,auth_version) VALUES (?,?,?,?,?,?)")
    .bind(crypto.randomUUID(), user.id, await sha256(refreshToken), now, new Date(Date.now() + REFRESH_TOKEN_SECONDS * 1000).toISOString(), user.auth_version ?? 0).run();
  return json({
    access_token: await createAccessToken(env, user),
    refresh_token: refreshToken,
    token_type: "Bearer",
    expires_in: ACCESS_TOKEN_SECONDS,
    user
  });
}

async function refreshSession(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ refresh_token?: string }>(request);
  if (!body.refresh_token) return json({ error: "refresh_token_required" }, 400);
  const hash = await sha256(body.refresh_token);
  const now = new Date().toISOString();
  const consumed = await env.DB.prepare(
    "UPDATE sessions SET revoked_at=? WHERE refresh_token_hash=? AND revoked_at IS NULL AND expires_at>? AND auth_version=(SELECT auth_version FROM users WHERE users.id=sessions.user_id AND disabled_at IS NULL) RETURNING user_id,auth_version"
  ).bind(now, hash, now).first<{ user_id: string; auth_version: number }>();
  if (!consumed) return json({ error: "invalid_refresh_token" }, 401);
  const user = await env.DB.prepare("SELECT id,email,auth_version FROM users WHERE id=? AND disabled_at IS NULL")
    .bind(consumed.user_id).first<AuthUser>();
  if (!user) return json({ error: "account_disabled" }, 403);
  if (user.auth_version !== consumed.auth_version) return json({ error: "invalid_refresh_token" }, 401);
  const nextRefresh = randomToken(48);
  const nextHash = await sha256(nextRefresh);
  const inserted = await env.DB.prepare(
    "INSERT INTO sessions (id,user_id,refresh_token_hash,created_at,expires_at,auth_version) SELECT ?,id,?,?,?,auth_version FROM users WHERE id=? AND auth_version=? AND disabled_at IS NULL"
  ).bind(
    crypto.randomUUID(),
    nextHash,
    now,
    new Date(Date.now() + REFRESH_TOKEN_SECONDS * 1000).toISOString(),
    user.id,
    consumed.auth_version
  ).run();
  if (inserted.meta.changes !== 1) return json({ error: "invalid_refresh_token" }, 401);
  return json({ access_token: await createAccessToken(env, { ...user, auth_version: consumed.auth_version }), refresh_token: nextRefresh, token_type: "Bearer", expires_in: ACCESS_TOKEN_SECONDS });
}

async function logout(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ refresh_token?: string }>(request);
  if (body.refresh_token) {
    await env.DB.prepare("UPDATE sessions SET revoked_at=? WHERE refresh_token_hash=? AND revoked_at IS NULL")
      .bind(new Date().toISOString(), await sha256(body.refresh_token)).run();
  }
  return json({ signed_out: true });
}

async function verifyEmail(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ token?: string }>(request);
  if (!body.token) return json({ error: "verification_token_required" }, 400);
  const now = new Date().toISOString();
  const token = await env.DB.prepare(
    "UPDATE email_tokens SET consumed_at=? WHERE token_hash=? AND purpose='verify_email' AND consumed_at IS NULL AND expires_at>? RETURNING user_id"
  ).bind(now, await sha256(body.token), now).first<{ user_id: string }>();
  if (!token) return json({ error: "verification_token_invalid_or_expired" }, 400);
  await env.DB.prepare("UPDATE users SET email_verified_at=?,updated_at=? WHERE id=?")
    .bind(now, now, token.user_id).run();
  return json({ verified: true });
}

async function requestPasswordReset(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ email?: string }>(request);
  const email = normalizeEmail(body.email);
  if (!(await enforceIdentityRateLimit(env.AUTH_IDENTITY_LIMITER, "password-reset", email))) {
    return json({ error: "rate_limit_exceeded" }, 429);
  }
  if (!env.EMAIL || !env.EMAIL_FROM) return json({ error: "email_delivery_not_configured" }, 503);
  const user = await env.DB.prepare("SELECT id FROM users WHERE email=? AND email_verified_at IS NOT NULL AND disabled_at IS NULL")
    .bind(email).first<{ id: string }>();
  if (!user) return json({ accepted: true });
  const token = randomToken(32);
  const tokenId = crypto.randomUUID();
  const now = new Date().toISOString();
  const expiresAt = new Date(Date.now() + 30 * 60 * 1000).toISOString();
  await env.DB.batch([
    env.DB.prepare("UPDATE email_tokens SET consumed_at=? WHERE user_id=? AND purpose='reset_password' AND consumed_at IS NULL").bind(now, user.id),
    env.DB.prepare("INSERT INTO email_tokens (id,user_id,token_hash,purpose,created_at,expires_at) VALUES (?,?,?,?,?,?)")
      .bind(tokenId, user.id, await sha256(token), "reset_password", now, expiresAt)
  ]);
  try { await sendEmail(env, email, "Khôi phục mật khẩu", token, "reset"); }
  catch { throw new Error("email_delivery_failed"); }
  return json({ accepted: true });
}

async function updatePassword(request: Request, env: Env, user: AuthUser): Promise<Response> {
  const body = await bodyJson<{ password?: string }>(request);
  const password = validatePassword(body.password);
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("UPDATE users SET password_hash=?,auth_version=auth_version+1,updated_at=? WHERE id=?")
      .bind(await hashPassword(password), now, user.id),
    env.DB.prepare("UPDATE sessions SET revoked_at=? WHERE user_id=? AND revoked_at IS NULL")
      .bind(now, user.id)
  ]);
  return json({ password_updated: true, reauthentication_required: true });
}

async function completePasswordReset(request: Request, env: Env): Promise<Response> {
  const body = await bodyJson<{ token?: string; password?: string }>(request);
  if (!body.token) return json({ error: "reset_token_required" }, 400);
  const password = validatePassword(body.password);
  const passwordHash = await hashPassword(password);
  const now = new Date().toISOString();
  const tokenHash = await sha256(body.token);
  const token = await env.DB.prepare(
    "UPDATE email_tokens SET consumed_at=? WHERE token_hash=? AND purpose='reset_password' AND consumed_at IS NULL AND expires_at>? RETURNING user_id"
  ).bind(now, tokenHash, now).first<{ user_id: string }>();
  if (!token) return json({ error: "reset_token_invalid_or_expired" }, 400);
  await env.DB.batch([
    env.DB.prepare("UPDATE users SET password_hash=?,auth_version=auth_version+1,updated_at=? WHERE id=?").bind(passwordHash, now, token.user_id),
    env.DB.prepare("UPDATE sessions SET revoked_at=? WHERE user_id=? AND revoked_at IS NULL").bind(now, token.user_id)
  ]);
  return json({ password_updated: true });
}

async function getProfile(env: Env, user: AuthUser): Promise<Response> {
  const profile = await env.DB.prepare(
    "SELECT user_id,display_name,avatar_key FROM profiles WHERE user_id=?"
  ).bind(user.id).first<Record<string, unknown>>();
  if (!profile) return json({ user: { id: user.id, email: user.email }, profile: null });
  const location = await env.DB.prepare(
    "SELECT city,region,country,country_code,latitude,longitude,time_zone_id,updated_at FROM profile_locations WHERE user_id=?"
  ).bind(user.id).first();
  return json({ user: { id: user.id, email: user.email }, profile: { ...profile, location: location ?? null } });
}

async function saveProfileLocation(
  request: Request,
  env: Env,
  user: AuthUser,
  ctx: ExecutionContext
): Promise<Response> {
  const body = await bodyJson<{
    city?: unknown;
    region?: unknown;
    country?: unknown;
    country_code?: unknown;
    latitude?: unknown;
    longitude?: unknown;
    time_zone_id?: unknown;
  }>(request);
  const city = String(body.city ?? "").trim();
  const regionValue = String(body.region ?? "").trim();
  const country = String(body.country ?? "").trim();
  const countryCode = String(body.country_code ?? "").trim().toUpperCase();
  const timeZoneID = String(body.time_zone_id ?? "").trim();
  const latitude = Number(body.latitude);
  const longitude = Number(body.longitude);
  const roundedLatitude = Math.round(latitude * 100) / 100;
  const roundedLongitude = Math.round(longitude * 100) / 100;

  if (
    city.length < 1 || city.length > 100 ||
    regionValue.length > 100 ||
    country.length < 1 || country.length > 100 ||
    !/^[A-Z]{2}$/.test(countryCode) ||
    !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
    latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180 ||
    Math.abs(latitude - roundedLatitude) > 0.000001 ||
    Math.abs(longitude - roundedLongitude) > 0.000001 ||
    !isValidIanaTimeZone(timeZoneID)
  ) {
    return json({ error: "invalid_profile_location" }, 400);
  }

  const profile = await env.DB.prepare("SELECT user_id FROM profiles WHERE user_id=?")
    .bind(user.id).first();
  if (!profile) return json({ error: "profile_not_found" }, 404);

  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO profile_locations (user_id,city,region,country,country_code,latitude,longitude,time_zone_id,updated_at) VALUES (?,?,?,?,?,?,?,?,?) ON CONFLICT(user_id) DO UPDATE SET city=excluded.city,region=excluded.region,country=excluded.country,country_code=excluded.country_code,latitude=excluded.latitude,longitude=excluded.longitude,time_zone_id=excluded.time_zone_id,updated_at=excluded.updated_at"
  ).bind(
    user.id, city, regionValue || null, country, countryCode,
    roundedLatitude, roundedLongitude, timeZoneID, now
  ).run();

  const membership = await activeMembership(env, user.id);
  if (membership) {
    ctx.waitUntil(publish(env, membership.couple_id, {
      type: "profile_location_changed",
      coupleId: membership.couple_id,
      actorId: user.id,
      createdAt: now
    }));
  }
  return getProfile(env, user);
}

async function deleteProfileLocation(
  env: Env,
  user: AuthUser,
  ctx: ExecutionContext
): Promise<Response> {
  const now = new Date().toISOString();
  await env.DB.prepare("DELETE FROM profile_locations WHERE user_id=?").bind(user.id).run();
  const membership = await activeMembership(env, user.id);
  if (membership) {
    ctx.waitUntil(publish(env, membership.couple_id, {
      type: "profile_location_changed",
      coupleId: membership.couple_id,
      actorId: user.id,
      createdAt: now
    }));
  }
  return getProfile(env, user);
}

async function saveProfile(request: Request, env: Env, user: AuthUser): Promise<Response> {
  const body = await bodyJson<{ display_name?: string }>(request);
  const displayName = String(body.display_name ?? "").trim();
  if (!displayName || displayName.length > 40) return json({ error: "invalid_display_name" }, 400);
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?) ON CONFLICT(user_id) DO UPDATE SET display_name=excluded.display_name,updated_at=excluded.updated_at"
  ).bind(user.id, displayName, now).run();
  return getProfile(env, user);
}

async function uploadProfileAvatar(request: Request, env: Env, user: AuthUser): Promise<Response> {
  const contentType = request.headers.get("Content-Type")?.split(";")[0].trim().toLowerCase() ?? "";
  if (contentType !== "image/jpeg") return json({ error: "unsupported_image_type" }, 415);
  const bytes = await readLimitedBody(request, MAX_IMAGE_BYTES);
  if (!bytes || !isValidImageBytes(new Uint8Array(bytes), contentType)) return json({ error: "invalid_image_content" }, 415);

  const profile = await env.DB.prepare("SELECT avatar_key FROM profiles WHERE user_id=?")
    .bind(user.id).first<{ avatar_key: string | null }>();
  if (!profile) return json({ error: "profile_not_found" }, 404);

  const previousKey = profile.avatar_key;
  const key = "profiles/" + user.id + "/" + crypto.randomUUID() + ".jpg";
  const now = new Date().toISOString();
  await env.MEDIA.put(key, bytes, { httpMetadata: { contentType }, customMetadata: { ownerId: user.id } });

  let results: D1Result<unknown>[];
  try {
    results = await env.DB.batch([
      env.DB.prepare(
        "INSERT INTO profile_media_cleanup_jobs (id,owner_user_id,object_key,status,created_at,updated_at) SELECT ?,user_id,avatar_key,'pending',?,? FROM profiles WHERE user_id=? AND avatar_key IS ? AND avatar_key IS NOT NULL ON CONFLICT(object_key) DO UPDATE SET owner_user_id=excluded.owner_user_id,status='pending',attempts=0,created_at=excluded.created_at,updated_at=excluded.updated_at,next_attempt_at=NULL,lease_until=NULL,completed_at=NULL,last_error=NULL WHERE profile_media_cleanup_jobs.status='completed' AND profile_media_cleanup_jobs.last_error='object_still_referenced'"
      ).bind(crypto.randomUUID(), now, now, user.id, previousKey),
      env.DB.prepare("UPDATE profiles SET avatar_key=?,updated_at=? WHERE user_id=? AND avatar_key IS ?")
        .bind(key, now, user.id, previousKey)
    ]);
  } catch (error) {
    // Reconcile an uncertain D1 result before deciding whether the new object is orphaned.
    try {
      const current = await env.DB.prepare("SELECT avatar_key FROM profiles WHERE user_id=?")
        .bind(user.id).first<{ avatar_key: string | null }>();
      if (current?.avatar_key === key) {
        let previousCleanupComplete = true;
        if (previousKey) {
          const previousJob = await env.DB.prepare(
            "SELECT id FROM profile_media_cleanup_jobs WHERE object_key=?"
          ).bind(previousKey).first<{ id: string }>();
          previousCleanupComplete = previousJob
            ? await processProfileMediaCleanupJob(env, previousJob.id)
            : false;
        }
        return json({ avatar_key: key, previous_avatar_cleanup_complete: previousCleanupComplete });
      }

      const orphanJobId = await enqueueProfileMediaCleanup(env, key, user.id);
      await processProfileMediaCleanupJob(env, orphanJobId);
    } catch (cleanupError) {
      console.error(JSON.stringify({ level: "error", event: "avatar_upload_compensation_deferred", userId: user.id, key, error: String(cleanupError) }));
    }
    throw error;
  }

  if (Number(results[1]?.meta?.changes ?? 0) !== 1) {
    const orphanJobId = await enqueueProfileMediaCleanup(env, key, user.id);
    await processProfileMediaCleanupJob(env, orphanJobId);
    return json({ error: "profile_update_conflict" }, 409);
  }

  let previousCleanupComplete = true;
  if (previousKey) {
    const job = await env.DB.prepare("SELECT id FROM profile_media_cleanup_jobs WHERE object_key=?")
      .bind(previousKey).first<{ id: string }>();
    previousCleanupComplete = job
      ? await processProfileMediaCleanupJob(env, job.id)
      : false;
  }
  return json({ avatar_key: key, previous_avatar_cleanup_complete: previousCleanupComplete });
}

async function deleteProfileAvatar(env: Env, user: AuthUser): Promise<Response> {
  const profile = await env.DB.prepare("SELECT avatar_key FROM profiles WHERE user_id=?")
    .bind(user.id).first<{ avatar_key: string | null }>();
  if (!profile?.avatar_key) {
    const cleanupComplete = await processProfileMediaCleanupJobs(env, 10, user.id);
    return json(
      { deleted: true, cleanup_complete: cleanupComplete },
      cleanupComplete ? 200 : 202
    );
  }

  const objectKey = profile.avatar_key;
  const now = new Date().toISOString();
  const results = await env.DB.batch([
    env.DB.prepare(
      "INSERT INTO profile_media_cleanup_jobs (id,owner_user_id,object_key,status,created_at,updated_at) SELECT ?,user_id,avatar_key,'pending',?,? FROM profiles WHERE user_id=? AND avatar_key=? ON CONFLICT(object_key) DO UPDATE SET owner_user_id=excluded.owner_user_id,status='pending',attempts=0,created_at=excluded.created_at,updated_at=excluded.updated_at,next_attempt_at=NULL,lease_until=NULL,completed_at=NULL,last_error=NULL WHERE profile_media_cleanup_jobs.status='completed' AND profile_media_cleanup_jobs.last_error='object_still_referenced'"
    ).bind(crypto.randomUUID(), now, now, user.id, objectKey),
    env.DB.prepare("UPDATE profiles SET avatar_key=NULL,updated_at=? WHERE user_id=? AND avatar_key=?")
      .bind(now, user.id, objectKey)
  ]);
  if (Number(results[1]?.meta?.changes ?? 0) !== 1) {
    return json({ error: "profile_update_conflict" }, 409);
  }

  const job = await env.DB.prepare("SELECT id FROM profile_media_cleanup_jobs WHERE object_key=?")
    .bind(objectKey).first<{ id: string }>();
  const complete = job ? await processProfileMediaCleanupJob(env, job.id) : false;
  return json({ deleted: true, cleanup_complete: complete }, complete ? 200 : 202);
}

async function createCouple(env: Env, user: AuthUser): Promise<Response> {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  try {
    await env.DB.batch([
      env.DB.prepare("INSERT INTO couples (id,created_by,created_at) VALUES (?,?,?)").bind(id, user.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) VALUES (?,?,?,1)").bind(id, user.id, now)
    ]);
  } catch { return json({ error: "user_already_paired" }, 409); }
  return json({ couple_id: id, member_count: 1 }, 201);
}

async function currentCouple(env: Env, user: AuthUser): Promise<Response> {
  const row = await env.DB.prepare(
    "SELECT cm.couple_id,COUNT(m.user_id) AS member_count FROM couple_members cm JOIN couple_members m ON m.couple_id=cm.couple_id AND m.is_active=1 WHERE cm.user_id=? AND cm.is_active=1 GROUP BY cm.couple_id LIMIT 1"
  ).bind(user.id).first<CoupleRow>();
  if (!row) return json({ membership: null });

  // Location is disclosed only to the two active members of this couple.
  // No email, street address or precise device coordinate is included.
  const result = await env.DB.prepare(
    "SELECT cm.user_id,p.display_name,pl.city,pl.region,pl.country,pl.country_code,pl.latitude,pl.longitude,pl.time_zone_id,pl.updated_at AS location_updated_at FROM couple_members cm JOIN profiles p ON p.user_id=cm.user_id LEFT JOIN profile_locations pl ON pl.user_id=cm.user_id WHERE cm.couple_id=? AND cm.is_active=1 ORDER BY cm.joined_at ASC"
  ).bind(row.couple_id).all<Record<string, unknown>>();
  const members = (result.results ?? []).map((member) => ({
    user_id: member.user_id,
    display_name: member.display_name,
    location: member.city ? {
      city: member.city,
      region: member.region,
      country: member.country,
      country_code: member.country_code,
      latitude: member.latitude,
      longitude: member.longitude,
      time_zone_id: member.time_zone_id,
      updated_at: member.location_updated_at
    } : null
  }));
  return json({ membership: { ...row, members } });
}

async function createInvitation(env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  if (membership.member_count !== 1) return json({ error: "couple_already_full" }, 409);
  const token = randomToken(32);
  const now = new Date().toISOString();
  const expiresAt = new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString();
  const id = crypto.randomUUID();
  await env.DB.prepare(
    "INSERT INTO invitations (id,couple_id,token_hash,created_by,created_at,expires_at) VALUES (?,?,?,?,?,?)"
  ).bind(id, membership.couple_id, await sha256(token), user.id, now, expiresAt).run();
  return json({ id, token, expires_at: expiresAt }, 201);
}

async function redeemInvitation(request: Request, env: Env, user: AuthUser): Promise<Response> {
  const body = await bodyJson<{ token?: string }>(request);
  if (!body.token || body.token.length > 256) return json({ error: "invalid_invitation" }, 400);
  const tokenHash = await sha256(body.token);
  const invite = await env.DB.prepare(
    "SELECT id,couple_id FROM invitations WHERE token_hash=? AND redeemed_at IS NULL AND expires_at>?"
  ).bind(tokenHash, new Date().toISOString()).first<{ id: string; couple_id: string }>();
  if (!invite) return json({ error: "invitation_invalid_expired_or_used" }, 400);
  const now = new Date().toISOString();
  try {
    await env.DB.batch([
      env.DB.prepare("UPDATE invitations SET redeemed_at=?,redeemed_by=? WHERE id=? AND redeemed_at IS NULL AND expires_at>?")
        .bind(now, user.id, invite.id, now),
      env.DB.prepare("INSERT INTO couple_members (couple_id,user_id,joined_at,is_active) SELECT ?,?,?,1 WHERE EXISTS (SELECT 1 FROM invitations WHERE id=? AND redeemed_by=? AND redeemed_at=?)")
        .bind(invite.couple_id, user.id, now, invite.id, user.id, now)
    ]);
  } catch { return json({ error: "user_already_paired_or_couple_full" }, 409); }
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "invitation_redemption_failed" }, 409);
  await publish(env, invite.couple_id, { type: "membership_changed", coupleId: invite.couple_id, actorId: user.id, createdAt: now });
  return json({ couple_id: invite.couple_id, member_count: membership.member_count }, 200);
}

async function getReunion(env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ reunion: null });
  const reunion = await env.DB.prepare("SELECT reunion_at,timezone_id,local_datetime,updated_by,updated_at FROM reunion_plans WHERE couple_id=?")
    .bind(membership.couple_id).first();
  return json({ reunion });
}

async function saveReunion(request: Request, env: Env, user: AuthUser, ctx: ExecutionContext): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  const body = await bodyJson<{ reunion_at?: string; timezone_id?: string; local_datetime?: string; operation_id?: string }>(request);
  const reunionAt = validDate(body.reunion_at);
  const timezone = String(body.timezone_id ?? "");
  const localDateTime = String(body.local_datetime ?? "");
  const operationId = validUUID(body.operation_id);
  if (!reunionAt || Date.parse(reunionAt) <= Date.now() || !isValidIanaTimeZone(timezone)
      || !localDateTimeMatchesInstant(localDateTime, reunionAt, timezone) || !operationId) {
    return json({ error: "invalid_reunion_request" }, 400);
  }
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO reunion_plans (id,couple_id,reunion_at,timezone_id,local_datetime,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?,?,?) ON CONFLICT(couple_id) DO UPDATE SET reunion_at=excluded.reunion_at,timezone_id=excluded.timezone_id,local_datetime=excluded.local_datetime,updated_by=excluded.updated_by,updated_at=excluded.updated_at,last_operation_id=excluded.last_operation_id WHERE NOT EXISTS (SELECT 1 FROM reunion_history WHERE operation_id=excluded.last_operation_id)"
  ).bind(crypto.randomUUID(), membership.couple_id, reunionAt, timezone, localDateTime, user.id, now, operationId).run();
  ctx.waitUntil(publish(env, membership.couple_id, { type: "reunion_changed", coupleId: membership.couple_id, actorId: user.id, createdAt: now }));
  return getReunion(env, user);
}

async function getRelationship(env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ relationship: null });
  const relationship = await env.DB.prepare(
    "SELECT relationship_start_date,timezone_id,updated_by,updated_at FROM relationship_profiles WHERE couple_id=?"
  ).bind(membership.couple_id).first();
  return json({ relationship });
}

async function saveRelationship(request: Request, env: Env, user: AuthUser, ctx: ExecutionContext): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  const body = await bodyJson<{ relationship_start_date?: string; timezone_id?: string; operation_id?: string }>(request);
  const date = validDateOnly(body.relationship_start_date);
  const timezone = String(body.timezone_id ?? "");
  const operationId = validUUID(body.operation_id);
  if (!date || date > new Date().toISOString().slice(0, 10) || !isValidIanaTimeZone(timezone) || !operationId) {
    return json({ error: "invalid_relationship_date_request" }, 400);
  }
  const now = new Date().toISOString();
  await env.DB.prepare(
    "INSERT INTO relationship_profiles (couple_id,relationship_start_date,timezone_id,updated_by,updated_at,last_operation_id) VALUES (?,?,?,?,?,?) ON CONFLICT(couple_id) DO UPDATE SET relationship_start_date=excluded.relationship_start_date,timezone_id=excluded.timezone_id,updated_by=excluded.updated_by,updated_at=excluded.updated_at,last_operation_id=excluded.last_operation_id WHERE NOT EXISTS (SELECT 1 FROM relationship_history WHERE operation_id=excluded.last_operation_id)"
  ).bind(membership.couple_id, date, timezone, user.id, now, operationId).run();
  ctx.waitUntil(publish(env, membership.couple_id, { type: "relationship_changed", coupleId: membership.couple_id, actorId: user.id, createdAt: now }));
  return getRelationship(env, user);
}

async function getHistory(env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ history: [] });
  const [reunion, relationship] = await Promise.all([
    env.DB.prepare("SELECT id,created_at,previous_reunion_at,new_reunion_at FROM reunion_history WHERE couple_id=? ORDER BY created_at DESC LIMIT 100").bind(membership.couple_id).all(),
    env.DB.prepare("SELECT id,created_at,previous_start_date,new_start_date FROM relationship_history WHERE couple_id=? ORDER BY created_at DESC LIMIT 100").bind(membership.couple_id).all()
  ]);
  const items = [
    ...(reunion.results ?? []).map((r: Record<string, unknown>) => ({ ...r, type: "reunion" })),
    ...(relationship.results ?? []).map((r: Record<string, unknown>) => ({ ...r, type: "relationship" }))
  ].sort((a, b) => String((b as Record<string, unknown>).created_at).localeCompare(String((a as Record<string, unknown>).created_at)));
  return json({ history: items.slice(0, 100) });
}

async function createMoment(request: Request, env: Env, user: AuthUser, _ctx: ExecutionContext): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  const contentType = request.headers.get("Content-Type")?.split(";")[0].trim().toLowerCase() ?? "";
  if (!["image/jpeg", "image/png", "image/webp"].includes(contentType)) return json({ error: "unsupported_image_type" }, 415);
  const length = Number(request.headers.get("Content-Length") ?? 0);
  if (length > MAX_IMAGE_BYTES) return json({ error: "image_too_large" }, 413);
  const bytes = await readLimitedBody(request, MAX_IMAGE_BYTES);
  if (!bytes || bytes.byteLength === 0) return json({ error: "image_too_large_or_empty" }, 413);
  if (!isValidImageBytes(new Uint8Array(bytes), contentType)) return json({ error: "invalid_image_content" }, 415);
  const headers = new Headers({
    "Content-Type": contentType,
    "X-Couple-Id": membership.couple_id,
    "X-Actor-Id": user.id,
    "X-Moment-Caption": request.headers.get("X-Moment-Caption")?.slice(0, 500) ?? "",
    "X-Moment-Place": request.headers.get("X-Moment-Place")?.slice(0, 180) ?? "",
    "X-Location-Shared": request.headers.get("X-Location-Shared") === "true" ? "true" : "false"
  });
  const stub = env.REALTIME.getByName(membership.couple_id);
  return stub.fetch("https://couple.internal/internal/moments/create", { method: "POST", headers, body: bytes });
}

async function getMoments(env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ moments: [] });
  const rows = await env.DB.prepare(
    "SELECT m.id,m.author_user_id,m.storage_key,m.content_type,m.caption,m.place_label,m.location_shared,m.created_at,p.display_name AS author_name FROM moments m LEFT JOIN profiles p ON p.user_id=m.author_user_id WHERE m.couple_id=? AND m.deleted_at IS NULL ORDER BY m.created_at DESC LIMIT 100"
  ).bind(membership.couple_id).all();
  return json({ moments: (rows.results ?? []).map((row: Record<string, unknown>) => ({ ...row, media_path: "/v1/media/" + encodeURIComponent(String(row.storage_key)) })) });
}

async function readMedia(key: string, env: Env, user: AuthUser): Promise<Response> {
  return readPrivateMedia(key, env, user.id);
}

async function deleteMoment(momentId: string, env: Env, user: AuthUser, _ctx: ExecutionContext): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  const stub = env.REALTIME.getByName(membership.couple_id);
  return stub.fetch("https://couple.internal/internal/moments/delete/" + encodeURIComponent(momentId), {
    method: "POST",
    headers: { "X-Couple-Id": membership.couple_id, "X-Actor-Id": user.id }
  });
}

async function unlinkCouple(env: Env, user: AuthUser, ctx: ExecutionContext): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ unlinked: true, cleanup_complete: true });
  const stub = env.REALTIME.getByName(membership.couple_id);
  const internalHeaders = { "X-Couple-Id": membership.couple_id, "X-Actor-Id": user.id };
  const closed = await stub.fetch("https://couple.internal/internal/couple/close", { method: "POST", headers: internalHeaders });
  if (!closed.ok) return json({ error: "couple_close_failed" }, 503);

  const now = new Date().toISOString();
  const jobId = crypto.randomUUID();
  try {
    await env.DB.batch([
      env.DB.prepare("INSERT INTO cleanup_jobs (id,couple_id,requested_by,status,created_at,updated_at) VALUES (?,?,?,'pending',?,?)")
        .bind(jobId, membership.couple_id, user.id, now, now),
      env.DB.prepare("DELETE FROM invitations WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM moments WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM reunion_history WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM reunion_plans WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM relationship_history WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM relationship_profiles WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM audit_events WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM couple_members WHERE couple_id=?").bind(membership.couple_id),
      env.DB.prepare("DELETE FROM couples WHERE id=?").bind(membership.couple_id)
    ]);
  } catch (error) {
    await stub.fetch("https://couple.internal/internal/couple/reopen", { method: "POST", headers: internalHeaders }).catch(() => undefined);
    throw error;
  }

  // Both connected devices are invalidated after the membership transaction commits.
  ctx.waitUntil(publish(env, membership.couple_id, {
    type: "couple_unlinked", coupleId: membership.couple_id, actorId: user.id, createdAt: now
  }).catch((error) => console.error(JSON.stringify({ level: "warn", event: "unlink_realtime_publish_failed", error: String(error) }))));
  const complete = await processCleanupJob(env, jobId);
  return json({ unlinked: true, cleanup_complete: complete, cleanup_job_id: jobId }, complete ? 200 : 202);
}

async function retryCleanup(env: Env, user: AuthUser): Promise<Response> {
  const [coupleJobs, mediaJobs] = await Promise.all([
    env.DB.prepare("SELECT id FROM cleanup_jobs WHERE requested_by=? AND status<>'completed' ORDER BY created_at")
      .bind(user.id).all<{ id: string }>(),
    env.DB.prepare("SELECT id FROM media_cleanup_jobs WHERE requested_by=? AND status<>'completed' ORDER BY created_at")
      .bind(user.id).all<{ id: string }>()
  ]);
  let complete = true;
  for (const job of coupleJobs.results ?? []) complete = (await processCleanupJob(env, job.id)) && complete;
  for (const job of mediaJobs.results ?? []) complete = (await processMediaCleanupJob(env, job.id)) && complete;
  const profileComplete = await processProfileMediaCleanupJobs(env, 10, user.id);
  return json({ cleanup_complete: profileComplete && complete });
}

async function pruneExpiredAuthData(env: Env): Promise<void> {
  const now = new Date().toISOString();
  const old = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString();
  await env.DB.batch([
    env.DB.prepare("DELETE FROM oauth_states WHERE expires_at<? OR consumed_at<?").bind(now, old),
    env.DB.prepare("DELETE FROM oauth_codes WHERE expires_at<? OR consumed_at<?").bind(now, old),
    env.DB.prepare("DELETE FROM email_tokens WHERE expires_at<? OR consumed_at<?").bind(now, old),
    env.DB.prepare("DELETE FROM sessions WHERE expires_at<? OR revoked_at<?").bind(now, old)
  ]);
}

async function connectRealtime(request: Request, env: Env, user: AuthUser): Promise<Response> {
  const membership = await activeMembership(env, user.id);
  if (!membership) return json({ error: "couple_required" }, 409);
  if (request.headers.get("Upgrade") !== "websocket") return json({ error: "websocket_upgrade_required" }, 426);
  const id = env.REALTIME.idFromName(membership.couple_id);
  return env.REALTIME.get(id).fetch(request);
}

async function activeMembership(env: Env, userId: string): Promise<CoupleRow | null> {
  return env.DB.prepare(
    "SELECT cm.couple_id,COUNT(m.user_id) AS member_count FROM couple_members cm JOIN couple_members m ON m.couple_id=cm.couple_id AND m.is_active=1 WHERE cm.user_id=? AND cm.is_active=1 GROUP BY cm.couple_id LIMIT 1"
  ).bind(userId).first<CoupleRow>();
}

async function publish(env: Env, coupleId: string, event: { type: string; coupleId: string; actorId: string; createdAt: string }): Promise<void> {
  const stub = env.REALTIME.getByName(coupleId);
  await stub.fetch("https://realtime.internal/publish", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(event)
  });
}

async function requireUser(request: Request, env: Env): Promise<AuthUser> {
  const header = request.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) throw new Error("authentication_required");
  const claims = await verifyAccessToken(env, token);
  const user = await env.DB.prepare("SELECT id,email,disabled_at,auth_version FROM users WHERE id=?")
    .bind(claims.sub).first<{ id: string; email: string; disabled_at: string | null; auth_version: number }>();
  if (!user || user.disabled_at || !isTokenVersionCurrent(claims.auth_version, user.auth_version)) {
    throw new Error("authentication_required");
  }
  return { id: user.id, email: user.email, auth_version: user.auth_version };
}

async function issueSession(env: Env, user: AuthUser): Promise<Response> {
  const refreshToken = randomToken(48);
  const now = new Date().toISOString();
  const authVersion = user.auth_version ?? 0;
  await env.DB.prepare("INSERT INTO sessions (id,user_id,refresh_token_hash,created_at,expires_at,auth_version) VALUES (?,?,?,?,?,?)")
    .bind(crypto.randomUUID(), user.id, await sha256(refreshToken), now, new Date(Date.now() + REFRESH_TOKEN_SECONDS * 1000).toISOString(), authVersion).run();
  return json({ access_token: await createAccessToken(env, { ...user, auth_version: authVersion }), refresh_token: refreshToken, token_type: "Bearer", expires_in: ACCESS_TOKEN_SECONDS, user });
}

async function createAccessToken(env: Env, user: AuthUser): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payload: JwtClaims = { sub: user.id, email: user.email, iss: ISSUER, aud: "minh-se-gap-nhau-ios", iat: now, exp: now + ACCESS_TOKEN_SECONDS, auth_version: user.auth_version ?? 0 };
  const encoded = base64Url(JSON.stringify(payload));
  const input = header + "." + encoded;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(env.JWT_SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(input));
  return input + "." + base64UrlBytes(new Uint8Array(signature));
}

async function verifyAccessToken(env: Env, token: string): Promise<JwtClaims> {
  const parts = token.split(".");
  if (parts.length !== 3 || parts.some((part) => !part)) throw new Error("authentication_required");
  try {
    const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(env.JWT_SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
    const valid = await crypto.subtle.verify("HMAC", key, fromBase64Url(parts[2]), new TextEncoder().encode(parts[0] + "." + parts[1]));
    if (!valid) throw new Error("authentication_required");
    const header = JSON.parse(new TextDecoder().decode(fromBase64Url(parts[0]))) as { alg?: string; typ?: string };
    const claims = JSON.parse(new TextDecoder().decode(fromBase64Url(parts[1]))) as JwtClaims;
    const now = Math.floor(Date.now() / 1000);
    if (header.alg !== "HS256" || header.typ !== "JWT"
        || !validUUID(claims.sub) || typeof claims.email !== "string" || !claims.email
        || claims.iss !== ISSUER || claims.aud !== "minh-se-gap-nhau-ios"
        || !Number.isFinite(claims.iat) || claims.iat > now + 60
        || !Number.isFinite(claims.exp) || claims.exp <= now
        || claims.exp - claims.iat > ACCESS_TOKEN_SECONDS + 60
        || (claims.auth_version !== undefined && (!Number.isInteger(claims.auth_version) || claims.auth_version < 0))) {
      throw new Error("authentication_required");
    }
    return claims;
  } catch {
    throw new Error("authentication_required");
  }
}

async function verifyIdentityToken(token: string, provider: "apple" | "google", audience: string): Promise<Record<string, unknown>> {
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("invalid_identity_token");
  let header: { alg?: string; kid?: string };
  let claims: Record<string, unknown>;
  try {
    header = JSON.parse(new TextDecoder().decode(fromBase64Url(parts[0]))) as { alg?: string; kid?: string };
    claims = JSON.parse(new TextDecoder().decode(fromBase64Url(parts[1]))) as Record<string, unknown>;
  } catch {
    throw new Error("invalid_identity_token");
  }
  const issuer = provider === "apple" ? "https://appleid.apple.com" : "https://accounts.google.com";
  const jwksURL = provider === "apple" ? "https://appleid.apple.com/auth/keys" : "https://www.googleapis.com/oauth2/v3/certs";
  const expectedAlg = provider === "apple" ? "ES256" : "RS256";
  const now = Date.now() / 1000;
  const audiences = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (header.alg !== expectedAlg || !header.kid || claims.iss !== issuer
      || typeof claims.sub !== "string" || !claims.sub
      || !audiences.includes(audience)
      || (audiences.length > 1 && claims.azp !== audience)
      || !Number.isFinite(Number(claims.iat)) || Number(claims.iat) > now + 60
      || !Number.isFinite(Number(claims.exp)) || Number(claims.exp) <= now
      || (claims.nbf !== undefined && (!Number.isFinite(Number(claims.nbf)) || Number(claims.nbf) > now))) {
    throw new Error("invalid_identity_token");
  }
  let jwksResponse: Response;
  try {
    jwksResponse = await fetch(jwksURL, {
      cf: { cacheTtl: 3600, cacheEverything: true },
      signal: AbortSignal.timeout(5000)
    } as RequestInit);
  } catch {
    throw new Error("identity_provider_unavailable");
  }
  if (!jwksResponse.ok) throw new Error("identity_provider_unavailable");
  const jwks = await jwksResponse.json<{ keys: Array<JsonWebKey & { kid?: string }> }>();
  const jwk = jwks.keys.find((item) => item.kid === header.kid);
  if (!jwk) throw new Error("invalid_identity_token");
  const algorithm = provider === "apple"
    ? { name: "ECDSA", namedCurve: "P-256" }
    : { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
  const verifyAlgorithm = provider === "apple" ? { name: "ECDSA", hash: "SHA-256" } : { name: "RSASSA-PKCS1-v1_5" };
  const key = await crypto.subtle.importKey("jwk", jwk, algorithm, false, ["verify"]);
  const valid = await crypto.subtle.verify(verifyAlgorithm, key, fromBase64Url(parts[2]), new TextEncoder().encode(parts[0] + "." + parts[1]));
  if (!valid) throw new Error("invalid_identity_token");
  return claims;
}

async function findOrCreateOAuthUser(env: Env, provider: "apple" | "google", subject: string, emailValue: string, emailVerified: boolean): Promise<AuthUser> {
  const column = provider === "apple" ? "apple_subject" : "google_subject";
  const existing = await env.DB.prepare("SELECT id,email,auth_version FROM users WHERE " + column + "=?").bind(subject).first<AuthUser>();
  if (existing) return existing;
  if (!emailValue) throw new Error("oauth_email_required");
  if (!emailVerified) throw new Error("oauth_email_not_verified");
  const email = normalizeEmail(emailValue);
  const emailOwner = await env.DB.prepare("SELECT id,email,auth_version FROM users WHERE email=?").bind(email).first<AuthUser>();
  if (emailOwner) {
    if (!emailVerified) throw new Error("oauth_email_not_verified");
    await env.DB.prepare("UPDATE users SET " + column + "=?,email_verified_at=COALESCE(email_verified_at,?),updated_at=? WHERE id=?")
      .bind(subject, emailVerified ? new Date().toISOString() : null, new Date().toISOString(), emailOwner.id).run();
    return emailOwner;
  }
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO users (id,email," + column + ",email_verified_at,created_at,updated_at) VALUES (?,?,?,?,?,?)")
      .bind(id, email, subject, emailVerified ? now : null, now, now),
    env.DB.prepare("INSERT INTO profiles (user_id,display_name,updated_at) VALUES (?,?,?)")
      .bind(id, email.split("@")[0].slice(0, 40) || "Bạn", now)
  ]);
  return { id, email, auth_version: 0 };
}

async function sendEmail(env: Env, to: string, subject: string, token: string, purpose: "verify" | "reset"): Promise<void> {
  if (!env.EMAIL || !env.EMAIL_FROM) throw new Error("email_delivery_not_configured");
  const action = purpose === "verify" ? "verify-email" : "password-reset";
  const link = (env.APP_ORIGIN ?? "minhsegapnhau://auth-callback") + "/" + action + "?token=" + encodeURIComponent(token);
  const text = "Mã liên kết bảo mật của bạn: " + token + "\n\nMở ứng dụng Mình Sẽ Gặp Nhau để tiếp tục. Liên kết hết hạn sau 30 phút.";
  const html = "<p>Mã liên kết bảo mật của bạn:</p><p><strong>" + token + "</strong></p><p>Liên kết hết hạn sau 30 phút.</p>";
  await env.EMAIL.send({ from: env.EMAIL_FROM, to, subject, text: text + "\n" + link, html });
}

async function readLimitedBody(request: Request, maximumBytes: number): Promise<ArrayBuffer | null> {
  if (!request.body) return null;
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const part = await reader.read();
    if (part.done) break;
    total += part.value.byteLength;
    if (total > maximumBytes) {
      await reader.cancel();
      return null;
    }
    chunks.push(part.value);
  }
  const result = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    result.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return result.buffer;
}

function isValidImageBytes(bytes: Uint8Array, contentType: string): boolean {
  if (contentType === "image/jpeg") return bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  if (contentType === "image/png") return bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 && bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a;
  if (contentType === "image/webp") return bytes.length >= 12 && String.fromCharCode(...bytes.slice(0, 4)) === "RIFF" && String.fromCharCode(...bytes.slice(8, 12)) === "WEBP";
  return false;
}

async function bodyJson<T>(request: Request): Promise<T> {
  const maximumBytes = 16 * 1024;
  const lengthHeader = request.headers.get("Content-Length");
  if (lengthHeader && Number(lengthHeader) > maximumBytes) throw new Error("request_too_large");
  if (!request.body) throw new Error("invalid_json");
  const bytes = await readLimitedBody(request, maximumBytes);
  if (bytes === null) throw new Error("request_too_large");
  try {
    return JSON.parse(new TextDecoder().decode(bytes)) as T;
  } catch {
    throw new Error("invalid_json");
  }
}

function normalizeEmail(value?: string): string {
  const email = String(value ?? "").trim().toLowerCase();
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new Error("invalid_email");
  return email;
}

function validatePassword(value?: string): string {
  const password = String(value ?? "");
  if (password.length < 8 || password.length > 128) throw new Error("invalid_password");
  return password;
}

function validDate(value?: string): string | null {
  if (!value || !Number.isFinite(Date.parse(value))) return null;
  return new Date(value).toISOString();
}

function validDateOnly(value?: string): string | null {
  if (!value || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const date = new Date(value + "T00:00:00.000Z");
  return date.toISOString().slice(0, 10) === value ? value : null;
}

function validUUID(value?: string): string | null {
  return value && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value) ? value : null;
}

function randomToken(length: number): string {
  const bytes = crypto.getRandomValues(new Uint8Array(length));
  return base64UrlBytes(bytes);
}

async function sha256Base64Url(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return base64UrlBytes(new Uint8Array(digest));
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function base64Url(value: string): string { return base64UrlBytes(new TextEncoder().encode(value)); }
function base64UrlBytes(bytes: Uint8Array): string {
  let binary = "";
  bytes.forEach((byte) => { binary += String.fromCharCode(byte); });
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
function fromBase64Url(value: string): Uint8Array {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - normalized.length % 4) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}
function constantTimeEqual(left: string, right: string): boolean {
  const a = new TextEncoder().encode(left);
  const b = new TextEncoder().encode(right);
  if (a.length !== b.length) return false;
  let result = 0;
  for (let index = 0; index < a.length; index++) result |= a[index] ^ b[index];
  return result === 0;
}
function extensionFor(contentType: string): string {
  return contentType === "image/png" ? ".png" : contentType === "image/webp" ? ".webp" : ".jpg";
}
function json(value: unknown, status = 200, headers?: HeadersInit): Response {
  const result = new Headers(headers);
  result.set("Content-Type", "application/json; charset=utf-8");
  result.set("Cache-Control", "no-store");
  return new Response(JSON.stringify(value), { status, headers: result });
}
function corsHeaders(request: Request): Headers {
  const headers = new Headers();
  const origin = request.headers.get("Origin");
  if (origin && /^https:\/\/([a-z0-9-]+\.)?workers\.dev$/.test(origin)) headers.set("Access-Control-Allow-Origin", origin);
  headers.set("Access-Control-Allow-Methods", "GET,POST,PUT,PATCH,DELETE,OPTIONS");
  headers.set("Access-Control-Allow-Headers", "Authorization,Content-Type,X-Moment-Caption,X-Moment-Place,X-Location-Shared");
  headers.set("Vary", "Origin");
  return headers;
}
function publicError(message: string): string {
  const allowed = new Set([
    "authentication_required", "invalid_email", "invalid_password", "invalid_json",
    "account_already_exists", "invalid_credentials", "email_not_verified", "account_disabled",
    "rate_limit_exceeded", "auth_protection_unavailable", "identity_provider_unavailable",
    "email_delivery_not_configured", "email_delivery_failed", "request_too_large",
    "invalid_identity_token", "invalid_identity_nonce", "apple_sign_in_not_configured", "google_sign_in_not_configured", "oauth_email_required", "oauth_email_not_verified", "invalid_oauth_state", "google_oauth_invalid_callback", "google_oauth_state_expired", "google_token_exchange_failed", "google_identity_token_missing", "google_identity_nonce_invalid", "google_email_not_verified", "google_oauth_exchange_invalid", "google_oauth_code_expired_or_used",
    "verification_token_required", "verification_token_invalid_or_expired",
    "reset_token_required", "reset_token_invalid_or_expired"
  ]);
  return allowed.has(message) ? message : "request_failed";
}
function statusForError(message: string): number {
  if (message === "authentication_required") return 401;
  if (message === "rate_limit_exceeded") return 429;
  if (message === "auth_protection_unavailable" || message === "identity_provider_unavailable") return 503;
  if (message === "invalid_email" || message === "invalid_password" || message === "invalid_json") return 400;
  if (message === "email_delivery_not_configured" || message === "apple_sign_in_not_configured" || message === "google_sign_in_not_configured") return 503;
  if (message === "email_delivery_failed") return 502;
  if (message === "request_too_large") return 413;
  return 400;
}
