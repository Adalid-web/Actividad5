"""Prueba de integración con PostgreSQL aislado. Requiere Python 3, .NET 10 y PG_BIN."""
import base64
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess as sp
import tempfile
from threading import Thread
import time
import urllib.error
import urllib.request
import uuid

raiz = Path(__file__).resolve().parent / "AgroSmart.Api"
dotnet = os.getenv("DOTNET_EXE", "dotnet")
binarios = Path(os.environ["PG_BIN"])
env = os.environ.copy()
env.update(Jwt__Clave=secrets.token_hex(32), ADMIN_CORREO="qa@example.invalid",
           ADMIN_CLAVE=secrets.token_hex(20), AllowedHosts="127.0.0.1")
org = "00000000-0000-4000-8000-000000000001"
base = "/api/organizaciones/" + org
token = None
consultas_ia = []
respuesta_ia = "Inspeccione el envés de las hojas y registre los síntomas."


class ProveedorIa(BaseHTTPRequestHandler):
    """Servidor HTTP de contrato para probar el adaptador sin consumir créditos."""

    def do_POST(self):
        if self.path != "/v1/responses" or self.headers.get("Authorization") != "Bearer " + env["Ia__Clave"]:
            self.send_error(401)
            return
        consulta = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        consultas_ia.append(consulta)
        cuerpo = json.dumps({"output": [{"type": "message", "content": [
            {"type": "output_text", "text": respuesta_ia}
        ]}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def log_message(self, formato, *args):
        pass

def puerto():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]

def solicitar(ruta, datos=None, metodo=None, esperado=200, tipo="application/json"):
    cuerpo = datos if isinstance(datos, bytes) else None if datos is None else json.dumps(datos).encode()
    req = urllib.request.Request(url + ruta, cuerpo, {"Content-Type": tipo}, method=metodo)
    if token:
        req.add_header("Authorization", "Bearer " + token)
    try:
        respuesta = urllib.request.urlopen(req, timeout=15)
    except urllib.error.HTTPError as error:
        respuesta = error
    with respuesta:
        cuerpo = respuesta.read()
        assert respuesta.status == esperado, (ruta, respuesta.status, cuerpo[:500])
        return json.loads(cuerpo) if cuerpo else None


def analizar(consulta, imagen=None, esperado=200):
    limite = "agrosmart-" + secrets.token_hex(16)
    partes = [
        f'--{limite}\r\nContent-Disposition: form-data; name="consulta"\r\n\r\n{consulta}\r\n'.encode()
    ]
    if imagen is not None:
        partes.extend([
            f'--{limite}\r\nContent-Disposition: form-data; name="imagen"; filename="hoja.png"\r\n'
            'Content-Type: image/png\r\n\r\n'.encode(),
            imagen,
            b"\r\n",
        ])
    partes.append(f"--{limite}--\r\n".encode())
    return solicitar(base + "/ia/analizar", b"".join(partes), esperado=esperado,
                     tipo="multipart/form-data; boundary=" + limite)

def verificar():
    global token
    for _ in range(80):
        try:
            assert len(solicitar("/openapi/v1.json")["paths"]) >= 20
            break
        except urllib.error.URLError:
            time.sleep(.25)
    else:
        raise RuntimeError("API no disponible")
    solicitar(base + "/productores", esperado=401)
    solicitar("/api/acceso", {"correo":env["ADMIN_CORREO"],"contrasena":"contraseña incorrecta"}, esperado=401)
    acceso = solicitar("/api/acceso", {"correo":env["ADMIN_CORREO"],"contrasena":env["ADMIN_CLAVE"]})
    token = acceso["token"]
    assert acceso["expira"]
    assert acceso["usuario"]["correo"] == env["ADMIN_CORREO"]
    assert acceso["organizaciones"][0]["id"] == org
    assert acceso["organizaciones"][0]["roles"]
    solicitar("/api/organizaciones/"+str(uuid.uuid4())+"/roles", esperado=403)
    assert solicitar(base+"/roles")
    assert len(solicitar(base+"/permisos")) >= 30
    def uid():
        return str(uuid.uuid4())
    productor = uid()
    datos = dict(nombreCompleto="Rosa", comunidad="Tarija", telefono=None)
    ruta = base+"/productores"
    solicitar(ruta, dict(id=productor,datos=datos))
    assert solicitar(ruta+"/"+productor)["version"] == 1
    solicitar(ruta+"/"+productor, dict(versionBase=1,datos=datos), "PUT")
    solicitar(ruta+"/"+productor, dict(versionBase=1,datos=datos), "PUT",409)
    solicitar(ruta+"/"+productor+"?versionBase=2",metodo="DELETE")
    solicitar(ruta+"/"+productor, esperado=404)
    fotografia = solicitar(base+"/sincronizacion/inicial")
    assert any(p["id"] == productor and p["eliminado"] for p in fotografia["recursos"]["productores"])
    cliente = uid()
    op = dict(idOperacion=uid(),entidad="productores",entidadId=uid(),tipoOperacion="crear",versionBase=0,payload=datos)
    def push(estado=200):
        return solicitar(base+"/sincronizacion/push",dict(clienteId=cliente,operaciones=[op]),esperado=estado)
    assert not push()[0]["repetida"]
    repetida = push()[0]
    assert repetida["repetida"] and repetida["recibo"]["entidadId"] == op["entidadId"]
    datos["nombreCompleto"]="Juana"
    push(409)
    op["idOperacion"]=uid()
    assert push()[0]["conflictoNuevo"]
    insumo=uid()
    solicitar(base+"/insumos_agricolas",dict(id=insumo,datos=dict(nombre="Maíz",categoria="Semilla",
              unidadMedidaId="00000000-0000-4000-8000-000000000101",stockMinimo=2)))
    mov = base+"/movimientos_inventario"
    entrada=solicitar(mov,dict(insumoId=insumo,tipoMovimiento="entrada",cantidad=5))
    assert not solicitar(base+"/ia/alertas-inventario")
    revertir=mov+"/"+entrada["id"]+"/revertir"
    solicitar(revertir,{})
    solicitar(revertir,{},esperado=409)
    assert solicitar(base+"/ia/alertas-inventario")[0]["stock_actual"]==0
    op.update(idOperacion=uid(), entidad="movimientosInventario", entidadId=uid(),
              payload=dict(insumoId=insumo,tipoMovimiento="entrada",cantidad=3))
    assert not push()[0]["repetida"]
    assert push()[0]["repetida"]
    assert len(solicitar(mov)) == 3
    assert solicitar(base+"/ia/recomendaciones?cultivo=vid")["simulado"]
    assert not solicitar(base+"/ia/diagnostico-imagen",dict(cultivo="vid",categoriaSintomas="manchas"))["esInferenciaReal"]
    assert len(solicitar(base+"/eventos_auditoria"))>=8
    cambios=solicitar(base+"/sincronizacion/pull?clienteId="+cliente)
    assert len(cambios)>=8
    cambios_inventario = [
        c["resultado"]["datos"] for c in cambios
        if c["entidad"] == "movimientosInventario"
    ]
    assert [c["versionInsumo"] for c in cambios_inventario] == [2, 3, 4]
    assert [c["saldo"] for c in cambios_inventario] == [5, 0, 3]
    assert not solicitar(base+"/sincronizacion/pull?clienteId="+cliente+"&cursor="+str(cambios[-1]["cursor"]))
    inicial = solicitar(base + "/sincronizacion/inicial")
    assert inicial["cursor"] >= cambios[-1]["cursor"]
    assert inicial["unidades"]
    assert any(usuario["id"] == acceso["usuario"]["id"] for usuario in inicial["usuarios"])
    assert any(item["id"] == insumo for item in inicial["recursos"]["insumosAgricolas"])
    assert len(inicial["movimientos"]) == 3
    consultar_ia()
    if os.getenv("AGRO_PROBAR_FLUTTER") == "1":
        flutter = shutil.which("flutter")
        if flutter is None:
            raise RuntimeError("Se requiere flutter en PATH para la prueba integral")
        ambiente_flutter = dict(env, AGRO_API_PRUEBA_URL=url,
                                AGRO_API_PRUEBA_TOKEN=token, AGRO_API_PRUEBA_ORG=org)
        sp.run([flutter, "test", "--no-pub", "test/sincronizacion_http_test.dart"],
               cwd=raiz.parent.parent, env=ambiente_flutter, check=True)
    print("OK: JWT, permisos, OpenAPI, CRUD, conflictos, idempotencia, inventario, IA, auditoría y pull")


def consultar_ia():
    consulta = "¿Cómo reviso una hoja de vid con manchas?"
    analizar("x", esperado=400)
    analizar(consulta, b"contenido que no es imagen", esperado=400)
    assert not consultas_ia
    resultado = analizar(consulta)
    assert resultado == {"respuesta": respuesta_ia, "modelo": env["Ia__Modelo"]}, resultado
    imagen = base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ioAAAAASUVORK5CYII="
    )
    assert analizar(consulta, imagen)["respuesta"] == respuesta_ia
    assert len(consultas_ia) == 2
    assert all(datos["model"] == env["Ia__Modelo"] for datos in consultas_ia)
    assert all(consulta in json.dumps(datos, ensure_ascii=False) for datos in consultas_ia)
    imagen_url = "data:image/png;base64," + base64.b64encode(imagen).decode()
    assert imagen_url not in json.dumps(consultas_ia[0])
    assert imagen_url in json.dumps(consultas_ia[1])


sp.run([dotnet,"build"],cwd=raiz,env=env,check=True)
dll=raiz/"bin/Debug/net10.0/AgroSmart.Api.dll"
with tempfile.TemporaryDirectory(prefix="agro-prueba-") as tmp:
    datos_pg=Path(tmp)/"datos"
    clave=secrets.token_hex(20)
    archivo=Path(tmp)/"clave"
    archivo.write_text(clave+"\n",encoding="ascii")
    pg=puerto()
    env["ConnectionStrings__AgroSmart"]=f"Host=127.0.0.1;Port={pg};Database=postgres;Username=agro;Password={clave}"
    sp.run([binarios/"initdb","-D",datos_pg,"-U","agro","-A","scram-sha-256","--pwfile",archivo,
            "--locale=C","-E","UTF8"],check=True)
    ctl=[binarios/"pg_ctl","-D",datos_pg,"-w"]
    sp.run(ctl+["-l",Path(tmp)/"postgres.log","-o",f"-h 127.0.0.1 -p {pg}","start"],check=True)
    try:
        def migrar():
            sp.run([dotnet, dll, "--migrar"], cwd=raiz, env=env, check=True, timeout=90)

        with ThreadPoolExecutor(max_workers=2) as grupo:
            tareas = [grupo.submit(migrar) for _ in range(2)]
            for tarea in tareas:
                tarea.result()
        for modo in ["--migrar","--crear-admin"]:
            sp.run([dotnet,dll,modo],cwd=raiz,env=env,check=True)
        url="http://127.0.0.1:"+str(puerto())
        with ThreadingHTTPServer(("127.0.0.1", 0), ProveedorIa) as proveedor:
            env.update(Ia__Url=f"http://127.0.0.1:{proveedor.server_port}/v1/responses",
                       Ia__Clave=secrets.token_hex(20), Ia__Modelo="modelo-qa")
            hilo = Thread(target=proveedor.serve_forever, daemon=True)
            hilo.start()
            api=sp.Popen([dotnet,dll,"--urls",url],cwd=raiz,env=env)
            try:
                verificar()
            finally:
                api.terminate()
                api.wait(timeout=15)
                proveedor.shutdown()
                hilo.join(timeout=5)
    finally:
        sp.run(ctl+["stop","-m","fast"],check=True)
