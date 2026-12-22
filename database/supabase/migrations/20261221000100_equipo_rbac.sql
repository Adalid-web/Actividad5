-- RBAC multi-tenant. Canonical codes reside in the membership assignment.
ALTER TABLE public.miembros_roles ADD COLUMN codigo_rol text;
UPDATE public.miembros_roles mr SET codigo_rol=r.codigo
FROM public.roles r WHERE r.organizacion_id=mr.organizacion_id AND r.id=mr.rol_id;
ALTER TABLE public.miembros_roles ALTER COLUMN codigo_rol SET NOT NULL;
ALTER TABLE public.miembros_roles ADD CONSTRAINT miembro_rol_canonico CHECK(codigo_rol IN ('propietario','administrador','tecnico','productor'));
ALTER TABLE public.roles ADD CONSTRAINT rol_canonico CHECK(codigo IN ('propietario','administrador','tecnico','productor'));
ALTER TABLE public.roles ADD CONSTRAINT rol_identidad_codigo UNIQUE(organizacion_id,id,codigo);
ALTER TABLE public.miembros_roles ADD CONSTRAINT miembro_rol_codigo_fk FOREIGN KEY(organizacion_id,rol_id,codigo_rol) REFERENCES public.roles(organizacion_id,id,codigo);
CREATE UNIQUE INDEX agro_un_propietario ON public.miembros_roles(organizacion_id) WHERE codigo_rol='propietario';
CREATE UNIQUE INDEX agro_un_rol_por_miembro ON public.miembros_roles(organizacion_id,miembro_id);
ALTER TABLE public.eventos_auditoria ADD COLUMN direccion_ip inet;

CREATE FUNCTION privado.ip_solicitud() RETURNS inet LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE cab jsonb; v text;
BEGIN
 cab:=COALESCE(NULLIF(current_setting('request.headers',true),''),'{}')::jsonb;
 v:=split_part(COALESCE(cab->>'x-forwarded-for',''),',',1);
 RETURN COALESCE(NULLIF(trim(v),'')::inet,inet_client_addr());
 EXCEPTION WHEN invalid_text_representation THEN RETURN inet_client_addr();
END $$;
CREATE FUNCTION privado.auditoria_ip() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN NEW.direccion_ip:=COALESCE(NEW.direccion_ip,privado.ip_solicitud()); RETURN NEW; END $$;
CREATE TRIGGER agro_auditoria_ip BEFORE INSERT ON public.eventos_auditoria FOR EACH ROW EXECUTE FUNCTION privado.auditoria_ip();

CREATE FUNCTION privado.rol_org(p_org uuid,p_usuario uuid DEFAULT auth.uid()) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT mr.codigo_rol
 FROM public.miembros_organizacion m
 JOIN public.usuarios u ON u.id=m.usuario_id AND u.activo JOIN auth.users a ON a.id=u.id AND a.email_confirmed_at IS NOT NULL
 JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
 WHERE m.organizacion_id=p_org AND m.usuario_id=p_usuario AND m.estado='activo';
$$;
REVOKE ALL ON FUNCTION privado.rol_org(uuid,uuid) FROM PUBLIC,anon;
REVOKE EXECUTE ON FUNCTION privado.rol_org(uuid,uuid) FROM authenticated;

