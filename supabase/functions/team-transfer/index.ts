import { createClient } from "npm:@supabase/supabase-js@2.49.4";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const denied = { message: "No se pudo transferir la propiedad. Verifica tu sesión, contraseña y permisos." };
const options = { auth: { persistSession: false, autoRefreshToken: false } };

function respond(body: unknown, status = 200) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

// Decodificar las claims solo tras validar el mismo JWT con el servidor Auth.
function assuranceLevel(token: string): string | undefined {
  const payload = token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
  return JSON.parse(atob(payload.padEnd(Math.ceil(payload.length / 4) * 4, "="))).aal;
}

Deno.serve(async (req) => {
  if (req.method !== "POST" || req.headers.has("origin")) return respond(denied, 405);
  const authorization = req.headers.get("Authorization") || "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  if (!token) return respond(denied, 401);
  try {
    const raw = await req.text();
    if (raw.length > 2048) return respond(denied, 400);
    const body = JSON.parse(raw);
    if (typeof body.p_org !== "string" || !uuid.test(body.p_org) ||
        typeof body.p_miembro !== "string" || !uuid.test(body.p_miembro) ||
        typeof body.password !== "string" || !body.password || new TextEncoder().encode(body.password).length > 72) {
      return respond(denied, 400);
    }
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const verification = createClient(url, anon, options);
    const { data: identity, error: identityError } = await verification.auth.getUser(token);
    const user = identity?.user;
    if (identityError || !user?.email || !user.email_confirmed_at) return respond(denied, 401);
    if (user.factors?.some((factor) => factor.status === "verified") && assuranceLevel(token) !== "aal2") {
      return respond(denied, 403);
    }
    const scoped = createClient(url, anon, { ...options, global: { headers: { Authorization: authorization } } });
    const { data: organizations, error: organizationsError } = await scoped.rpc("agro_organizaciones");
    if (organizationsError || !organizations?.some((organization: { id: string; roles: string[] }) =>
      organization.id === body.p_org && organization.roles.includes("propietario"))) return respond(denied, 403);

    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, options);
    const { data: hash, error: hashError } = await admin.rpc("agro_hash_limite", { p_valor: `transferencia:${user.id}`, p_tipo: "acceso" });
    if (hashError || typeof hash !== "string") return respond(denied, 503);
    const { data: allowed, error: limitError } = await admin.rpc("agro_reservar_intento", { p_hash: hash });
    if (limitError) return respond(denied, 503);
    if (!allowed) return respond(denied, 429);

    // La contraseña se verifica con Auth; jamás se almacena ni se registra.
    const { data: fresh, error: freshError } = await verification.auth.signInWithPassword({ email: user.email, password: body.password });
    if (freshError || fresh.user?.id !== user.id || !fresh.session) return respond(denied, 401);
    try {
      const ip = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || null;
      const { error } = await admin.rpc("agro_transferir_propiedad", { p_org: body.p_org, p_miembro: body.p_miembro, p_actor: user.id, p_ip: ip });
      if (error) return respond(denied, 403);
      await admin.from("login_attempts").delete().eq("identificador_hash", hash);
      return respond({ success: true });
    } finally {
      await verification.auth.signOut({ scope: "local" });
    }
  } catch {
    return respond(denied, 400);
  }
});
