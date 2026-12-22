-- Ensayo sin datos reales y sin correos: propietario recibe todo lo registrado por un administrador.
BEGIN;
DO $$
DECLARE owner_id uuid:=gen_random_uuid(); admin_id uuid:=gen_random_uuid(); outsider_id uuid:=gen_random_uuid();
 org uuid; externa uuid; invite text; suf text:=substr(replace(gen_random_uuid()::text,'-',''),1,10);
 p uuid:=gen_random_uuid(); parcela uuid:=gen_random_uuid(); lote uuid:=gen_random_uuid(); insumo uuid:=gen_random_uuid(); act uuid:=gen_random_uuid(); mov uuid:=gen_random_uuid(); unidad uuid; cliente uuid:=gen_random_uuid();
 ops jsonb; snap jsonb; cursor_actual bigint; consumo jsonb;
BEGIN
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(owner_id,'qa_share_owner_'||suf||'@example.invalid',now(),jsonb_build_object('username','qa_share_owner_'||suf));
 PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
 SELECT id INTO org FROM public.agro_organizaciones();
 invite:=public.agro_invitar(org,'administrador',NULL)->>'codigo';
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(admin_id,'qa_share_admin_'||suf||'@example.invalid',now(),jsonb_build_object('username','qa_share_admin_'||suf,'invitation_code',invite));
 INSERT INTO auth.users(id,email,email_confirmed_at,raw_user_meta_data) VALUES(outsider_id,'qa_share_out_'||suf||'@example.invalid',now(),jsonb_build_object('username','qa_share_out_'||suf));
 SELECT organizacion_id INTO externa FROM public.miembros_organizacion WHERE usuario_id=outsider_id;
 SELECT id INTO unidad FROM public.unidades_medida WHERE abreviatura='kg' LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',admin_id::text,true);
 ops:=(SELECT jsonb_agg(jsonb_build_object('idOperacion',gen_random_uuid(),'organizacionId',org,'entidad',x.entidad,'entidadId',x.id,'tipoOperacion','crear','versionBase',0,'payload',x.payload) ORDER BY x.orden) FROM (VALUES
  (1,'productores',p,jsonb_build_object('nombreCompleto','Productor QA','comunidad','Tarija','telefono',NULL)),
  (2,'parcelas',parcela,jsonb_build_object('productorId',p,'nombre','Parcela QA','superficieHa',2,'ubicacion','Tarija')),
  (3,'lotesCultivo',lote,jsonb_build_object('parcelaId',parcela,'cultivo','Maíz','variedad','QA','fechaSiembra',now(),'fechaCosecha',NULL,'estadoCultivo','planificado')),
  (4,'insumosAgricolas',insumo,jsonb_build_object('nombre','Insumo QA','categoria','QA','unidadMedidaId',unidad,'stockMinimo',1)),
  (5,'actividadesAgricolas',act,jsonb_build_object('parcelaId',parcela,'loteCultivoId',lote,'titulo','Actividad QA','descripcion','Prueba','fechaProgramada',now(),'estadoActividad','pendiente')),
  (6,'movimientosInventario',mov,jsonb_build_object('insumoId',insumo,'tipoMovimiento','entrada','cantidad',3,'movimientoRevertidoId',NULL,'motivo','Prueba'))
 ) x(orden,entidad,id,payload));
 PERFORM public.agro_sync_push(org,cliente,ops);
 PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
 snap:=public.agro_sync_inicial(org);
 IF jsonb_array_length(snap->'recursos'->'productores')<>1 OR jsonb_array_length(snap->'recursos'->'parcelas')<>1 OR jsonb_array_length(snap->'recursos'->'lotesCultivo')<>1 OR jsonb_array_length(snap->'recursos'->'insumosAgricolas')<>1 OR jsonb_array_length(snap->'recursos'->'actividadesAgricolas')<>1 OR jsonb_array_length(snap->'movimientos')<>1 THEN RAISE EXCEPTION 'Propietario no recibió todos los registros del administrador'; END IF;
 IF jsonb_array_length(public.agro_sync_pull(org,gen_random_uuid(),0,100))<>6 THEN RAISE EXCEPTION 'Pull no recibe cambios de otro actor'; END IF;
 PERFORM set_config('request.jwt.claim.sub',admin_id::text,true);
 IF public.agro_sync_inicial(org)->'recursos' IS DISTINCT FROM snap->'recursos' THEN RAISE EXCEPTION 'Administrador y propietario ven catálogos distintos'; END IF;
 PERFORM set_config('request.jwt.claim.sub',outsider_id::text,true);
 BEGIN PERFORM public.agro_sync_inicial(org); RAISE EXCEPTION 'Fuga entre organizaciones'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',owner_id::text,true);
 BEGIN PERFORM public.agro_sync_inicial(externa); RAISE EXCEPTION 'Propietario accedió a otra organización'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