CREATE FUNCTION privado.configurar_roles(p_org uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 INSERT INTO public.roles(organizacion_id,id,codigo,nombre)
 SELECT p_org,gen_random_uuid(),v.codigo,v.nombre
 FROM (VALUES ('propietario','Propietario'),('administrador','Administrador'),('tecnico','Técnico de campo'),('productor','Productor')) v(codigo,nombre)
 ON CONFLICT(organizacion_id,codigo) DO NOTHING;
 INSERT INTO public.permisos(organizacion_id,id,codigo,nombre)
 SELECT p_org,gen_random_uuid(),codigo,codigo FROM (
 SELECT recurso||'.'||accion codigo FROM unnest(ARRAY['productores','parcelas','lotes_cultivo','insumos_agricolas','actividades_agricolas','insumos_actividad']) recurso CROSS JOIN unnest(ARRAY['leer','crear','editar','eliminar']) accion
 UNION ALL SELECT unnest(ARRAY['inventario.leer','inventario.escribir','usuarios.leer','usuarios.gestionar','roles.gestionar','auditoria.leer','sincronizacion.usar'])
 ) p ON CONFLICT(organizacion_id,codigo) DO NOTHING;
 INSERT INTO public.roles_permisos(organizacion_id,rol_id,permiso_id)
 SELECT p_org,r.id,p.id FROM public.roles r JOIN public.permisos p ON p.organizacion_id=r.organizacion_id
 WHERE r.organizacion_id=p_org AND (
 r.codigo IN ('propietario','administrador') AND (r.codigo='propietario' OR p.codigo<>'roles.gestionar')
 OR r.codigo='tecnico' AND (
 p.codigo IN ('productores.leer','parcelas.leer','lotes_cultivo.leer','insumos_agricolas.leer','inventario.leer','usuarios.leer','sincronizacion.usar')
 OR p.codigo LIKE 'actividades_agricolas.%' OR p.codigo LIKE 'insumos_actividad.%')
 OR r.codigo='productor' AND p.codigo IN ('productores.leer','parcelas.leer','lotes_cultivo.leer','actividades_agricolas.leer','actividades_agricolas.crear','actividades_agricolas.editar','usuarios.leer','sincronizacion.usar')
 ) ON CONFLICT DO NOTHING;
END $$;
REVOKE ALL ON FUNCTION privado.configurar_roles(uuid) FROM PUBLIC,anon,authenticated;
SELECT privado.configurar_roles(id) FROM public.organizaciones;

CREATE FUNCTION privado.asignar_rol(p_org uuid,p_miembro uuid,p_rol text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE rid uuid;
BEGIN
 SELECT id INTO rid FROM public.roles WHERE organizacion_id=p_org AND codigo=p_rol;
 IF rid IS NULL THEN RAISE EXCEPTION 'Rol inválido' USING ERRCODE='22023'; END IF;
 DELETE FROM public.miembros_roles WHERE organizacion_id=p_org AND miembro_id=p_miembro;
 INSERT INTO public.miembros_roles(organizacion_id,miembro_id,rol_id,codigo_rol) VALUES(p_org,p_miembro,rid,p_rol);
END $$;
REVOKE ALL ON FUNCTION privado.asignar_rol(uuid,uuid,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION privado.crear_organizacion(p_uid uuid,p_nombre text DEFAULT 'Organización personal') RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE org uuid:=gen_random_uuid(); miembro uuid:=gen_random_uuid();
BEGIN
 INSERT INTO public.organizaciones(id,nombre) VALUES(org,p_nombre);
 PERFORM privado.configurar_roles(org);
 INSERT INTO public.miembros_organizacion(organizacion_id,id,usuario_id) VALUES(org,miembro,p_uid);
 PERFORM privado.asignar_rol(org,miembro,'propietario');
 INSERT INTO public.unidades_medida(id,nombre,abreviatura) VALUES(gen_random_uuid(),'Kilogramo','kg'),(gen_random_uuid(),'Litro','l'),(gen_random_uuid(),'Unidad','un') ON CONFLICT DO NOTHING;
 RETURN org;
END $$;
REVOKE ALL ON FUNCTION privado.crear_organizacion(uuid,text) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.agro_organizacion_personal() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE uid uuid:=auth.uid(); org uuid;
BEGIN
 IF uid IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users WHERE id=uid AND email_confirmed_at IS NOT NULL) THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.usuarios WHERE id=uid AND activo FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT organizacion_id INTO org FROM public.miembros_organizacion WHERE usuario_id=uid AND estado='activo' ORDER BY fecha_creacion LIMIT 1;
 IF org IS NOT NULL THEN RETURN org; END IF;
 IF EXISTS(SELECT 1 FROM public.miembros_organizacion WHERE usuario_id=uid) THEN RAISE EXCEPTION 'Cuenta sin organización activa' USING ERRCODE='42501'; END IF;
 RETURN privado.crear_organizacion(uid);
END $$;

CREATE TABLE privado.invitaciones (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 organizacion_id uuid NOT NULL REFERENCES public.organizaciones(id),
 codigo_hash bytea NOT NULL UNIQUE CHECK(octet_length(codigo_hash)=32),
 rol text NOT NULL CHECK(rol IN ('administrador','tecnico','productor')),
 correo text,
 creador uuid NOT NULL,
 creada_en timestamptz NOT NULL DEFAULT now(),
 expira_en timestamptz NOT NULL DEFAULT now()+interval '24 hours',
 usada_en timestamptz,
 usuario_aceptado uuid,
 FOREIGN KEY(organizacion_id,creador) REFERENCES public.miembros_organizacion(organizacion_id,usuario_id),
 CHECK((usada_en IS NULL)=(usuario_aceptado IS NULL))
);
ALTER TABLE privado.invitaciones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON privado.invitaciones FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.agro_invitar(p_org uuid,p_rol text,p_correo text DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); rol_actor text; codigo text; exp timestamptz; invitacion uuid;
BEGIN
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 rol_actor:=privado.rol_org(p_org,actor);
 IF rol_actor IS NULL OR rol_actor NOT IN ('propietario','administrador') OR p_rol IS NULL OR p_rol NOT IN ('administrador','tecnico','productor') THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 IF p_correo IS NOT NULL AND (length(trim(p_correo))>254 OR trim(p_correo) !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$') THEN RAISE EXCEPTION 'Correo inválido' USING ERRCODE='22023'; END IF;
 IF (SELECT count(*) FROM privado.invitaciones WHERE organizacion_id=p_org AND creador=actor AND creada_en>now()-interval '1 hour')>=30 THEN RAISE EXCEPTION 'Límite de invitaciones'; END IF;
 codigo:=encode(extensions.gen_random_bytes(24),'hex');
 INSERT INTO privado.invitaciones(organizacion_id,codigo_hash,rol,correo,creador)
 VALUES(p_org,sha256(convert_to(codigo,'UTF8')),p_rol,lower(trim(p_correo)),actor) RETURNING id,expira_en INTO invitacion,exp;
 INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json) VALUES(p_org,gen_random_uuid(),actor,'invitacion.creada','roles',invitacion,jsonb_build_object('rol',p_rol));
 RETURN jsonb_build_object('codigo',codigo,'expira_en',exp);
END $$;

CREATE FUNCTION privado.reclamar_invitacion(p_uid uuid,p_codigo text,p_correo text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE inv privado.invitaciones; org uuid; miembro uuid:=gen_random_uuid();
BEGIN
 IF p_codigo IS NULL OR p_codigo !~ '^[a-f0-9]{48}$' THEN RAISE EXCEPTION 'Invitación no disponible' USING ERRCODE='22023'; END IF;
 SELECT organizacion_id INTO org FROM privado.invitaciones WHERE codigo_hash=sha256(convert_to(p_codigo,'UTF8'));
 PERFORM 1 FROM public.organizaciones WHERE id=org FOR UPDATE;
 SELECT * INTO inv FROM privado.invitaciones WHERE codigo_hash=sha256(convert_to(p_codigo,'UTF8')) FOR UPDATE;
 IF NOT FOUND OR inv.usada_en IS NOT NULL OR inv.expira_en<=now() OR (inv.correo IS NOT NULL AND inv.correo IS DISTINCT FROM lower(trim(p_correo))) OR COALESCE(privado.rol_org(inv.organizacion_id,inv.creador),'') NOT IN ('propietario','administrador') OR EXISTS(SELECT 1 FROM public.miembros_organizacion WHERE organizacion_id=inv.organizacion_id AND usuario_id=p_uid)
 THEN RAISE EXCEPTION 'Invitación no disponible' USING ERRCODE='22023'; END IF;
 INSERT INTO public.miembros_organizacion(organizacion_id,id,usuario_id) VALUES(inv.organizacion_id,miembro,p_uid);
 PERFORM privado.asignar_rol(inv.organizacion_id,miembro,inv.rol);
 UPDATE privado.invitaciones SET usada_en=now(),usuario_aceptado=p_uid WHERE id=inv.id;
 INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json) VALUES(inv.organizacion_id,gen_random_uuid(),p_uid,'invitacion.aceptada','roles',miembro,jsonb_build_object('rol',inv.rol));
 RETURN inv.organizacion_id;
END $$;
REVOKE ALL ON FUNCTION privado.reclamar_invitacion(uuid,text,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.agro_aceptar_invitacion(p_codigo text) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); correo text;
BEGIN
 SELECT u.email INTO correo FROM auth.users u JOIN public.usuarios p ON p.id=u.id AND p.activo WHERE u.id=actor AND u.email_confirmed_at IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 RETURN privado.reclamar_invitacion(actor,lower(trim(p_codigo)),correo);
END $$;

-- Public signup atomically creates only a new personal organization, or redeems
-- a high-entropy, expiring invitation; role and organization metadata are ignored.
CREATE OR REPLACE FUNCTION privado.crear_perfil() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE codigo text:=NULLIF(trim(NEW.raw_user_meta_data->>'invitation_code'),'');
BEGIN
 INSERT INTO public.profiles(id,username,display_name) VALUES(NEW.id,lower(NEW.raw_user_meta_data->>'username'),COALESCE(NEW.raw_user_meta_data->>'display_name',NEW.raw_user_meta_data->>'username'));
 INSERT INTO public.usuarios(id,nombre_completo,correo) VALUES(NEW.id,COALESCE(NEW.raw_user_meta_data->>'display_name',NEW.raw_user_meta_data->>'username'),NEW.email);
 IF codigo IS NULL THEN PERFORM privado.crear_organizacion(NEW.id);
 ELSE PERFORM privado.reclamar_invitacion(NEW.id,lower(codigo),NEW.email); END IF;
 RETURN NEW;
END $$;

CREATE FUNCTION public.agro_equipo(p_org uuid) RETURNS TABLE(id uuid,miembro_id uuid,username text,nombre text,correo text,rol text,estado text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); actor_rol text:=privado.rol_org(p_org,actor);
BEGIN
 IF actor_rol IS NULL THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT u.id,m.id,p.username,p.display_name,CASE WHEN actor_rol IN ('propietario','administrador') OR u.id=actor THEN u.correo ELSE NULL END,mr.codigo_rol,m.estado
 FROM public.miembros_organizacion m JOIN public.usuarios u ON u.id=m.usuario_id JOIN public.profiles p ON p.id=u.id JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id WHERE m.organizacion_id=p_org AND (m.estado='activo' OR actor_rol IN ('propietario','administrador')) ORDER BY CASE mr.codigo_rol WHEN 'propietario' THEN 0 WHEN 'administrador' THEN 1 ELSE 2 END,p.display_name;
END $$;
CREATE FUNCTION public.agro_cambiar_rol(p_org uuid,p_miembro uuid,p_rol text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); actor_rol text; anterior text; uid uuid;
BEGIN
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 actor_rol:=privado.rol_org(p_org,actor);
 SELECT mr.codigo_rol,m.usuario_id INTO anterior,uid FROM public.miembros_organizacion m JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id WHERE m.organizacion_id=p_org AND m.id=p_miembro AND m.estado='activo';
 IF actor_rol IS NULL OR actor_rol NOT IN ('propietario','administrador') OR anterior IS NULL OR anterior='propietario' OR uid=actor OR p_rol IS NULL OR p_rol NOT IN ('administrador','tecnico','productor') THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 PERFORM privado.asignar_rol(p_org,p_miembro,p_rol);
 INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json) VALUES(p_org,gen_random_uuid(),actor,'rol.modificado','roles',p_miembro,jsonb_build_object('anterior',anterior,'nuevo',p_rol));
END $$;

CREATE FUNCTION public.agro_transferir_propiedad(p_org uuid,p_miembro uuid,p_actor uuid,p_ip inet DEFAULT NULL) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE anterior uuid; nuevo uuid;
BEGIN
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 IF privado.rol_org(p_org,p_actor) IS DISTINCT FROM 'propietario' THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT id INTO anterior FROM public.miembros_organizacion WHERE organizacion_id=p_org AND usuario_id=p_actor AND estado='activo';
 SELECT m.usuario_id INTO nuevo FROM public.miembros_organizacion m JOIN public.usuarios u ON u.id=m.usuario_id AND u.activo JOIN auth.users a ON a.id=u.id AND a.email_confirmed_at IS NOT NULL WHERE m.organizacion_id=p_org AND m.id=p_miembro AND m.estado='activo';
 IF nuevo IS NULL OR nuevo=p_actor OR privado.rol_org(p_org,nuevo) IS NULL THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 PERFORM privado.asignar_rol(p_org,anterior,'administrador');
 PERFORM privado.asignar_rol(p_org,p_miembro,'propietario');
 INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json,direccion_ip) VALUES(p_org,gen_random_uuid(),p_actor,'propiedad.transferida','roles',p_miembro,jsonb_build_object('anterior',anterior),p_ip);
