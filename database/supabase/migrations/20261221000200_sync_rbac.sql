-- Autorización de registros agrícolas y sincronización por organización.
ALTER TABLE public.productores ADD COLUMN usuario_id uuid;
ALTER TABLE public.productores ADD CONSTRAINT productor_usuario_miembro FOREIGN KEY (organizacion_id,usuario_id) REFERENCES public.miembros_organizacion(organizacion_id,usuario_id);
ALTER TABLE public.actividades_agricolas ADD COLUMN creado_por uuid;
ALTER TABLE public.actividades_agricolas ADD CONSTRAINT actividad_usuario_miembro FOREIGN KEY (organizacion_id,creado_por) REFERENCES public.miembros_organizacion(organizacion_id,usuario_id);
CREATE FUNCTION privado.actividad_autor() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$ BEGIN NEW.creado_por:=auth.uid(); RETURN NEW; END $$;
REVOKE ALL ON FUNCTION privado.actividad_autor() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER agro_actividad_autor BEFORE INSERT ON public.actividades_agricolas FOR EACH ROW EXECUTE FUNCTION privado.actividad_autor();
CREATE INDEX productor_usuario_org ON public.productores(organizacion_id,usuario_id) WHERE usuario_id IS NOT NULL;

CREATE FUNCTION privado.registro_visible(p_org uuid,p_tabla text,p_id uuid) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE rol text:=privado.rol_org(p_org,auth.uid()); productor uuid; parcela uuid; actividad uuid;
BEGIN
 IF rol IS NULL OR NOT privado.permite_org(p_org,CASE WHEN p_tabla='movimientos_inventario' THEN 'inventario.leer' ELSE p_tabla||'.leer' END) THEN RETURN false; END IF;
 IF rol<>'productor' THEN RETURN true; END IF;
 CASE p_tabla
 WHEN 'productores' THEN productor:=p_id;
 WHEN 'parcelas' THEN SELECT productor_id INTO productor FROM public.parcelas WHERE organizacion_id=p_org AND id=p_id;
 WHEN 'lotes_cultivo' THEN SELECT parcela_id INTO parcela FROM public.lotes_cultivo WHERE organizacion_id=p_org AND id=p_id;
 WHEN 'actividades_agricolas' THEN SELECT parcela_id INTO parcela FROM public.actividades_agricolas WHERE organizacion_id=p_org AND id=p_id;
 WHEN 'insumos_actividad' THEN SELECT actividad_id INTO actividad FROM public.insumos_actividad WHERE organizacion_id=p_org AND id=p_id;
 ELSE RETURN false;
 END CASE;
 IF actividad IS NOT NULL THEN SELECT parcela_id INTO parcela FROM public.actividades_agricolas WHERE organizacion_id=p_org AND id=actividad; END IF;
 IF parcela IS NOT NULL THEN SELECT productor_id INTO productor FROM public.parcelas WHERE organizacion_id=p_org AND id=parcela; END IF;
 RETURN EXISTS(SELECT 1 FROM public.productores p WHERE p.organizacion_id=p_org AND p.id=productor AND p.usuario_id=auth.uid());
