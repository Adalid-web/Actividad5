import ctypes as C, os, pathlib, subprocess as sp, tempfile, socket
bin=pathlib.Path(os.environ["TEMP"])/"agro-pg16"/"bin"
os.add_dll_directory(str(bin))
pq=C.CDLL(str(bin/"libpq.dll"))
for fn in ("PQconnectdb","PQexec","PQresultErrorMessage","PQerrorMessage"):
    getattr(pq,fn).restype=C.c_void_p
pq.PQconnectdb.argtypes=[C.c_char_p]; pq.PQexec.argtypes=[C.c_void_p,C.c_char_p]
pq.PQresultStatus.argtypes=[C.c_void_p]; pq.PQstatus.argtypes=[C.c_void_p]; pq.PQclear.argtypes=[C.c_void_p]; pq.PQfinish.argtypes=[C.c_void_p]; pq.PQresultErrorMessage.argtypes=[C.c_void_p]
pq.PQgetvalue.argtypes=[C.c_void_p,C.c_int,C.c_int]; pq.PQgetvalue.restype=C.c_char_p
with tempfile.TemporaryDirectory(prefix="agro-supabase-qa-") as tmp:
    tmp=pathlib.Path(tmp); data=tmp/"db"
    with socket.socket() as s:
        s.bind(("127.0.0.1",0)); port=s.getsockname()[1]
    sp.run([str(bin/"initdb.exe"),"-D",str(data),"-U","qa","-A","trust","--locale=C","-E","UTF8"],check=True,stdout=sp.DEVNULL)
    ctl=[str(bin/"pg_ctl.exe"),"-D",str(data)]
    sp.run(ctl+["-l",str(tmp/"log"),"-o",f"-h 127.0.0.1 -p {port}","-w","start"],check=True)
    conn=pq.PQconnectdb(f"host=127.0.0.1 port={port} user=qa dbname=postgres".encode())
    def sql(txt):
        result=pq.PQexec(conn,txt.encode())
        try:
            status=pq.PQresultStatus(result)
            if status not in (1,2): raise RuntimeError(C.string_at(pq.PQresultErrorMessage(result)).decode())
            if status==2:return pq.PQgetvalue(result,0,0).decode()
        finally:pq.PQclear(result)
    try:
        sql("""CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
        CREATE SCHEMA auth; CREATE SCHEMA storage; CREATE SCHEMA extensions; CREATE EXTENSION pgcrypto WITH SCHEMA extensions;
        CREATE TABLE auth.users(id uuid PRIMARY KEY,email text,raw_user_meta_data jsonb);
        CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT NULLIF(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
        GRANT USAGE ON SCHEMA auth TO authenticated;
        CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean);
        """)
        for f in sorted((pathlib.Path(__file__).parent/"supabase/migrations").glob("*.sql")):
            sql(f.read_text(encoding="utf-8-sig"));print("OK",f.name,flush=True)
        print("RLS:",sql("SELECT count(*)::text FROM pg_tables WHERE schemaname='public' AND NOT rowsecurity"))
        assert sql("SELECT count(*)::text FROM pg_tables WHERE schemaname='public' AND NOT rowsecurity")=="0"
        sql("""INSERT INTO auth.users VALUES ('00000000-0000-4000-8000-000000000001','qa@example.invalid','{"username":"qa_user"}');
        INSERT INTO public.organizaciones(id,nombre) VALUES('00000000-0000-4000-8000-000000000011','QA');
        INSERT INTO public.miembros_organizacion(organizacion_id,id,usuario_id) VALUES('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000001');
        INSERT INTO public.roles(organizacion_id,id,codigo,nombre) VALUES('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000031','admin','admin');
        INSERT INTO public.miembros_roles VALUES('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000031');
        INSERT INTO public.permisos(organizacion_id,id,codigo,nombre)
        SELECT '00000000-0000-4000-8000-000000000011',gen_random_uuid(),p,p FROM unnest(ARRAY['productores.leer','productores.crear','productores.editar','productores.eliminar','parcelas.leer','lotes_cultivo.leer','insumos_agricolas.leer','actividades_agricolas.leer','insumos_actividad.leer','inventario.leer','inventario.escribir']) p;
        INSERT INTO public.roles_permisos SELECT organizacion_id,'00000000-0000-4000-8000-000000000031',id FROM public.permisos;
        INSERT INTO public.unidades_medida VALUES('00000000-0000-4000-8000-000000000071','kg','kg'); INSERT INTO public.insumos_agricolas(organizacion_id,id,nombre,categoria,unidad_medida_id) VALUES('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000081','QA','QA','00000000-0000-4000-8000-000000000071'); SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
        SET ROLE authenticated;""")
        print("Inicial",sql("SELECT (public.agro_sync_inicial('00000000-0000-4000-8000-000000000011')->>'cursor')"))
        op='''[{"idOperacion":"00000000-0000-4000-8000-000000000051","organizacionId":"00000000-0000-4000-8000-000000000011","entidad":"productores","entidadId":"00000000-0000-4000-8000-000000000061","tipoOperacion":"crear","versionBase":0,"payload":{"nombreCompleto":"Prueba","telefono":null,"comunidad":"QA"}}]'''
        query=f"SELECT public.agro_sync_push('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000041','{op}'::jsonb)::text"
        first=sql(query); second=sql(query); assert first==second, (first,second)
        assert '"aplicada"' in first
        print("Push y reintento idempotente OK")
        print("Pull",sql("SELECT jsonb_array_length(public.agro_sync_pull('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000041',0))::text"))
        mov='''[{"idOperacion":"00000000-0000-4000-8000-000000000052","organizacionId":"00000000-0000-4000-8000-000000000011","entidad":"movimientosInventario","entidadId":"00000000-0000-4000-8000-000000000062","tipoOperacion":"crear","versionBase":0,"payload":{"insumoId":"00000000-0000-4000-8000-000000000081","tipoMovimiento":"entrada","cantidad":2,"movimientoRevertidoId":null,"usuarioId":"00000000-0000-4000-8000-000000000001","motivo":"QA"}}]'''
        movquery=f"SELECT public.agro_sync_push('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000041','{mov}'::jsonb)::text"
        assert '"aplicada"' in sql(movquery)
        sql(movquery)
        print("Inventario y reintento OK")
        sql("RESET ROLE")
        assert sql("SELECT stock_actual::text FROM public.insumos_agricolas")=="2.000" 
        sql("""INSERT INTO auth.users VALUES ('00000000-0000-4000-8000-000000000002','qa2@example.invalid','{"username":"qa_user2"}'); SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false); SET ROLE authenticated;""")
        personal=sql("SELECT public.agro_organizacion_personal()::text")
        assert personal==sql("SELECT public.agro_organizacion_personal()::text")
        assert personal!='00000000-0000-4000-8000-000000000011'
        assert sql("SELECT count(*)::text FROM public.productores")=="0"
        try:
            sql("SELECT public.agro_sync_inicial('00000000-0000-4000-8000-000000000011')")
        except RuntimeError:
            pass
        else:
            raise AssertionError("Lectura de otra organización permitida")
        print("Organización personal idempotente y aislamiento OK") 
    finally:
        pq.PQfinish(conn)
        sp.run(ctl+["-w","stop","-m","fast"],check=True)
