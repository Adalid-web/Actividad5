-- Integración RBAC: todos los cambios de prueba se revierten; no se envían correos.
BEGIN;
DO $$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); d uuid:=gen_random_uuid();
 org uuid; externa uuid; miembro_b uuid; miembro_c uuid; rol_owner uuid; codigo text; vencido text;
 pref text:=substr(replace(gen_random_uuid()::text,'-',''),1,10);
BEGIN
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(a,'rbac_a_'||pref||'@example.invalid',now(),jsonb_build_object('username','rbac_a_'||pref,'role','administrador','organization_id',gen_random_uuid()));
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 SELECT id INTO org FROM public.agro_organizaciones();
 IF org IS NULL OR privado.rol_org(org,a)<>'propietario' THEN RAISE EXCEPTION 'Alta pública no atómica'; END IF;
 codigo:=public.agro_invitar(org,'administrador','rbac_b_'||pref||'@example.invalid')->>'codigo';
 BEGIN
  INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(d,'wrong_'||pref||'@example.invalid',now(),jsonb_build_object('username','rbac_d_'||pref,'invitation_code',codigo));
  RAISE EXCEPTION 'Se consumió invitación con correo incorrecto';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(b,'rbac_b_'||pref||'@example.invalid',now(),jsonb_build_object('username','rbac_b_'||pref,'invitation_code',codigo,'role','owner'));
 IF privado.rol_org(org,b)<>'administrador' THEN RAISE EXCEPTION 'Rol de invitación alterado'; END IF;
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(c,'rbac_c_'||pref||'@example.invalid',now(),jsonb_build_object('username','rbac_c_'||pref));
 SELECT organizacion_id INTO externa FROM public.miembros_organizacion WHERE usuario_id=c;
 PERFORM set_config('request.jwt.claim.sub',c::text,true);
 BEGIN PERFORM public.agro_aceptar_invitacion(codigo); RAISE EXCEPTION 'Código reutilizado'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.agro_equipo(org); RAISE EXCEPTION 'Equipo de otra organización visible'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',a::text,true);
 vencido:=public.agro_invitar(org,'tecnico',NULL)->>'codigo';
 UPDATE privado.invitaciones SET expira_en=now()-interval '1 second' WHERE codigo_hash=sha256(convert_to(vencido,'UTF8'));
 PERFORM set_config('request.jwt.claim.sub',c::text,true);
 BEGIN PERFORM public.agro_aceptar_invitacion(vencido); RAISE EXCEPTION 'Código vencido permitido'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',b::text,true);
 IF (SELECT count(*) FROM public.agro_equipo(org))<>2 THEN RAISE EXCEPTION 'No lista a compañeros de equipo'; END IF;
 BEGIN PERFORM public.agro_invitar(org,'propietario',NULL); RAISE EXCEPTION 'Admin pudo invitar propietario'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT id INTO miembro_b FROM public.miembros_organizacion WHERE organizacion_id=org AND usuario_id=b;
 SELECT id INTO miembro_c FROM public.miembros_organizacion WHERE organizacion_id=externa AND usuario_id=c;
 BEGIN PERFORM public.agro_cambiar_rol(org,miembro_b,'propietario'); RAISE EXCEPTION 'Admin pudo escalar'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF has_function_privilege('authenticated','public.agro_transferir_propiedad(uuid,uuid,uuid,inet)','EXECUTE') THEN RAISE EXCEPTION 'RPC de transferencia expuesta'; END IF;
 BEGIN PERFORM public.agro_transferir_propiedad(org,miembro_b,b,NULL); RAISE EXCEPTION 'Administrador transfirió'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT r.id INTO rol_owner FROM public.roles r WHERE r.organizacion_id=org AND r.codigo='propietario';
 BEGIN UPDATE public.miembros_roles SET rol_id=rol_owner,codigo_rol='propietario' WHERE organizacion_id=org AND miembro_id=miembro_b; RAISE EXCEPTION 'Dos propietarios permitidos'; EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM public.agro_transferir_propiedad(org,miembro_b,a,'192.0.2.1');
 IF privado.rol_org(org,a)<>'administrador' OR privado.rol_org(org,b)<>'propietario' THEN RAISE EXCEPTION 'Transferencia no degradó al anterior'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.eventos_auditoria WHERE organizacion_id=org AND tipo_evento='propiedad.transferida' AND direccion_ip='192.0.2.1'::inet) THEN RAISE EXCEPTION 'Sin auditoría de transferencia'; END IF;
 BEGIN UPDATE public.eventos_auditoria SET tipo_evento='alterado' WHERE organizacion_id=org; RAISE EXCEPTION 'Auditoría modificable'; EXCEPTION WHEN raise_exception THEN IF SQLERRM='Auditoría modificable' THEN RAISE; END IF; END;
END $$;
-- Dispara restricciones diferidas antes del rollback de los fixtures.
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
