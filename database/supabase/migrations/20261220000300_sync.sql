-- RPC idempotente. Solo operaciones explícitas y permisos vinculados a auth.uid().
CREATE FUNCTION privado.sync_lectura(org uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT bool_and(privado.permite_org(org,p)) FROM unnest(ARRAY[
 'productores.leer','parcelas.leer','lotes_cultivo.leer','insumos_agricolas.leer','actividades_agricolas.leer','insumos_actividad.leer','inventario.leer']) AS p;
$$;
REVOKE ALL ON FUNCTION privado.sync_lectura(uuid) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION privado.campos_sync(entidad text) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT CASE entidad
 WHEN 'productores' THEN '{"nombreCompleto":"nombre_completo","telefono":"telefono","comunidad":"comunidad"}'::jsonb
 WHEN 'parcelas' THEN '{"productorId":"productor_id","nombre":"nombre","superficieHa":"superficie_ha","ubicacion":"ubicacion"}'::jsonb
 WHEN 'lotesCultivo' THEN '{"parcelaId":"parcela_id","cultivo":"cultivo","variedad":"variedad","fechaSiembra":"fecha_siembra","fechaCosecha":"fecha_cosecha","estadoCultivo":"estado_cultivo"}'::jsonb
 WHEN 'insumosAgricolas' THEN '{"nombre":"nombre","categoria":"categoria","unidadMedidaId":"unidad_medida_id","stockMinimo":"stock_minimo"}'::jsonb
 WHEN 'actividadesAgricolas' THEN '{"parcelaId":"parcela_id","loteCultivoId":"lote_cultivo_id","titulo":"titulo","descripcion":"descripcion","fechaProgramada":"fecha_programada","estadoActividad":"estado_actividad"}'::jsonb
 WHEN 'insumosActividad' THEN '{"actividadId":"actividad_id","insumoId":"insumo_id","cantidad":"cantidad"}'::jsonb
 WHEN 'movimientosInventario' THEN '{"id":"id","insumoId":"insumo_id","tipoMovimiento":"tipo_movimiento","cantidad":"cantidad","movimientoRevertidoId":"movimiento_revertido_id","usuarioId":"usuario_id","motivo":"motivo","fechaEvento":"fecha_evento"}'::jsonb END;
$$;
CREATE FUNCTION privado.tabla_sync(entidad text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT CASE entidad WHEN 'productores' THEN 'productores' WHEN 'parcelas' THEN 'parcelas' WHEN 'lotesCultivo' THEN 'lotes_cultivo'
 WHEN 'insumosAgricolas' THEN 'insumos_agricolas' WHEN 'actividadesAgricolas' THEN 'actividades_agricolas'
 WHEN 'insumosActividad' THEN 'insumos_actividad' WHEN 'movimientosInventario' THEN 'movimientos_inventario' END;
$$;
CREATE FUNCTION privado.datos_sync(entidad text,fila jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT COALESCE(jsonb_object_agg(key,fila->value), '{}'::jsonb) FROM jsonb_each_text(privado.campos_sync(entidad));
$$;
CREATE FUNCTION privado.recurso_sync(entidad text,fila jsonb) RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path='' AS $$
 SELECT CASE WHEN entidad='movimientosInventario' THEN jsonb_build_object('id',fila->'id','version',1,'fechaActualizacion',fila->'fecha_evento','datos',jsonb_build_object('movimiento',privado.datos_sync(entidad,fila)))
 ELSE jsonb_build_object('id',fila->'id','version',fila->'version','fechaActualizacion',fila->'fecha_actualizacion','eliminado',fila->'eliminado','datos',privado.datos_sync(entidad,fila)) END;
$$;
CREATE FUNCTION public.agro_sync_inicial(p_org uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE c bigint; recursos jsonb:='{}'; filas jsonb; entidad text; tabla text; unidades jsonb; usuarios jsonb; movimientos jsonb;
BEGIN
 IF NOT COALESCE(privado.sync_lectura(p_org),false) THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT cursor_sincronizacion INTO c FROM public.organizaciones WHERE id=p_org FOR SHARE;
 FOREACH entidad IN ARRAY ARRAY['productores','parcelas','lotesCultivo','insumosAgricolas','actividadesAgricolas','insumosActividad'] LOOP
   tabla := privado.tabla_sync(entidad);
   EXECUTE format('SELECT COALESCE(jsonb_agg(privado.recurso_sync($2,to_jsonb(t))),''[]''::jsonb) FROM public.%I t WHERE organizacion_id=$1',tabla) INTO filas USING p_org,entidad;
   recursos:=recursos||jsonb_build_object(entidad,filas);
 END LOOP;
 SELECT COALESCE(jsonb_agg(to_jsonb(u)),'[]') INTO unidades FROM public.unidades_medida u;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',u.id,'nombreCompleto',u.nombre_completo,'correo',u.correo,'activo',u.activo)),'[]') INTO usuarios FROM public.usuarios u JOIN public.miembros_organizacion m ON m.usuario_id=u.id WHERE m.organizacion_id=p_org;
 SELECT COALESCE(jsonb_agg(privado.datos_sync('movimientosInventario',to_jsonb(m)) ORDER BY m.fecha_evento,m.id),'[]') INTO movimientos FROM public.movimientos_inventario m WHERE organizacion_id=p_org;
 RETURN jsonb_build_object('cursor',c,'recursos',recursos,'unidades',unidades,'usuarios',usuarios,'movimientos',movimientos);
END;
$$;
CREATE FUNCTION public.agro_sync_pull(p_org uuid,p_cliente uuid,p_cursor bigint,p_limite int DEFAULT 100) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE resultado jsonb;
BEGIN
 IF NOT COALESCE(privado.sync_lectura(p_org),false) OR p_cliente IS NULL OR p_cursor IS NULL OR p_cursor<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('cursor',c.cursor,'estado',c.estado,'entidad',c.entidad,'resultado',c.resultado_json) ORDER BY c.cursor),'[]') INTO resultado
 FROM (SELECT * FROM public.cola_sincronizacion WHERE organizacion_id=p_org AND cursor>p_cursor ORDER BY cursor LIMIT p_limite) c;
 RETURN resultado;
END;
$$;
CREATE FUNCTION public.agro_sync_push(p_org uuid,p_cliente uuid,p_operaciones jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE op jsonb; payload jsonb; entidad text; tabla text; accion text; registro uuid; idop uuid; base bigint; actual bigint; fila jsonb; campos jsonb; registro_datos jsonb; columnas text; selects text; cambios text; resultado jsonb; estado text; c bigint; anterior public.cola_sincronizacion; huella bytea; lista jsonb:='[]'; dep text; fk text; insumo uuid; original uuid; clase text; cantidad numeric; saldo numeric; version_insumo bigint; padre_id uuid;
BEGIN
 IF NOT COALESCE(privado.sync_lectura(p_org),false) OR p_cliente IS NULL OR jsonb_typeof(p_operaciones) IS DISTINCT FROM 'array' OR jsonb_array_length(p_operaciones) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 FOR op IN SELECT value FROM jsonb_array_elements(p_operaciones) LOOP
   entidad:=op->>'entidad'; tabla:=privado.tabla_sync(entidad); accion:=op->>'tipoOperacion'; idop:=(op->>'idOperacion')::uuid; registro:=(op->>'entidadId')::uuid; base:=(op->>'versionBase')::bigint; payload:=op->'payload';
   IF tabla IS NULL OR accion IS NULL OR accion NOT IN ('crear','actualizar','eliminar') OR idop IS NULL OR registro IS NULL OR base IS NULL OR base<0 OR (accion='crear' AND base<>0) OR (accion<>'crear' AND base<1) OR (op->>'organizacionId')::uuid IS DISTINCT FROM p_org OR jsonb_typeof(payload) IS DISTINCT FROM 'object' OR
        NOT privado.permite_org(p_org,CASE WHEN tabla='movimientos_inventario' THEN 'inventario.escribir' ELSE tabla||'.'||CASE accion WHEN 'actualizar' THEN 'editar' ELSE accion END END)
     THEN RAISE EXCEPTION 'Operación no autorizada' USING ERRCODE='42501'; END IF;
   huella:=sha256(convert_to(op::text,'UTF8'));
   SELECT * INTO anterior FROM public.cola_sincronizacion WHERE organizacion_id=p_org AND id_operacion=idop;
   IF FOUND THEN
     IF anterior.hash_solicitud<>huella OR anterior.usuario_id<>auth.uid() THEN RAISE EXCEPTION 'Operación reutilizada'; END IF;
     lista:=lista||jsonb_build_array(jsonb_build_object('recibo',jsonb_build_object('idOperacion',idop,'entidadId',registro,'estado',anterior.estado,'versionServidor',anterior.version_resultado,'cursor',anterior.cursor,'conflicto',CASE WHEN anterior.estado='conflicto' THEN anterior.resultado_json ELSE NULL END)));
     CONTINUE;
   END IF;
   IF entidad='movimientosInventario' THEN
     IF accion<>'crear' OR base<>0 THEN RAISE EXCEPTION 'Movimiento no autorizado'; END IF;
     insumo:=(payload->>'insumoId')::uuid; original:=(payload->>'movimientoRevertidoId')::uuid;
     clase:=payload->>'tipoMovimiento'; cantidad:=(payload->>'cantidad')::numeric;
     IF clase IS NULL OR (clase='reversion')<>(original IS NOT NULL) THEN RAISE EXCEPTION 'Movimiento no válido'; END IF;
     IF original IS NOT NULL THEN
       SELECT insumo_id, CASE WHEN tipo_movimiento IN ('entrada','ajuste_positivo') THEN 'reversion_entrada' ELSE 'reversion_salida' END, m.cantidad
       INTO insumo,clase,cantidad FROM public.movimientos_inventario m
       WHERE m.organizacion_id=p_org AND m.id=original AND m.movimiento_revertido_id IS NULL;
       IF NOT FOUND THEN RAISE EXCEPTION 'Movimiento original inexistente'; END IF;
     ELSIF clase NOT IN ('entrada','salida','ajuste_positivo','ajuste_negativo') THEN
       RAISE EXCEPTION 'Movimiento no válido';
     END IF;
     IF cantidad IS NULL OR cantidad<=0 OR round(cantidad,3)<>cantidad OR insumo IS NULL THEN RAISE EXCEPTION 'Cantidad no válida'; END IF;
     UPDATE public.insumos_agricolas SET stock_actual=stock_actual+CASE WHEN clase IN ('entrada','ajuste_positivo','reversion_salida') THEN cantidad ELSE -cantidad END,
       version=version+1, fecha_actualizacion=now(),estado_sincronizacion='sincronizado'
       WHERE organizacion_id=p_org AND id=insumo AND NOT eliminado
       AND stock_actual+CASE WHEN clase IN ('entrada','ajuste_positivo','reversion_salida') THEN cantidad ELSE -cantidad END>=0
       RETURNING stock_actual,version INTO saldo,version_insumo;
     IF NOT FOUND THEN RAISE EXCEPTION 'Saldo insuficiente'; END IF;
     INSERT INTO public.movimientos_inventario(organizacion_id,id,insumo_id,tipo_movimiento,cantidad,movimiento_revertido_id,usuario_id,motivo)
       VALUES(p_org,registro,insumo,clase,cantidad,original,auth.uid(),payload->>'motivo') RETURNING to_jsonb(movimientos_inventario) INTO fila;
     actual:=1; estado:='aplicada';
     resultado:=privado.recurso_sync(entidad,fila);
     resultado:=jsonb_set(resultado,'{datos}',(resultado->'datos')||jsonb_build_object('saldo',saldo,'versionInsumo',version_insumo));
   ELSE
   EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE organizacion_id=$1 AND id=$2',tabla) INTO fila USING p_org,registro;
   actual:=COALESCE((fila->>'version')::bigint,0);
   campos:=privado.campos_sync(entidad);
   IF accion<>'eliminar' AND ((SELECT count(*) FROM jsonb_object_keys(payload))<>(SELECT count(*) FROM jsonb_object_keys(campos)) OR EXISTS(SELECT 1 FROM jsonb_object_keys(campos) AS k WHERE NOT payload?k)) THEN RAISE EXCEPTION 'Campos inválidos'; END IF;
   IF base IS DISTINCT FROM actual OR (accion='crear' AND fila IS NOT NULL) OR (accion<>'crear' AND (fila IS NULL OR (fila->>'eliminado')::boolean)) THEN
     estado:='conflicto'; resultado:=jsonb_build_object('payloadServidor',COALESCE(privado.recurso_sync(entidad,fila),'{}'));
   ELSE
     estado:='aplicada';
     IF accion='eliminar' THEN
       -- Las dependencias activas no pueden quedar huérfanas lógicas.
       FOR dep,fk IN SELECT * FROM (VALUES ('parcelas','productor_id','productores'),('lotes_cultivo','parcela_id','parcelas'),('actividades_agricolas','parcela_id','parcelas'),('actividades_agricolas','lote_cultivo_id','lotes_cultivo'),('insumos_actividad','actividad_id','actividades_agricolas'),('insumos_actividad','insumo_id','insumos_agricolas')) v(hijo,columna,padre) WHERE padre=tabla LOOP
         EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE organizacion_id=$1 AND %I=$2 AND NOT eliminado LIMIT 1',dep,fk) INTO resultado USING p_org,registro;
         IF resultado IS NOT NULL THEN RAISE EXCEPTION 'Recurso con dependencias'; END IF;
       END LOOP;
       IF tabla='insumos_agricolas' AND EXISTS(SELECT 1 FROM public.movimientos_inventario WHERE organizacion_id=p_org AND insumo_id=registro) THEN RAISE EXCEPTION 'Insumo con historial de movimientos'; END IF;
       EXECUTE format('UPDATE public.%I SET eliminado=true,estado_sincronizacion=''sincronizado'',version=version+1,fecha_actualizacion=now() WHERE organizacion_id=$1 AND id=$2 RETURNING to_jsonb(%I)',tabla,tabla) INTO fila USING p_org,registro;
     ELSE
       FOR dep,fk IN SELECT * FROM (VALUES ('productores','productorId','parcelas'),('parcelas','parcelaId','lotes_cultivo'),('parcelas','parcelaId','actividades_agricolas'),('lotes_cultivo','loteCultivoId','actividades_agricolas'),('actividades_agricolas','actividadId','insumos_actividad'),('insumos_agricolas','insumoId','insumos_actividad')) v(padre,columna,hijo) WHERE hijo=tabla LOOP
         padre_id:=(payload->>fk)::uuid;
         IF padre_id IS NOT NULL THEN
           EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE organizacion_id=$1 AND id=$2 AND NOT eliminado',dep) INTO resultado USING p_org,padre_id;
           IF resultado IS NULL THEN RAISE EXCEPTION 'Referencia no disponible'; END IF;
         END IF;
       END LOOP;
       SELECT jsonb_object_agg(value,payload->key),string_agg(format('%I',value),', '),string_agg(format('r.%I',value),', '),string_agg(format('%I=r.%I',value,value),', ') INTO registro_datos,columnas,selects,cambios FROM jsonb_each_text(campos);
       IF accion='crear' THEN
         EXECUTE format('INSERT INTO public.%I(organizacion_id,id,%s,estado_sincronizacion) SELECT $1,$2,%s,''sincronizado'' FROM jsonb_populate_record(NULL::public.%I,$3) r RETURNING to_jsonb(%I)',tabla,columnas,selects,tabla,tabla) INTO fila USING p_org,registro,registro_datos;
       ELSE
         EXECUTE format('UPDATE public.%I t SET %s,estado_sincronizacion=''sincronizado'',version=t.version+1,fecha_actualizacion=now() FROM jsonb_populate_record(NULL::public.%I,$3) r WHERE t.organizacion_id=$1 AND t.id=$2 RETURNING to_jsonb(t)',tabla,cambios,tabla) INTO fila USING p_org,registro,registro_datos;
       END IF;
     END IF;
     actual:=(fila->>'version')::bigint; resultado:=privado.recurso_sync(entidad,fila);
   END IF;
   END IF;
   UPDATE public.organizaciones SET cursor_sincronizacion=cursor_sincronizacion+1 WHERE id=p_org RETURNING cursor_sincronizacion INTO c;
   INSERT INTO public.cola_sincronizacion(organizacion_id,id_operacion,usuario_id,cliente_id,entidad,entidad_id,tipo_operacion,payload_json,hash_solicitud,estado,cursor,version_resultado,resultado_json) VALUES(p_org,idop,auth.uid(),p_cliente,entidad,registro,accion,payload,huella,estado,c,actual,resultado);
   IF estado='conflicto' THEN INSERT INTO public.conflictos_sincronizacion(organizacion_id,id_operacion,entidad,entidad_id,version_local,version_servidor,payload_local_json,payload_servidor_json) VALUES(p_org,idop,entidad,registro,base+1,actual,payload,resultado->'payloadServidor'); END IF;
   INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json) VALUES(p_org,gen_random_uuid(),auth.uid(),'sincronizacion.'||estado,entidad,registro,jsonb_build_object('idOperacion',idop));
   lista:=lista||jsonb_build_array(jsonb_build_object('recibo',jsonb_build_object('idOperacion',idop,'entidadId',registro,'estado',estado,'versionServidor',actual,'cursor',c,'conflicto',CASE WHEN estado='conflicto' THEN resultado ELSE NULL END)));
 END LOOP;
 RETURN lista;
END;
$$;
REVOKE ALL ON FUNCTION public.agro_sync_inicial(uuid),public.agro_sync_pull(uuid,uuid,bigint,int),public.agro_sync_push(uuid,uuid,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agro_sync_inicial(uuid),public.agro_sync_pull(uuid,uuid,bigint,int),public.agro_sync_push(uuid,uuid,jsonb) TO authenticated;