END $$;
REVOKE ALL ON FUNCTION public.agro_equipo(uuid),public.agro_invitar(uuid,text,text),public.agro_aceptar_invitacion(text),public.agro_cambiar_rol(uuid,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agro_equipo(uuid),public.agro_invitar(uuid,text,text),public.agro_aceptar_invitacion(text),public.agro_cambiar_rol(uuid,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.agro_transferir_propiedad(uuid,uuid,uuid,inet) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.agro_transferir_propiedad(uuid,uuid,uuid,inet) TO service_role;

-- Authorization for legacy and new endpoints uses the verified account and current membership.
CREATE OR REPLACE FUNCTION privado.permite_org(org uuid,codigo_permiso text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(
  SELECT 1 FROM public.miembros_organizacion m
  JOIN public.usuarios u ON u.id=m.usuario_id AND u.activo
  JOIN auth.users a ON a.id=u.id AND a.email_confirmed_at IS NOT NULL
  JOIN public.miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
  JOIN public.roles_permisos rp ON rp.organizacion_id=mr.organizacion_id AND rp.rol_id=mr.rol_id
  JOIN public.permisos p ON p.organizacion_id=rp.organizacion_id AND p.id=rp.permiso_id
  WHERE m.organizacion_id=org AND m.usuario_id=auth.uid() AND m.estado='activo'
  AND mr.codigo_rol IN ('propietario','administrador','tecnico','productor') AND (codigo_permiso IS NULL OR p.codigo=codigo_permiso)
 );
$$;

REVOKE ALL ON FUNCTION privado.ip_solicitud(),privado.auditoria_ip() FROM PUBLIC,anon,authenticated;

-- Deferred so a transfer can demote its previous owner before assigning the next.
CREATE FUNCTION privado.validar_propietario() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE org uuid;
BEGIN
 IF TG_TABLE_NAME='organizaciones' THEN
   org:=CASE WHEN TG_OP='DELETE' THEN OLD.id ELSE NEW.id END;
 ELSE
   org:=CASE WHEN TG_OP='DELETE' THEN OLD.organizacion_id ELSE NEW.organizacion_id END;
 END IF;
 IF EXISTS(SELECT 1 FROM public.organizaciones WHERE id=org) AND (
   SELECT count(*) FROM public.miembros_roles mr
   JOIN public.miembros_organizacion m ON m.organizacion_id=mr.organizacion_id AND m.id=mr.miembro_id
   WHERE mr.organizacion_id=org AND mr.codigo_rol='propietario' AND m.estado='activo'
 )<>1 THEN RAISE EXCEPTION 'La organización requiere exactamente un propietario activo' USING ERRCODE='23514'; END IF;
 IF TG_TABLE_NAME<>'organizaciones' AND TG_OP='UPDATE' THEN
   IF OLD.organizacion_id<>NEW.organizacion_id THEN RAISE EXCEPTION 'No se permite cambiar la organización'; END IF;
 END IF;
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION privado.validar_propietario() FROM PUBLIC,anon,authenticated;
CREATE CONSTRAINT TRIGGER agro_propietario_org AFTER INSERT ON public.organizaciones DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION privado.validar_propietario();
CREATE CONSTRAINT TRIGGER agro_propietario_rol AFTER INSERT OR UPDATE OR DELETE ON public.miembros_roles DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION privado.validar_propietario();
CREATE CONSTRAINT TRIGGER agro_propietario_miembro AFTER INSERT OR UPDATE OR DELETE ON public.miembros_organizacion DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION privado.validar_propietario();
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM public.organizaciones o WHERE 1<>(SELECT count(*) FROM public.miembros_roles mr JOIN public.miembros_organizacion m ON m.organizacion_id=mr.organizacion_id AND m.id=mr.miembro_id WHERE mr.organizacion_id=o.id AND mr.codigo_rol='propietario' AND m.estado='activo')) THEN
   RAISE EXCEPTION 'Hay organizaciones sin propietario activo; reparar antes de aplicar RBAC' USING ERRCODE='23514';
 END IF;
END $$;