import { createClient } from "npm:@supabase/supabase-js@2.49.4";
const message = {message:"No pudimos comprobar la actualización."};
function response(body: unknown, status=200) {
 return Response.json(body,{status,headers:{"Cache-Control":"no-store"}});
}
Deno.serve(async req => {
 if(req.method!=="POST" || req.headers.has("origin")) return response(message,405);
 try {
  const text=await req.text();
  if(text.length>1024) return response(message,400);
  const {version_code,channel,installation_id}=JSON.parse(text);
  if(!Number.isSafeInteger(version_code) || version_code<1 || !["stable","beta"].includes(channel)) return response(message,400);
  if(installation_id!==undefined && (typeof installation_id!=="string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(installation_id))) return response(message,400);
  const admin=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
  const ip=req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "desconocido";
  const {data:hash,error:hashError}=await admin.rpc("agro_hash_limite",{p_valor:ip,p_tipo:"actualizacion"});
  if(hashError||typeof hash!=="string") return response(message,503);
  const {data:allowed,error:rateError}=await admin.rpc("agro_limitar_actualizaciones",{p_hash:hash});
  if(rateError) return response(message,503);
  if(!allowed) return response(message,429);
  const {data:release,error}=await admin.from("app_releases").select("*").eq("channel",channel).eq("revoked",false).lte("published_at",new Date().toISOString()).gt("version_code",version_code).order("version_code",{ascending:false}).limit(1).maybeSingle();
  if(error) return response(message,503);
  if(!release) return response({update:null});
  const obligatory = release.mandatory || version_code<release.min_supported_code;
  if(!obligatory && release.rollout_percent<100) {
     if(!installation_id) return response({update:null});
     const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(installation_id));
     const cohort=new DataView(digest).getUint32(0)%100;
     if(cohort>=release.rollout_percent) return response({update:null});
  }
  const {data,error:signedError}=await admin.storage.from("app-releases").createSignedUrl(release.apk_path,300);
  if(signedError || !data?.signedUrl) return response(message,503);
  return response({update:{
    version_name:release.version_name,version_code:release.version_code,min_supported_code:release.min_supported_code,
    apk_sha256:release.apk_sha256,apk_size:release.apk_size,release_notes:release.release_notes,mandatory:obligatory,url:data.signedUrl
  }});
 } catch {return response(message,400);}
});

