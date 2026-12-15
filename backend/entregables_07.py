"""Construye el PDF y el vídeo local a partir de evidencias ya verificadas."""
import json
from pathlib import Path
import subprocess
import tempfile
import textwrap

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFont
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.units import cm
from reportlab.platypus import (
    Image as PdfImage, PageBreak, Paragraph, SimpleDocTemplate, Spacer,
    Table, TableStyle,
)

root = Path(__file__).resolve().parents[1]
carpeta = root / "evidence/actividad07"
pruebas = json.loads((carpeta / "resultados.json").read_text(encoding="utf-8"))
fuentes = Path("C:/Windows/Fonts")
verde = "#183C32"
blanco = "#F4F7F1"


def fuente(nombre, size):
    return ImageFont.truetype(str(fuentes / nombre), size)


def tarjeta(titulo, descripcion, imagen=None):
    lienzo = Image.new("RGB", (1280, 720), blanco)
    dibujo = ImageDraw.Draw(lienzo)
    dibujo.rectangle((0, 0, 1279, 92), fill=verde)
    dibujo.text((32, 25), titulo, fill="white", font=fuente("arialbd.ttf", 32))
    x = 38
    if imagen:
        with Image.open(imagen) as original:
            foto = original.copy()
        foto.thumbnail((610, 576))
        lienzo.paste(foto, (32, 112))
        x += foto.width + 35
    ancho = max(22, (1220-x)//13)
    dibujo.multiline_text((x, 145), "\n".join(textwrap.wrap(descripcion, ancho)),
                          fill=verde, font=fuente("arial.ttf", 24), spacing=14)
    return lienzo


def modelo(archivo, inicio, fin, destino):
    codigo = archivo.read_text(encoding="utf-8").splitlines()[inicio:fin]
    lienzo = Image.new("RGB", (1100, 84 + 29*len(codigo)), "#15271F")
    dibujo = ImageDraw.Draw(lienzo)
    dibujo.text((20, 14), archivo.name, fill="#DCF0D5", font=fuente("arialbd.ttf", 24))
    for i, linea in enumerate(codigo, 1):
        dibujo.text((20, 51+(i-1)*29), f"{inicio+i:02}  {linea}", fill="white",
                    font=fuente("consola.ttf", 18))
    lienzo.save(destino)


def pdf_img(ruta, ancho, altura):
    with Image.open(ruta) as foto:
        escala = min(ancho/foto.width, altura/foto.height)
        return PdfImage(str(ruta), foto.width*escala, foto.height*escala)


def pdf():
    modelo(root/"backend/AgroSmart.Api/Infraestructura/RepositorioFichas.cs",
           0, 8, carpeta/"modelo-csharp.png")
    modelo(root/"lib/features/sync/repositorio_fichas.dart",
           12, 37, carpeta/"modelo-dart.png")
    estilos = getSampleStyleSheet()
    estilos["Title"].textColor = colors.HexColor(verde)
    p = lambda texto: Paragraph(texto, estilos["BodyText"])
    h = lambda texto: Paragraph(texto, estilos["Heading2"])
    swagger = carpeta/"03-swagger-respuesta.png"
    historia = [
        Paragraph("Consolidación Offline-First", estilos["Title"]),
        h("Actividad 7 · AgroSmart AI"),
        p("Programación Web I · Resiliencia de sistemas · ODS 8 y 9"),
        Spacer(1, 18),
        p("<b>Estudiante</b> __________________________________________"),
        p("<b>Equipo e integrantes</b> __________________________________"),
        p("<b>Repositorio de origen</b> https://github.com/Adalid-web/Actividad5"),
        p("<b>Rama y commits publicados de la Actividad 7</b> ___________________"),
        p("<b>Enlace público de lector al video en Drive</b> ___________________"),
        Spacer(1, 18),
        h("Adaptación al dominio"),
        p("La ficha de productor identifica a una persona por su nombre y comunidad. "
          "El dispositivo puede registrar y editar fichas durante una visita de campo sin señal. "
          "Flutter genera el UUID, SQLite conserva la copia operativa y la API concilia por marca Epoch UTC "
          "cuando vuelve la conexión. Las bajas se propagan de forma lógica."),
        h("Modelo de la API"),
        pdf_img(carpeta/"modelo-csharp.png", 17*cm, 5*cm),
        h("Modelo de Flutter"),
        pdf_img(carpeta/"modelo-dart.png", 17*cm, 9*cm),
        PageBreak(),
        h("Laboratorio del Caos"),
    ]
    filas = []
    for prueba in pruebas:
        filas.append([pdf_img(carpeta/prueba["archivo"], 4.5*cm, 5.4*cm),
                      p(f"<b>{Path(prueba['archivo']).stem.replace('-', ' ')}</b><br/>{prueba['detalle']}")])
    tabla = Table(filas, colWidths=[5.1*cm, 11.8*cm])
    tabla.setStyle(TableStyle([("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
                               ("BOTTOMPADDING", (0, 0), (-1, -1), 8)]))
    historia.append(tabla)
    if swagger.exists():
        historia.extend([h("Reenvío desde Swagger UI"),
                         pdf_img(swagger, 17*cm, 9*cm)])
    historia.extend([
        h("Aporte y reflexión individual"),
        p("Completa cinco líneas en primera persona. Describe el componente que implementaste, "
          "la prueba que verificaste, la decisión de diseño y su efecto en la continuidad del negocio."),
        *[p("_________________________________________________________________") for _ in range(5)],
    ])
    SimpleDocTemplate(str(carpeta/"Consolidacion_OfflineFirst_ApellidoNombre.pdf"),
                      rightMargin=42, leftMargin=42, topMargin=45, bottomMargin=45,
                      title="Actividad 7 - Consolidación Offline-First").build(historia)


def video():
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    with tempfile.TemporaryDirectory(prefix="agro07-video-") as tmp:
        temp = Path(tmp)
        panel = temp/"panel.png"
        tarjeta("Actividad 7 · AgroSmart AI",
                "Grabación de Android. El laboratorio detiene y arranca la API ASP.NET Core. "
                "El flujo usa Drift en Android y PostgreSQL en Windows. Después de la grabación "
                "se muestran las consultas y comprobaciones de cada fase.").crop((0, 0, 875, 720)).save(panel)
        opciones = ["-r", "24", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-an", "-preset", "fast"]
        clips = []
        origenes = [carpeta/nombre for nombre in ("android-offline.mp4", "android.mp4")]
        for i, origen in enumerate(origenes):
            if not origen.exists():
                continue
            clip = temp/f"android-{i}.mp4"
            subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-i", str(origen),
                "-loop", "1", "-i", str(panel), "-filter_complex",
                "[0:v]setpts=0.34*PTS,scale=405:720:force_original_aspect_ratio=decrease,"
                "pad=405:720:(ow-iw)/2:(oh-ih)/2[v];[v][1:v]hstack=shortest=1",
                *opciones, str(clip)], check=True)
            clips.append(clip)
        tarjetas = [(Path(c["archivo"]).stem.replace("-", " "), c["detalle"], carpeta/c["archivo"])
                    for c in pruebas]
        swagger = carpeta/"03-swagger-respuesta.png"
        if swagger.exists():
            tarjetas.insert(3, ("Swagger UI · reintentos", "Dos reenvíos del mismo JSON devolvieron HTTP 200. "
                "La API indicó aplicada=false y PostgreSQL conservó un registro por UUID.", swagger))
        for i, (titulo, descripcion, foto) in enumerate(tarjetas):
            imagen = temp/f"evidencia-{i}.png"
            tarjeta(titulo, descripcion, foto).save(imagen)
            clip = imagen.with_suffix(".mp4")
            subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-loop", "1", "-i",
                            str(imagen), "-t", "7", *opciones, str(clip)], check=True)
            clips.append(clip)
        lista = temp/"clips.txt"
        lista.write_text("\n".join(f"file '{ruta.name}'" for ruta in clips), encoding="utf-8")
        subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-f", "concat", "-safe", "0",
            "-i", str(lista), "-c", "copy", "-movflags", "+faststart",
            str(carpeta/"Demostracion_Actividad_07.mp4")], check=True)


if __name__ == "__main__":
    pdf()
    video()
