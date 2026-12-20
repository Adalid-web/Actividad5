CREATE TABLE privado.clave_limites (unica boolean PRIMARY KEY DEFAULT true CHECK (unica), clave bytea NOT NULL);
REVOKE ALL ON TABLE privado.clave_limites FROM PUBLIC, anon, authenticated, service_role;
INSERT INTO privado.clave_limites (clave) VALUES (extensions.gen_random_bytes(32));
CREATE FUNCTION public.agro_hash_limite(p_valor text, p_tipo text) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE secreto bytea;
BEGIN
 IF p_valor IS NULL OR length(p_valor)>512 OR p_tipo IS NULL OR p_tipo NOT IN ('acceso','actualizacion') THEN RAISE EXCEPTION 'Solicitud inválida'; END IF;
 SELECT clave INTO secreto FROM privado.clave_limites WHERE unica;
 RETURN encode(extensions.hmac(convert_to(p_tipo || ':' || p_valor, 'UTF8'), secreto, 'sha256'), 'hex');
END $$;
REVOKE ALL ON FUNCTION public.agro_hash_limite(text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.agro_hash_limite(text,text) TO service_role;