-- Perfiles de Auth, autorización por organización y bloqueo de acceso.
CREATE SCHEMA IF NOT EXISTS privado;
REVOKE ALL ON SCHEMA privado FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA privado TO authenticated;
CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username text NOT NULL CHECK (username ~ '^[a-zA-Z0-9_]{3,40}$'),
  display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 160),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX profiles_username_ci ON public.profiles (lower(username));
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.profiles FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.profiles TO authenticated;
CREATE POLICY perfil_propio ON public.profiles FOR SELECT TO authenticated USING (id=(SELECT auth.uid()));
CREATE FUNCTION privado.crear_perfil() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  INSERT INTO public.profiles(id,username,display_name)
  VALUES (NEW.id, lower(NEW.raw_user_meta_data->>'username'), COALESCE(NEW.raw_user_meta_data->>'display_name',NEW.raw_user_meta_data->>'username'));
  INSERT INTO public.usuarios(id,nombre_completo,correo) VALUES (NEW.id,COALESCE(NEW.raw_user_meta_data->>'display_name',NEW.raw_user_meta_data->>'username'),NEW.email);
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION privado.crear_perfil() FROM PUBLIC;
CREATE TRIGGER agro_crear_perfil AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION privado.crear_perfil();

CREATE FUNCTION privado.permite_org(org uuid, codigo_permiso text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.miembros_organizacion m
  JOIN public.usuarios u ON u.id=m.usuario_id
  JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
  JOIN public.roles_permisos rp ON rp.organizacion_id=mr.organizacion_id AND rp.rol_id=mr.rol_id
  JOIN public.permisos p ON p.organizacion_id=rp.organizacion_id AND p.id=rp.permiso_id
  WHERE m.organizacion_id=org AND m.usuario_id=(SELECT auth.uid()) AND m.estado='activo' AND u.activo
  AND (codigo_permiso IS NULL OR p.codigo=codigo_permiso)
 );
