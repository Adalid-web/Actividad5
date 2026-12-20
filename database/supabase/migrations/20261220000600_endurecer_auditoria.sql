ALTER FUNCTION public.impedir_mutacion_auditoria() SET search_path='';
REVOKE EXECUTE ON FUNCTION public.impedir_mutacion_auditoria() FROM PUBLIC,anon,authenticated;
