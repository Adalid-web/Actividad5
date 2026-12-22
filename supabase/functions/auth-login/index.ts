import { createClient } from "npm:@supabase/supabase-js@2.49.4";

const error = { message: "No pudimos iniciar sesión. Inténtalo de nuevo." };
function response(body: unknown, status = 200) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}
async function hash(admin: ReturnType<typeof createClient>, value: string): Promise<string> {
  const {data,error} = await admin.rpc("agro_hash_limite",{p_valor:value,p_tipo:"acceso"});
  if (error || typeof data !== "string") throw new Error("configuration");
  return data;
}
Deno.serve(async req => {
  if (req.method !== "POST" || req.headers.has("origin")) return response(error,405);
  try {
    const raw = await req.text();
    if (raw.length > 2048) return response(error,400);
    const { identifier, password } = JSON.parse(raw);
    if (typeof identifier !== "string" || typeof password !== "string" || identifier.length > 254 || identifier.trim().length < 3 || !password || new TextEncoder().encode(password).length > 72) return response(error,400);
    const options = {auth:{persistSession:false,autoRefreshToken:false}};
    const url = Deno.env.get("SUPABASE_URL")!;
    const admin = createClient(url,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,options);
    const client = createClient(url,Deno.env.get("SUPABASE_ANON_KEY")!,options);
    const name = identifier.trim().toLowerCase();
    const inputHash=await hash(admin,name);
    const {data: permitido,error: limitError} = await admin.rpc("agro_reservar_intento",{p_hash:inputHash});
    if (limitError) return response(error,503);
    if (!permitido) return response(error,429);
    let email = name;
    if (!name.includes("@")) {
      if (!/^[a-z0-9_]{3,40}$/.test(name)) return response(error,401);
      const {data:profile} = await admin.from("profiles").select("id").eq("username",name).maybeSingle();
      const {data:user} = profile ? await admin.auth.admin.getUserById(profile.id) : {data:null};
      email = user?.user?.email ?? "no-encontrado@invalid.invalid";
    }
    const emailHash=await hash(admin,email.toLowerCase());
    if (emailHash!==inputHash && email!=="no-encontrado@invalid.invalid") {
      const {data: permitido,error} = await admin.rpc("agro_reservar_intento",{p_hash:emailHash});
      if (error || !permitido) return response({message:"No pudimos iniciar sesión. Inténtalo de nuevo."},429);
    }
    const {data,error: authError}=await client.auth.signInWithPassword({email,password});
    if (authError || !data.session) return response(error,401);
    await admin.from("login_attempts").delete().in("identificador_hash",[inputHash,emailHash]);
    return response({access_token:data.session.access_token,refresh_token:data.session.refresh_token});
  } catch { return response(error,400); }
});

