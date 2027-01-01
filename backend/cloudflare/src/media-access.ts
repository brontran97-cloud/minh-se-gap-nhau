export interface PrivateMediaEnvironment {
  DB: D1Database;
  MEDIA: R2Bucket;
}

const UUID_PATTERN = "[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}";

export async function readPrivateMedia(
  key: string,
  env: PrivateMediaEnvironment,
  userId: string
): Promise<Response> {
  const momentMatch = new RegExp("^moments/(" + UUID_PATTERN + ")/(" + UUID_PATTERN + ")\\.(jpg|png|webp)$", "i")
    .exec(key);
  const profileMatch = new RegExp("^profiles/(" + UUID_PATTERN + ")/(" + UUID_PATTERN + ")\\.jpg$", "i")
    .exec(key);

  if (momentMatch) {
    const [, coupleId] = momentMatch;
    const authorized = await env.DB.prepare(
      "SELECT 1 FROM moments m JOIN couple_members cm ON cm.couple_id=m.couple_id AND cm.user_id=? AND cm.is_active=1 WHERE m.storage_key=? AND m.couple_id=? AND m.deleted_at IS NULL LIMIT 1"
    ).bind(userId, key, coupleId).first();
    if (!authorized) return notFound();
  } else if (profileMatch) {
    const ownerId = profileMatch[1];
    const authorized = await env.DB.prepare(
      "SELECT 1 FROM profiles p WHERE p.user_id=? AND p.avatar_key=? AND (p.user_id=? OR EXISTS (SELECT 1 FROM couple_members viewer JOIN couple_members owner ON owner.couple_id=viewer.couple_id AND owner.is_active=1 WHERE viewer.user_id=? AND viewer.is_active=1 AND owner.user_id=p.user_id)) LIMIT 1"
    ).bind(ownerId, key, userId, userId).first();
    if (!authorized) return notFound();
  } else {
    return notFound();
  }

  const object = await env.MEDIA.get(key);
  if (!object) return notFound();

  const headers = new Headers();
  object.writeHttpMetadata(headers);
  headers.set("Cache-Control", "private, no-store");
  headers.set("ETag", object.httpEtag);
  headers.set("X-Content-Type-Options", "nosniff");
  return new Response(object.body, { headers });
}

function notFound(): Response {
  return Response.json({ error: "media_not_found" }, {
    status: 404,
    headers: { "Cache-Control": "no-store" }
  });
}