END $$;
REVOKE ALL ON FUNCTION privado.registro_visible(uuid,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION privado.registro_visible(uuid,text,uuid) TO authenticated;

DO $$ DECLARE t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['productores','parcelas','lotes_cultivo','insumos_agricolas','actividades_agricolas','insumos_actividad','movimientos_inventario'] LOOP
  EXECUTE format('DROP POLICY consulta_autorizada ON public.%I',t);
  EXECUTE format('CREATE POLICY consulta_autorizada ON public.%I FOR SELECT TO authenticated USING (privado.registro_visible(organizacion_id,%L,id))',t,t);
 END LOOP;
END $$;

CREATE FUNCTION public.agro_vincular_productor(p_org uuid,p_productor uuid,p_usuario uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 IF privado.rol_org(p_org,auth.uid()) NOT IN ('propietario','administrador') OR privado.rol_org(p_org,auth.uid()) IS NULL THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 IF p_usuario IS NOT NULL AND privado.rol_org(p_org,p_usuario) IS DISTINCT FROM 'productor' THEN RAISE EXCEPTION 'El usuario debe pertenecer a esta organización como productor' USING ERRCODE='42501'; END IF;
 UPDATE public.productores SET usuario_id=p_usuario WHERE organizacion_id=p_org AND id=p_productor AND NOT eliminado;
 IF NOT FOUND THEN RAISE EXCEPTION 'Registro no disponible'; END IF;
 INSERT INTO public.eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json)
 VALUES(p_org,gen_random_uuid(),auth.uid(),'productor.vincular','productores',p_productor,jsonb_build_object('usuario',p_usuario));
END $$;
REVOKE ALL ON FUNCTION public.agro_vincular_productor(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.agro_vincular_productor(uuid,uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION privado.sync_lectura(org uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT COALESCE(privado.rol_org(org,auth.uid()) IN ('propietario','administrador','tecnico','productor'),false);
$$;

CREATE OR REPLACE FUNCTION public.agro_sync_inicial(p_org uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE c bigint; recursos jsonb:='{}'; filas jsonb; entidad text; tabla text; unidades jsonb; usuarios jsonb; movimientos jsonb;
BEGIN
 IF NOT privado.sync_lectura(p_org) THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT cursor_sincronizacion INTO c FROM public.organizaciones WHERE id=p_org FOR SHARE;
 FOREACH entidad IN ARRAY ARRAY['productores','parcelas','lotesCultivo','insumosAgricolas','actividadesAgricolas','insumosActividad'] LOOP
   tabla := privado.tabla_sync(entidad);
   EXECUTE format('SELECT COALESCE(jsonb_agg(privado.recurso_sync($2,to_jsonb(t))),''[]''::jsonb) FROM public.%I t WHERE organizacion_id=$1 AND privado.registro_visible($1,$3,t.id)',tabla) INTO filas USING p_org,entidad,tabla;
   recursos:=recursos||jsonb_build_object(entidad,filas);
 END LOOP;
 SELECT COALESCE(jsonb_agg(to_jsonb(u)),'[]') INTO unidades FROM public.unidades_medida u;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',u.id,'nombreCompleto',u.nombre_completo,'correo',CASE WHEN u.id=auth.uid() OR privado.rol_org(p_org,auth.uid()) IN ('propietario','administrador') THEN u.correo ELSE 'oculto+'||u.id::text||'@invalid.invalid' END,'activo',u.activo)),'[]') INTO usuarios FROM public.usuarios u JOIN public.miembros_organizacion m ON m.usuario_id=u.id WHERE m.organizacion_id=p_org AND (u.id=auth.uid() OR privado.rol_org(p_org,auth.uid()) IN ('propietario','administrador','tecnico') AND (m.estado='activo' AND u.activo OR EXISTS(SELECT 1 FROM public.movimientos_inventario h WHERE h.organizacion_id=p_org AND h.usuario_id=u.id AND privado.registro_visible(p_org,'movimientos_inventario',h.id))));
 SELECT COALESCE(jsonb_agg(privado.datos_sync('movimientosInventario',to_jsonb(m)) ORDER BY m.fecha_evento,m.id),'[]') INTO movimientos FROM public.movimientos_inventario m WHERE organizacion_id=p_org AND privado.registro_visible(p_org,'movimientos_inventario',m.id);
 RETURN jsonb_build_object('cursor',c,'recursos',recursos,'unidades',unidades,'usuarios',usuarios,'movimientos',movimientos);
END $$;

CREATE OR REPLACE FUNCTION public.agro_sync_pull(p_org uuid,p_cliente uuid,p_cursor bigint,p_limite int DEFAULT 100) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE resultado jsonb; c record; fila jsonb; tabla text;
BEGIN
 IF NOT privado.sync_lectura(p_org) OR p_cliente IS NULL OR p_cursor IS NULL OR p_cursor<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 resultado:='[]';
 FOR c IN SELECT * FROM public.cola_sincronizacion WHERE organizacion_id=p_org AND cursor>p_cursor AND privado.registro_visible(p_org,privado.tabla_sync(entidad),entidad_id) AND (estado<>'conflicto' OR (usuario_id=auth.uid() AND privado.rol_org(p_org,auth.uid())<>'productor')) ORDER BY cursor LIMIT p_limite LOOP
   -- Los productores reciben una vista actual autorizada, nunca el historial de campos de terceros.
   IF privado.rol_org(p_org,auth.uid())='productor' THEN
     IF c.estado='conflicto' THEN CONTINUE; END IF;
     tabla:=privado.tabla_sync(c.entidad);
     EXECUTE format('SELECT to_jsonb(t) FROM public.%I t WHERE organizacion_id=$1 AND id=$2',tabla) INTO fila USING p_org,c.entidad_id;
     IF fila IS NULL THEN CONTINUE; END IF;
     c.resultado_json:=privado.recurso_sync(c.entidad,fila);
   END IF;
   resultado:=resultado||jsonb_build_array(jsonb_build_object('cursor',c.cursor,'estado',c.estado,'entidad',c.entidad,'resultado',c.resultado_json));
 END LOOP;
 RETURN resultado;
END $$;

-- El núcleo anterior conserva transacciones, idempotencia y validación de campos.
ALTER FUNCTION public.agro_sync_push(uuid,uuid,jsonb) SET SCHEMA privado;
ALTER FUNCTION privado.agro_sync_push(uuid,uuid,jsonb) RENAME TO sync_push_nucleo;
REVOKE ALL ON FUNCTION privado.sync_push_nucleo(uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.agro_sync_push(p_org uuid,p_cliente uuid,p_operaciones jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE op jsonb; rol text; entidad text; accion text; parcela uuid; lote uuid; id_registro uuid;
BEGIN
 PERFORM 1 FROM public.organizaciones WHERE id=p_org FOR UPDATE;
 rol:=privado.rol_org(p_org,auth.uid());
 IF rol IS NULL OR jsonb_typeof(p_operaciones) IS DISTINCT FROM 'array' OR jsonb_array_length(p_operaciones) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 IF rol='productor' THEN
  FOR op IN SELECT value FROM jsonb_array_elements(p_operaciones) LOOP
   entidad:=op->>'entidad'; accion:=op->>'tipoOperacion'; id_registro:=(op->>'entidadId')::uuid;
   IF entidad IS DISTINCT FROM 'actividadesAgricolas' OR accion IS NULL OR accion NOT IN ('crear','actualizar') THEN RAISE EXCEPTION 'Operación no autorizada' USING ERRCODE='42501'; END IF;
   parcela:=(op->'payload'->>'parcelaId')::uuid; lote:=(op->'payload'->>'loteCultivoId')::uuid;
   IF parcela IS NULL OR NOT privado.registro_visible(p_org,'parcelas',parcela) OR (lote IS NOT NULL AND NOT privado.registro_visible(p_org,'lotes_cultivo',lote)) THEN RAISE EXCEPTION 'Operación no autorizada' USING ERRCODE='42501'; END IF;
   IF accion='actualizar' AND (NOT privado.registro_visible(p_org,'actividades_agricolas',id_registro) OR NOT EXISTS(SELECT 1 FROM public.actividades_agricolas WHERE organizacion_id=p_org AND id=id_registro AND creado_por=auth.uid())) OR accion='crear' AND EXISTS(SELECT 1 FROM public.actividades_agricolas WHERE organizacion_id=p_org AND id=id_registro) AND NOT privado.registro_visible(p_org,'actividades_agricolas',id_registro) THEN RAISE EXCEPTION 'Operación no autorizada' USING ERRCODE='42501'; END IF;
  END LOOP;
 END IF;
 RETURN privado.sync_push_nucleo(p_org,p_cliente,p_operaciones);
END $$;
REVOKE ALL ON FUNCTION public.agro_sync_push(uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.agro_sync_push(uuid,uuid,jsonb) TO authenticated;

