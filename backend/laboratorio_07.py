"""Valida el laboratorio en PostgreSQL temporal, API real y Android.
Requiere psycopg[binary], PG_BIN, DOTNET_EXE y el APK debug configurado para 5087.
"""
import argparse
from contextlib import suppress
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import subprocess as sp
import tempfile
import time
import urllib.error
import urllib.request
import uuid
import xml.etree.ElementTree as ET

import psycopg

ROOT = Path(__file__).resolve().parents[1]
API = ROOT / "backend/AgroSmart.Api"
ORG = "00000000-0000-4000-8000-000000000001"
ORIGEN = "http://127.0.0.1:5087"
RUTA = f"/api/organizaciones/{ORG}/fichas-productor"
PAQUETE = "com.example.agrosmart_ai_frontend"
parser = argparse.ArgumentParser()
parser.add_argument("--dispositivo", default="emulator-5554")
parser.add_argument("--salida", type=Path, default=ROOT / "evidence/actividad07")
parser.add_argument("--grabar", action="store_true")
parser.add_argument("--solo-swagger", action="store_true")
parser.add_argument("--reanudar", metavar="PREFIJO")
args = parser.parse_args()
args.salida.mkdir(parents=True, exist_ok=True)
pg_bin = Path(os.environ["PG_BIN"])
dotnet = os.getenv("DOTNET_EXE", "dotnet")
adb = [os.getenv("ADB_EXE", "adb"), "-s", args.dispositivo]
clave = secrets.token_hex(10)
correo = "laboratorio07@example.invalid"
prefijo = args.reanudar or "A07" + secrets.token_hex(2)
evidencias = []
token = None
inicio_video = None


def comando(*args, **kwargs):
    return sp.run(args, check=True, **kwargs)


def android(*args, capture=True):
    resultado = sp.run([*adb, *args], capture_output=capture, timeout=25)
    if resultado.returncode:
        raise RuntimeError(f"ADB falló en {' '.join(args[:2])} ({resultado.returncode}).")
    return resultado.stdout


def nodos():
    for _ in range(3):
        android("shell", "uiautomator", "dump", "/data/local/tmp/actividad07.xml")
        xml = android("exec-out", "cat", "/data/local/tmp/actividad07.xml")
        try:
            return list(ET.fromstring(xml).iter("node"))
        except ET.ParseError:
            time.sleep(.4)
    raise AssertionError("No se pudo leer la pantalla Android")