$$;
REVOKE ALL ON FUNCTION privado.permite_org(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION privado.permite_org(uuid,text) TO authenticated;
DO $$
DECLARE t text;
BEGIN
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='public' AND tablename IN (
 'organizaciones','usuarios','miembros_organizacion','roles','permisos','miembros_roles','roles_permisos','unidades_medida','productores','parcelas','lotes_cultivo','insumos_agricolas','actividades_agricolas','insumos_actividad','movimientos_inventario','eventos_auditoria','cola_sincronizacion','conflictos_sincronizacion','puntos_control_sincronizacion')
 LOOP
   EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
   EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC,anon,authenticated',t);
   IF t IN ('productores','parcelas','lotes_cultivo','insumos_agricolas','actividades_agricolas','insumos_actividad','movimientos_inventario') THEN
     EXECUTE format('GRANT SELECT ON public.%I TO authenticated',t);
     EXECUTE format('CREATE POLICY consulta_autorizada ON public.%I FOR SELECT TO authenticated USING (privado.permite_org(organizacion_id,%L))',t,CASE WHEN t='movimientos_inventario' THEN 'inventario.leer' ELSE t||'.leer' END);
   END IF;
 END LOOP;
END $$;
GRANT SELECT ON public.organizaciones,public.miembros_organizacion,public.unidades_medida TO authenticated;
CREATE POLICY consulta_org ON public.organizaciones FOR SELECT TO authenticated USING (privado.permite_org(id,NULL));
CREATE POLICY consulta_miembro ON public.miembros_organizacion FOR SELECT TO authenticated USING (usuario_id=(SELECT auth.uid()));
CREATE POLICY consulta_unidades ON public.unidades_medida FOR SELECT TO authenticated USING (true);
CREATE INDEX agro_miembro_usuario ON public.miembros_organizacion(usuario_id,estado,organizacion_id);
CREATE INDEX agro_roles_permiso ON public.roles_permisos(organizacion_id,permiso_id);
CREATE INDEX agro_miembros_rol ON public.miembros_roles(organizacion_id,rol_id);

CREATE TABLE public.login_attempts (
 identificador_hash text PRIMARY KEY CHECK (length(identificador_hash)=64),
 contador integer NOT NULL CHECK (contador BETWEEN 0 AND 5),
 ventana_inicio timestamptz NOT NULL DEFAULT now(),
 locked_until timestamptz
);
ALTER TABLE public.login_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.login_attempts FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.login_attempts TO service_role;
-- Reservar un intento antes de consultar Auth. La escritura atómica impide carreras.
CREATE FUNCTION public.agro_reservar_intento(p_hash text) RETURNS boolean
LANGUAGE plpgsql SET search_path='' AS $$
DECLARE fila public.login_attempts;
BEGIN
 INSERT INTO public.login_attempts(identificador_hash,contador) VALUES(p_hash,0) ON CONFLICT DO NOTHING;
 SELECT * INTO fila FROM public.login_attempts WHERE identificador_hash=p_hash FOR UPDATE;
 IF fila.locked_until > now() THEN RETURN false; END IF;
 IF fila.ventana_inicio <= now()-interval '15 minutes' OR fila.locked_until <= now() THEN
   UPDATE public.login_attempts SET contador=1,ventana_inicio=now(),locked_until=NULL WHERE identificador_hash=p_hash;
 ELSE
   UPDATE public.login_attempts SET contador=contador+1,locked_until=CASE WHEN contador+1=5 THEN now()+interval '15 minutes' ELSE NULL END WHERE identificador_hash=p_hash;
 END IF;
 RETURN true;
END;
$$;
REVOKE ALL ON FUNCTION public.agro_reservar_intento(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.agro_reservar_intento(text) TO service_role;

CREATE TABLE public.app_releases (
 channel text NOT NULL CHECK(channel IN ('stable','beta')),
 version_name text NOT NULL CHECK(length(version_name) BETWEEN 1 AND 50),
 version_code integer NOT NULL CHECK(version_code>0),
 min_supported_code integer NOT NULL CHECK(min_supported_code BETWEEN 1 AND version_code),
 apk_path text NOT NULL CHECK(apk_path ~ '^[a-zA-Z0-9_./-]+$' AND apk_path !~ '\.\.' AND apk_path !~ '^/'),
 apk_sha256 text NOT NULL CHECK(apk_sha256 ~ '^[a-f0-9]{64}$'),
 apk_size bigint NOT NULL CHECK(apk_size>0 AND apk_size<=1073741824),
 release_notes text NOT NULL DEFAULT '' CHECK(length(release_notes)<=10000),
 mandatory boolean NOT NULL DEFAULT false,
 rollout_percent integer NOT NULL DEFAULT 100 CHECK(rollout_percent BETWEEN 0 AND 100),
 revoked boolean NOT NULL DEFAULT false,
 published_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(channel,version_code)
);
ALTER TABLE public.app_releases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_releases FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE ON public.app_releases TO service_role;
INSERT INTO storage.buckets(id,name,public) VALUES ('app-releases','app-releases',false) ON CONFLICT DO NOTHING;
CREATE FUNCTION public.agro_organizaciones() RETURNS TABLE(id uuid,nombre text,roles text[]) LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT o.id,o.nombre, COALESCE(array_agg(DISTINCT r.codigo) FILTER (WHERE r.codigo IS NOT NULL),ARRAY[]::text[])
 FROM public.organizaciones o
 JOIN public.miembros_organizacion m ON m.organizacion_id=o.id
 JOIN public.usuarios u ON u.id=m.usuario_id AND u.activo
 LEFT JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
 LEFT JOIN public.roles r ON r.organizacion_id=mr.organizacion_id AND r.id=mr.rol_id
 WHERE m.usuario_id=(SELECT auth.uid()) AND m.estado='activo'
 GROUP BY o.id,o.nombre;
$$;
REVOKE ALL ON FUNCTION public.agro_organizaciones() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agro_organizaciones() TO authenticated;
CREATE TABLE public.app_update_attempts(
 clave text PRIMARY KEY,
 ventana timestamptz NOT NULL,
 contador integer NOT NULL CHECK(contador BETWEEN 1 AND 30)
);
ALTER TABLE public.app_update_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.app_update_attempts FROM PUBLIC,anon,authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.app_update_attempts TO service_role;
CREATE FUNCTION public.agro_limitar_actualizaciones(p_hash text) RETURNS boolean LANGUAGE plpgsql SET search_path='' AS $$
DECLARE aceptado boolean;
BEGIN
 INSERT INTO public.app_update_attempts AS a(clave, ventana, contador)
 VALUES (p_hash,now(),1)
 ON CONFLICT(clave) DO UPDATE SET
 ventana=CASE WHEN a.ventana <= now()-interval '1 minute' THEN now() ELSE a.ventana END,
 contador=CASE WHEN a.ventana <= now()-interval '1 minute' THEN 1 ELSE a.contador+1 END
 WHERE a.ventana <= now()-interval '1 minute' OR a.contador<30
 RETURNING true INTO aceptado;
 RETURN COALESCE(aceptado,false);
END;
$$;
REVOKE ALL ON FUNCTION public.agro_limitar_actualizaciones(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.agro_limitar_actualizaciones(text) TO service_role;

DO $$ BEGIN
 IF to_regprocedure('public.rls_auto_enable()') IS NOT NULL THEN
   EXECUTE 'REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC,anon,authenticated';
 END IF;
END $$;-- Provisionamiento de organización privada para nuevas cuentas verificadas.
CREATE FUNCTION public.agro_organizacion_personal() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=(SELECT auth.uid()); org uuid; rol uuid:=gen_random_uuid(); miembro uuid:=gen_random_uuid(); permiso text; permiso_id uuid;
BEGIN
 IF uid IS NULL THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.usuarios WHERE id=uid AND activo FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT organizacion_id INTO org FROM public.miembros_organizacion WHERE usuario_id=uid AND estado='activo' ORDER BY fecha_creacion LIMIT 1;
 IF org IS NOT NULL THEN RETURN org; END IF;
 IF EXISTS(SELECT 1 FROM public.miembros_organizacion WHERE usuario_id=uid) THEN RAISE EXCEPTION 'Cuenta sin organización activa' USING ERRCODE='42501'; END IF;
 org:=gen_random_uuid();
 INSERT INTO public.organizaciones(id,nombre) VALUES(org,'Organización personal');
 INSERT INTO public.miembros_organizacion(organizacion_id,id,usuario_id) VALUES(org,miembro,uid);
 INSERT INTO public.roles(organizacion_id,id,codigo,nombre) VALUES(org,rol,'propietario','Propietario');
 INSERT INTO public.miembros_roles(organizacion_id,miembro_id,rol_id) VALUES(org,miembro,rol);
 FOR permiso IN SELECT recurso||'.'||accion FROM unnest(ARRAY['productores','parcelas','lotes_cultivo','insumos_agricolas','actividades_agricolas','insumos_actividad']) recurso CROSS JOIN unnest(ARRAY['leer','crear','editar','eliminar']) accion UNION ALL SELECT unnest(ARRAY['inventario.leer','inventario.escribir']) LOOP
   permiso_id:=gen_random_uuid();
   INSERT INTO public.permisos(organizacion_id,id,codigo,nombre) VALUES(org,permiso_id,permiso,permiso);
   INSERT INTO public.roles_permisos(organizacion_id,rol_id,permiso_id) VALUES(org,rol,permiso_id);
 END LOOP;
 INSERT INTO public.unidades_medida(id,nombre,abreviatura) VALUES(gen_random_uuid(),'Kilogramo','kg'),(gen_random_uuid(),'Litro','l'),(gen_random_uuid(),'Unidad','un') ON CONFLICT DO NOTHING;
 RETURN org;
END;
$$;
REVOKE ALL ON FUNCTION public.agro_organizacion_personal() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agro_organizacion_personal() TO authenticated;
