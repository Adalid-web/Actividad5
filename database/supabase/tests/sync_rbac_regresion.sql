-- Ejecutar después de las dos migraciones RBAC. Los usuarios y datos son efímeros.
BEGIN;
DO $$
DECLARE propietario uuid:=gen_random_uuid(); productor uuid:=gen_random_uuid(); externo uuid:=gen_random_uuid();
 org uuid; org_externo uuid; codigo text; propio uuid:=gen_random_uuid(); ajeno uuid:=gen_random_uuid();
 parcela_propia uuid:=gen_random_uuid(); parcela_ajena uuid:=gen_random_uuid(); actividad uuid:=gen_random_uuid();
 cliente uuid:=gen_random_uuid(); operacion jsonb; snapshot jsonb; alcance bigint; prueba text:=substr(replace(gen_random_uuid()::text,'-',''),1,12);
BEGIN
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(propietario,'qa_owner_'||prueba||'@example.invalid',now(),jsonb_build_object('username','qa_owner_'||prueba));
 PERFORM set_config('request.jwt.claim.sub',propietario::text,true);
 SELECT id INTO org FROM public.agro_organizaciones();
 IF org IS NULL OR privado.rol_org(org,propietario)<>'propietario' THEN RAISE EXCEPTION 'Registro propietario incorrecto'; END IF;
 codigo:=public.agro_invitar(org,'productor',NULL)->>'codigo';
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(productor,'qa_producer_'||prueba||'@example.invalid',now(),jsonb_build_object('username','qa_producer_'||prueba,'invitation_code',codigo,'role','owner'));
 IF privado.rol_org(org,productor)<>'productor' THEN RAISE EXCEPTION 'La invitación no respeta rol'; END IF;
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(externo,'qa_external_'||prueba||'@example.invalid',now(),jsonb_build_object('username','qa_external_'||prueba));
 SELECT organizacion_id INTO org_externo FROM public.miembros_organizacion WHERE usuario_id=externo;
 INSERT INTO public.productores(organizacion_id,id,nombre_completo) VALUES(org,propio,'Ficha propia'),(org,ajeno,'Ficha ajena');
 PERFORM public.agro_vincular_productor(org,propio,productor);
 INSERT INTO public.parcelas(organizacion_id,id,productor_id,nombre,superficie_ha) VALUES(org,parcela_propia,propio,'Propia',1),(org,parcela_ajena,ajeno,'Ajena',1);
 PERFORM set_config('request.jwt.claim.sub',productor::text,true);
 snapshot:=public.agro_sync_inicial(org);
 alcance:=public.agro_alcance(org);
 IF jsonb_array_length(snapshot->'recursos'->'productores')<>1 OR snapshot->'recursos'->'productores'->0->>'id'<>propio::text OR jsonb_array_length(snapshot->'recursos'->'parcelas')<>1 THEN RAISE EXCEPTION 'Snapshot expuso datos ajenos'; END IF;
 BEGIN
  PERFORM public.agro_sync_inicial(org_externo);
  RAISE EXCEPTION 'Se permitió lectura en otra organización';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM public.agro_invitar(org,'administrador',NULL);
  RAISE EXCEPTION 'Productor pudo invitar'; 
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 operacion:=jsonb_build_object('idOperacion',gen_random_uuid(),'organizacionId',org,'entidad','actividadesAgricolas','entidadId',actividad,'tipoOperacion','crear','versionBase',0,'payload',jsonb_build_object('parcelaId',parcela_ajena,'loteCultivoId',NULL,'titulo','Actividad QA','descripcion','Prueba','fechaProgramada',now(),'estadoActividad','pendiente'));
 BEGIN
  PERFORM public.agro_sync_push(org,cliente,jsonb_build_array(operacion));
  RAISE EXCEPTION 'Productor pudo crear actividad de otra ficha';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 operacion:=jsonb_set(operacion,'{payload,parcelaId}',to_jsonb(parcela_propia));
 PERFORM public.agro_sync_push(org,cliente,jsonb_build_array(operacion));
 IF NOT EXISTS(SELECT 1 FROM public.actividades_agricolas WHERE organizacion_id=org AND id=actividad AND creado_por=productor) THEN RAISE EXCEPTION 'No se registró autoría'; END IF;
 EXECUTE 'SET LOCAL ROLE authenticated';
 IF (SELECT count(*) FROM public.productores WHERE organizacion_id=org)<>1 OR EXISTS(SELECT 1 FROM public.parcelas WHERE organizacion_id=org AND id=parcela_ajena) THEN RAISE EXCEPTION 'Falló política RLS directa'; END IF;
 EXECUTE 'RESET ROLE';
 PERFORM set_config('request.jwt.claim.sub',propietario::text,true);
 PERFORM public.agro_vincular_productor(org,propio,NULL);
 PERFORM set_config('request.jwt.claim.sub',productor::text,true);
 IF public.agro_alcance(org)<=alcance OR jsonb_array_length(public.agro_sync_inicial(org)->'recursos'->'productores')<>0 THEN RAISE EXCEPTION 'Cambio de alcance no invalida datos'; END IF;
 RAISE NOTICE 'RBAC sync: propietario, productor, aislamiento, creación y RLS verificados';
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;