def control(texto, tocar=False):
    for _ in range(4):
        for nodo in nodos():
            if tocar and nodo.get("enabled") != "true":
                continue
            if any(texto.casefold() in nodo.get(k, "").casefold() for k in ("text", "content-desc")):
                if tocar:
                    x, y, x2, y2 = map(int, re.findall(r"\d+", nodo.get("bounds", "")))
                    android("shell", "input", "tap", str((x+x2)//2), str((y+y2)//2))
                return
        time.sleep(.6)
    raise AssertionError(f"Control Android ausente: {texto}")


def abrir():
    android("shell", "am", "force-stop", PAQUETE)
    android("shell", "am", "start", "-W", "-n", PAQUETE + "/.MainActivity")
    control("Explorar demostración", True)
    control("Open navigation menu", True)
    time.sleep(.55)
    android("shell", "input", "swipe", "370", "980", "370", "430", "450")
    control("Sincroniza", True)
    control("Fichas de productores", True)


def escribir(indice, texto, reemplazar=False):
    for intento in range(3):
        editores = [n for n in nodos() if n.get("class") == "android.widget.EditText"]
        if editores[indice].get("focused") == "true":
            break
        x, y, x2, y2 = map(int, re.findall(r"\d+", editores[indice].get("bounds", "")))
        android("shell", "input", "tap", str((x+x2)//2), str((y+y2)//2))
        time.sleep(.7)
    else:
        raise AssertionError(f"Android no dio foco al campo {indice}.")
    if reemplazar:
        android("shell", "input", "keyevent", "123")
        android("shell", "input", "keyevent", *["67"] * 24)
    android("shell", "input", "text", texto.replace(" ", "%s"))
    android("shell", "input", "keyevent", "4")
    time.sleep(.6)


def guardar(nombre, comunidad, anterior=None):
    control(anterior or "Nueva ficha", True)
    escribir(0, nombre, reemplazar=anterior is not None)
    escribir(1, comunidad, reemplazar=anterior is not None)
    control("Guardar localmente", True)
    for _ in range(3):
        if not any(n.get("class") == "android.widget.EditText" for n in nodos()):
            control(nombre)
            return
        time.sleep(.5)
    raise AssertionError("El formulario no confirmó el guardado local.")


def sincronizar():
    control("Sincronizar con Windows", True)
    escribir(0, correo)
    escribir(1, clave)
    control("Conectar", True)
    time.sleep(2)


def captura(nombre, detalle):
    ruta = args.salida / f"{nombre}.png"
    ruta.write_bytes(android("exec-out", "screencap", "-p"))
    evidencias.append(dict(archivo=ruta.name, detalle=detalle,
                           segundos=round(time.monotonic()-inicio_video, 1) if inicio_video else None))
    (args.salida / "resultados.json").write_text(
        json.dumps(evidencias, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"{nombre}: {detalle}", flush=True)


def consultar(ruta, datos=None, esperado=200, autenticar=True):
    headers = {"Content-Type": "application/json"}
    if token and autenticar:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(ORIGEN + ruta, headers=headers,
                                 data=None if datos is None else json.dumps(datos).encode())
    try:
        with urllib.request.urlopen(req, timeout=15) as res:
            assert res.status == esperado
            return json.load(res)
    except urllib.error.HTTPError as error:
        assert error.code == esperado, (ruta, error.code, error.read())


def puerto_libre():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def probar_swagger(db, env, dll):
    from playwright.sync_api import sync_playwright

    global token
    ruta_lote = args.salida / "lote-reintento.json"
    lote = (json.loads(ruta_lote.read_text(encoding="utf-8")) if ruta_lote.exists()
            else {"fichas": [
                {"id": str(uuid.uuid4()), "nombre": "Ficha Swagger " + letra,
                 "comunidad": "Tarija", "actualizadoMs": int(time.time()*1000),
                 "eliminado": False}
                for letra in ("A", "B")
            ]})
    api = sp.Popen([dotnet, dll, "--urls", ORIGEN], env=env)
    try:
        for _ in range(25):
            try:
                acceso = consultar("/api/acceso", {"correo": correo, "contrasena": clave})
                break
            except urllib.error.URLError:
                time.sleep(.5)
        else:
            raise RuntimeError("La Web API no inició.")
        token = acceso["token"]
        assert all(r["aplicada"] for r in consultar(RUTA + "/push", lote))
        with sync_playwright() as p:
            navegador = p.chromium.launch(channel="chrome", headless=True)
            pagina = navegador.new_page(viewport={"width": 1250, "height": 900})
            pagina.goto(ORIGEN + "/swagger/index.html")
            pagina.wait_for_load_state("networkidle")
            pagina.wait_for_function("typeof window.ui?.preauthorizeApiKey === 'function'")
            pagina.evaluate("(jwt) => { window.ui.preauthorizeApiKey('Bearer', jwt); }", token)
            ruta_plantilla = RUTA.replace(ORG, "{organizacionId}") + "/push"
            operacion = pagina.locator(".opblock-post").filter(
                has=pagina.locator(f'[data-path="{ruta_plantilla}"]'))
            operacion.locator(".opblock-summary-control").click()
            operacion.get_by_role("button", name="Try it out").click()
            operacion.locator("table.parameters input").fill(ORG)
            operacion.locator("textarea").fill(json.dumps(lote, indent=2))
            for _ in range(2):
                with pagina.expect_response(lambda r: r.url.endswith(RUTA + "/push")
                                            and r.request.method == "POST") as recibido:
                    operacion.get_by_role("button", name="Execute").click()
                respuesta = recibido.value
                assert respuesta.status == 200 and not any(r["aplicada"] for r in respuesta.json())
            # Oculta el comando generado, que contiene el JWT efímero.
            pagina.add_style_tag(content=".curl-command { display: none !important; }")
            operacion.locator(".responses-wrapper").screenshot(
                path=str(args.salida / "03-swagger-respuesta.png"))
            navegador.close()
        assert db.execute("SELECT count(*) FROM fichas_productor").fetchone() == (len(lote["fichas"]),)
        print("Swagger: dos reenvíos HTTP 200, cero mutaciones, UUID únicos en PostgreSQL.")
    finally:
        api.terminate()
        api.wait(timeout=15)


def probar(db, env, dll, directorio):
    global token
    a, b, editado = prefijo+"-A", prefijo+"-B", prefijo+"-A-editado"
    with socket.socket() as s:
        assert s.connect_ex(("127.0.0.1", 5087)) != 0, "El puerto 5087 ya está ocupado"
    if not args.reanudar:
        abrir()
        guardar(a, "Tarija")
        guardar(b, "San Lorenzo")
        guardar(editado, "Uriondo", a)
        abrir()
    control(editado)
    control(b)
    assert sum("Pendiente" in n.get("content-desc", "") for n in nodos()) >= 2
    assert not db.execute("SELECT 1 FROM fichas_productor").fetchone()
    captura("01-offline-reapertura", "API apagada. Dos fichas y una edición persistieron tras cerrar y reabrir Android.")

    registro = Path(directorio)/"api.log"
    with registro.open("w", encoding="utf-8") as log:
        api = sp.Popen([dotnet, dll, "--urls", ORIGEN], env=env, stdout=log, stderr=log)
        try:
            for _ in range(30):
                try:
                    esquema = consultar("/openapi/v1.json")
                    break
                except (urllib.error.URLError, TimeoutError):
                    time.sleep(.5)
            else:
                raise AssertionError(registro.read_text(encoding="utf-8", errors="replace"))
            ruta_documentada = RUTA.replace(ORG, "{organizacionId}") + "/push"
            assert ruta_documentada in esquema["paths"], esquema["paths"].keys()
            assert "Bearer" in esquema["components"]["securitySchemes"]
            with urllib.request.urlopen(ORIGEN + "/swagger/index.html") as swagger:
                assert b"Swagger UI" in swagger.read()
            consultar(RUTA + "/pull", esperado=401, autenticar=False)
            sincronizar()
            control(editado)
            assert sum("Sincronizado" in n.get("content-desc", "") for n in nodos()) >= 2
            filas = db.execute(
                "SELECT id,nombre,comunidad,actualizado_ms FROM fichas_productor ORDER BY nombre"
            ).fetchall()
            assert {(r[1], r[2]) for r in filas} == {(editado, "Uriondo"), (b, "San Lorenzo")}
            captura("02-push-pull", f"API activa. PostgreSQL confirma {len(filas)} filas. Android muestra Sincronizado.")
            token = consultar("/api/acceso", {"correo": correo, "contrasena": clave})["token"]
            consultar(RUTA.replace(ORG, str(uuid.uuid4())) + "/pull", esperado=403)
            lote = {"fichas": [c["ficha"] for c in consultar(RUTA + "/pull")]}
            consultar(RUTA + "/push", {"fichas": [lote["fichas"][0]] * 2}, esperado=400)
            for _ in range(2):
                assert not any(r["aplicada"] for r in consultar(RUTA + "/push", lote))
            assert db.execute("SELECT count(*) FROM fichas_productor").fetchone() == (2,)
            (args.salida / "lote-reintento.json").write_text(json.dumps(lote, indent=2), encoding="utf-8")
            captura("03-idempotencia", "Se repitió dos veces el mismo POST. Ninguna fila reaplicada. PostgreSQL conserva exactamente dos UUID.")

            guardar(prefijo+"-local", "Tarija", editado)
            control(prefijo+"-local")
            objetivo = next(f for f in lote["fichas"] if f["nombre"] == editado)
            objetivo.update(nombre=prefijo+"-Windows", actualizadoMs=int(time.time()*1000)+1000)
            assert consultar(RUTA + "/push", {"fichas": [objetivo]})[0]["aplicada"]
            sincronizar()
            control(objetivo["nombre"])
            assert db.execute("SELECT nombre FROM fichas_productor WHERE id=%s",
                              (objetivo["id"],)).fetchone() == (objetivo["nombre"],)
            captura("04-lww", "La ficha Windows con Epoch ms mayor reemplazó la edición local.")
            objetivo.update(eliminado=True, actualizadoMs=objetivo["actualizadoMs"]+1)
            assert consultar(RUTA + "/push", {"fichas": [objetivo]})[0]["aplicada"]
            sincronizar()
            control(b)
            assert not any(objetivo["nombre"] in n.get("content-desc", "") for n in nodos())
            assert db.execute("SELECT eliminado FROM fichas_productor WHERE id=%s",
                              (objetivo["id"],)).fetchone() == (True,)
            captura("05-baja-logica", "El pull ocultó la ficha dada de baja. La fila sigue en PostgreSQL con eliminado=true.")
        finally:
            api.terminate()
            api.wait(timeout=15)
            log.flush()
            shutil.copyfile(registro, args.salida / "api-windows.log")


with tempfile.TemporaryDirectory(prefix="agro07-") as temporal:
    temporal = Path(temporal)
    datos = temporal / "postgres"
    pg = puerto_libre()
    pwd = secrets.token_hex(20)
    archivo = temporal / "clave"
    archivo.write_text(pwd+"\n", encoding="ascii")
    comando(pg_bin/"initdb", "-D", datos, "-U", "agro", "-A", "scram-sha-256",
            "--pwfile", archivo, "--locale=C", "-E", "UTF8")
    ctl = [pg_bin/"pg_ctl", "-D", datos, "-w"]
    comando(*ctl, "-l", temporal/"postgres.log", "-o", f"-h 127.0.0.1 -p {pg}", "start")
    nueva_redireccion = False
    try:
        env = {**os.environ, "ConnectionStrings__AgroSmart":
               f"Host=127.0.0.1;Port={pg};Database=postgres;Username=agro;Password={pwd}",
               "Jwt__Clave": secrets.token_hex(32), "ADMIN_CORREO": correo, "ADMIN_CLAVE": clave,
               "AllowedHosts":"127.0.0.1", "Laboratorio__Swagger":"true"}
        dll = API / "bin/Debug/net10.0/AgroSmart.Api.dll"
        for modo in ("--migrar", "--migrar", "--crear-admin"):
            comando(dotnet, dll, modo, env=env)
        if not args.solo_swagger:
            redirecciones = android("reverse", "--list").decode()
            if "tcp:5087" not in redirecciones:
                android("reverse", "tcp:5087", "tcp:5087")
                nueva_redireccion = True
        grabacion = None
        video_remoto = f"/data/local/tmp/{prefijo}.mp4"
        if args.grabar:
            if sp.run([*adb, "shell", "pidof", "screenrecord"], capture_output=True).stdout.strip():
                raise RuntimeError("Ya hay una grabación Android activa.")
            grabacion = sp.Popen([*adb, "shell", "screenrecord", "--time-limit", "175",
                                  "--size", "480x854", "--bit-rate", "1000000", video_remoto])
            inicio_video = time.monotonic()
        try:
            with psycopg.connect(host="127.0.0.1", port=pg, user="agro", password=pwd,
                                 dbname="postgres", autocommit=True) as db:
                if args.solo_swagger:
                    probar_swagger(db, env, dll)
                else:
                    probar(db, env, dll, temporal)
        finally:
            if grabacion:
                with suppress(sp.SubprocessError, RuntimeError):
                    if grabacion.poll() is None:
                        pid = android("shell", "pidof", "screenrecord").decode().strip()
                        android("shell", "kill", "-2", pid)
                    grabacion.wait(timeout=20)
                    android("pull", video_remoto, str(args.salida / "android.mp4"))
        if not args.solo_swagger:
            (args.salida / "resultados.json").write_text(
                json.dumps(evidencias, ensure_ascii=False, indent=2), encoding="utf-8")
    finally:
        if nueva_redireccion:
            with suppress(sp.SubprocessError, RuntimeError):
                android("reverse", "--remove", "tcp:5087")
        comando(*ctl, "stop", "-m", "fast")
