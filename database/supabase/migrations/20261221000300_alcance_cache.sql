-- Invalidate producer cache when ownership boundaries change. Pending files are preserved but no longer opened under a new scope.
ALTER TABLE public.organizaciones ADD COLUMN version_alcance bigint NOT NULL DEFAULT 0 CHECK (version_alcance>=0);
CREATE FUNCTION privado.avanzar_alcance() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 UPDATE public.organizaciones SET version_alcance=version_alcance+1 WHERE id=NEW.organizacion_id;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION privado.avanzar_alcance() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER alcance_productores AFTER UPDATE OF usuario_id ON public.productores FOR EACH ROW WHEN (OLD.usuario_id IS DISTINCT FROM NEW.usuario_id) EXECUTE FUNCTION privado.avanzar_alcance();
CREATE TRIGGER alcance_parcelas AFTER UPDATE OF productor_id ON public.parcelas FOR EACH ROW WHEN (OLD.productor_id IS DISTINCT FROM NEW.productor_id) EXECUTE FUNCTION privado.avanzar_alcance();
CREATE TRIGGER alcance_lotes AFTER UPDATE OF parcela_id ON public.lotes_cultivo FOR EACH ROW WHEN (OLD.parcela_id IS DISTINCT FROM NEW.parcela_id) EXECUTE FUNCTION privado.avanzar_alcance();
CREATE TRIGGER alcance_actividades AFTER UPDATE OF parcela_id ON public.actividades_agricolas FOR EACH ROW WHEN (OLD.parcela_id IS DISTINCT FROM NEW.parcela_id) EXECUTE FUNCTION privado.avanzar_alcance();
CREATE TRIGGER alcance_insumos AFTER UPDATE OF actividad_id ON public.insumos_actividad FOR EACH ROW WHEN (OLD.actividad_id IS DISTINCT FROM NEW.actividad_id) EXECUTE FUNCTION privado.avanzar_alcance();
CREATE FUNCTION public.agro_alcance(p_org uuid) RETURNS bigint LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE version bigint;
BEGIN
 IF privado.rol_org(p_org,auth.uid()) IS DISTINCT FROM 'productor' THEN RAISE EXCEPTION 'Acceso denegado' USING ERRCODE='42501'; END IF;
 SELECT version_alcance INTO version FROM public.organizaciones WHERE id=p_org;
 RETURN version;
END $$;
REVOKE ALL ON FUNCTION public.agro_alcance(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.agro_alcance(uuid) TO authenticated;
