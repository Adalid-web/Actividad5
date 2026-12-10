import '../ui/agro_design.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show MethodChannel;
import '../build_capabilities.dart';
import 'desktop_worker.dart';
import 'local_file_browser.dart';
import 'dart:async';
import '../auth/local_auth.dart';
import '../auth/resource_access.dart';

class PlantScannerPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final WorkspaceAccess access;
  final bool available, enabled;
  final bool Function() current, begin;
  final VoidCallback end;
  final Future<void> Function(String) pick;
  final Future<Uint8List> Function(String) read;
  const PlantScannerPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.access,
    required this.available,
    required this.enabled,
    required this.current,
    required this.begin,
    required this.end,
    required this.pick,
    required this.read,
  });
  @override
  State<PlantScannerPanel> createState() => _PlantScannerPanelState();
}

class _PlantScannerPanelState extends State<PlantScannerPanel> {
  final server = TextEditingController(),
      onlineOrg = TextEditingController(),
      onlineUser = TextEditingController(),
      onlineSecret = TextEditingController(),
      localSecret = TextEditingController(),
      removeSecret = TextEditingController(),
      imagePath = TextEditingController();
  List<ResourceSummary> crops = const [];
  String? crop, notice, removeId, pdfDigest, photoOrigin;
  List<Map<String, Object?>> pdfImages = const [];
  Map<String, Object?>? pdfSelected;
  PlantPhotoOrigin? retainedOrigin;
  Uint8List? photo;
  List<PrivateAssetSummary>? savedPhotos;
  ui.Image? savedPreview;
  PlantProvenance? provenance;
  String? deleteAssetId;
  bool retainImage = false;
  ui.Image? preview;
  PlantAnalysisRecord? result;
  List<PlantAnalysisRecord>? history;
  int operationEpoch = 0;
  bool analyzing = false;
  bool busy = false,
      consent = false,
      retain = false,
      offline = false,
      localAvailable = false;
  final desktopWorker = LocalComputeWorker();
  static const native = MethodChannel('com.agrosmart/plant_local_v1');
  @override
  void initState() {
    super.initState();
    if (desktopWorkerSupported || nativeVisionEnabled) unawaited(_checkLocal());
  }

  Future<void> _checkLocal() async {
    try {
      final v = desktopWorkerSupported
          ? await desktopWorker.visionAvailable(
              current: () => mounted && widget.current(),
            )
          : await native.invokeMethod<bool>('available');
      if (mounted && widget.current()) {
        setState(() => localAvailable = v == true);
      }
    } catch (_) {}
  }

  bool get ready => !busy && widget.enabled && widget.current();
  bool get write =>
      widget.access.roles.contains('Owner') &&
      widget.access.permissions.contains('activity.create') &&
      widget.access.canPortableArchive;
  void clearPhoto() {
    final old = photo;
    photo = null;
    photoOrigin = null;
    retainedOrigin = null;
    consent = false;
    retain = false;
    retainImage = false;
    preview?.dispose();
    preview = null;
    if (old != null) old.fillRange(0, old.length, 0);
  }

  @override
  void dispose() {
    operationEpoch++;
    desktopWorker.cancel();
    if (nativeVisionEnabled) {
      unawaited(native.invokeMethod<void>('cancel').catchError((Object _) {}));
    }
    clearPhoto();
    savedPreview?.dispose();
    savedPreview = null;
    for (final c in [
      server,
      onlineOrg,
      onlineUser,
      onlineSecret,
      localSecret,
      removeSecret,
      imagePath,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() f) async {
    if (!ready || !widget.begin()) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await f();
    } catch (_) {
      if (mounted && widget.current()) {
        setState(
          () => notice =
              'Operación no disponible. Verifica los permisos, la imagen y el servicio QA.',
        );
      }
    } finally {
      widget.end();
      if (mounted) {
        onlineSecret.clear();
        localSecret.clear();
        removeSecret.clear();
        setState(() => busy = false);
      }
    }
  }

  Future<void> listCrops({String? after}) => run(() async {
    final page = await widget.auth.browseFarm(
      widget.org,
      ResourceKind.cropBatch,
      after: after,
    );
    if (mounted && widget.current()) {
      setState(() {
        crops = page;
        crop = null;
        clearPhoto();
        result = null;
      });
    }
  });
  Future<void> inspectPdf() => run(() async {
    final r = await desktopWorker.previewAttachment(
      imagePath.text,
      current: () => mounted && widget.current(),
    );
    if (!mounted || !widget.current()) return;
    if (r['format'] != 'pdf' ||
        r['sha256'] is! String ||
        r['images'] is! List) {
      throw const FormatException('PDF');
    }
    setState(() {
      pdfDigest = r['sha256'] as String;
      pdfImages = (r['images'] as List)
          .map((e) => Map<String, Object?>.from(e as Map))
          .toList();
      pdfSelected = null;
      notice = pdfImages.isEmpty ? 'Sin imágenes raster compatibles.' : null;
    });
  });
  void changePath(String path) {
    setState(() {
      imagePath.text = path;
      clearPhoto();
      result = null;
      pdfDigest = null;
      pdfImages = const [];
      pdfSelected = null;
    });
  }

  Future<void> readPhoto({bool desktop = false}) async {
    final id = crop;
    if (id == null) return;
    await run(() async {
      final data = desktop
          ? (imagePath.text.toLowerCase().endsWith('.pdf')
                ? await desktopWorker.loadPdfPhoto(
                    imagePath.text,
                    pdfSelected!['page'] as int,
                    pdfSelected!['index'] as int,
                    pdfDigest!,
                    current: () => mounted && widget.current(),
                  )
                : await desktopWorker.loadPlantFile(
                    imagePath.text,
                    current: () => mounted && widget.current(),
                  ))
          : await widget.read(id);
      ui.Codec? codec;
      ui.Image? decoded;
      try {
        codec = await ui.instantiateImageCodec(data);
        decoded = (await codec.getNextFrame()).image;
        if (!mounted || !widget.current()) {
          data.fillRange(0, data.length, 0);
          return;
        }
        final safe = decoded;
        setState(() {
          clearPhoto();
          photo = data;
          preview = safe;
          retainedOrigin =
              desktop &&
                  pdfSelected != null &&
                  imagePath.text.toLowerCase().endsWith('.pdf')
              ? PlantPhotoOrigin(
                  'pdf_image',
                  sourceSha: pdfDigest,
                  page: pdfSelected!['page'] as int,
                  index: pdfSelected!['index'] as int,
                )
              : PlantPhotoOrigin(desktop ? 'local_file' : 'camera_gallery');
          photoOrigin =
              desktop &&
                  pdfSelected != null &&
                  imagePath.text.toLowerCase().endsWith('.pdf')
              ? 'PDF · página ${pdfSelected!['page']} · imagen ${pdfSelected!['index']}'
              : desktop
              ? 'Fotografía de archivo local'
              : 'Captura o galería local';
          result = null;
          consent = false;
          retain = false;
        });
        decoded = null;
      } catch (_) {
        data.fillRange(0, data.length, 0);
        rethrow;
      } finally {
        decoded?.dispose();
        codec?.dispose();
      }
    });
  }

  Future<void> analyze() async {
    final id = crop, image = photo;
    if (id == null ||
        image == null ||
        !consent ||
        (offline && !localAvailable)) {
      return;
    }
    final address = server.text,
        user = onlineUser.text,
        organization = onlineOrg.text,
        password = onlineSecret.text,
        local = localSecret.text,
        keep = retain,
        keepImage = retain && retainImage,
        origin = retainedOrigin ?? const PlantPhotoOrigin('unspecified'),
        useLocal = offline && localAvailable;
    if (!ready) return;
    final epoch = ++operationEpoch;
    bool current() => mounted && widget.current() && epoch == operationEpoch;
    onlineSecret.clear();
    localSecret.clear();
    setState(() => consent = false);
    await run(() async {
      setState(() => analyzing = true);
      try {
        final answer = useLocal
            ? await widget.auth.analyzePlantOffline(
                widget.org,
                id,
                image,
                localPassword: local,
                consent: true,
                retain: keep,
                retainImage: keepImage,
                origin: origin,
                current: current,
                desktopWorker: desktopWorkerSupported ? desktopWorker : null,
              )
            : await widget.auth.analyzePlantPhoto(
                widget.org,
                id,
                image,
                server: address,
                onlineUser: user,
                onlinePassword: password,
                onlineOrganization: organization,
                localPassword: local,
                consent: true,
                retain: keep,
                retainImage: keepImage,
                origin: origin,
                current: current,
              );
        if (current()) {
          setState(() {
            result = answer;
            history = null;
            savedPhotos = null;
            notice = keep
                ? 'Resultado guardado en el historial local.'
                : 'Resultado no guardado.';
          });
        }
      } catch (_) {
        if (current()) rethrow;
      } finally {
        if (mounted) {
          setState(() {
            analyzing = false;
            clearPhoto();
          });
        }
      }
    });
  }

  void cancelAnalysis() {
    if (!analyzing) return;
    operationEpoch++;
    desktopWorker.cancel();
    if (nativeVisionEnabled) {
      unawaited(native.invokeMethod<void>('cancel').catchError((Object _) {}));
    }
    setState(() {
      analyzing = false;
      notice =
          'Cancelación solicitada. Un resultado ya confirmado no se elimina automáticamente.';
    });
  }

  Future<void> listHistory({PlantAnalysisRecord? after}) => run(() async {
    final page = await widget.auth.plantAnalyses(widget.org, after: after);
    if (mounted && widget.current()) setState(() => history = page);
  });
  Future<void> inspectProvenance(PlantAnalysisRecord row) => run(() async {
    final value = await widget.auth.plantProvenance(widget.org, row.id);
    if (mounted && widget.current()) {
      setState(() {
        provenance = value;
        savedPreview?.dispose();
        savedPreview = null;
        notice = value == null
            ? 'No existe procedencia privada visible para este resultado.'
            : null;
      });
    }
  });
  Future<void> listPhotos() => run(() async {
    final session = widget.auth.session;
    if (session == null) throw const AuthDenied();
    final rows = await widget.auth.privateAssets(widget.org, expected: session);
    if (mounted && widget.current()) {
      setState(
        () => savedPhotos = rows
            .where((r) => r.cropId != null && r.format == 'jpeg')
            .toList(),
      );
    }
  });
  Future<void> showSavedPhoto(String id) => run(() async {
    final session = widget.auth.session;
    if (session == null) throw const AuthDenied();
    final bytes = await widget.auth.readPrivatePlantPhoto(
      widget.org,
      id,
      expected: session,
      active: () => mounted && widget.current(),
    );
    ui.Codec? codec;
    ui.Image? decoded;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      decoded = (await codec.getNextFrame()).image;
      if (!mounted || !widget.current()) return;
      setState(() {
        savedPreview?.dispose();
        savedPreview = decoded;
        decoded = null;
      });
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      codec?.dispose();
      decoded?.dispose();
    }
  });
  Future<void> removeSavedPhoto() => run(() async {
    final session = widget.auth.session, id = deleteAssetId;
    if (session == null || id == null) throw const AuthDenied();
    await widget.auth.deletePrivateAsset(
      widget.org,
      id,
      expected: session,
      consent: true,
    );
    if (mounted && widget.current()) {
      setState(() {
        deleteAssetId = null;
        savedPhotos = null;
        savedPreview?.dispose();
        savedPreview = null;
        notice =
            'Fotografía eliminada del almacén actual; los respaldos anteriores pueden conservarla.';
      });
    }
  });
  Widget field(TextEditingController c, String title, {bool secret = false}) =>
      TextField(
        controller: c,
        enabled: ready,
        obscureText: secret,
        enableSuggestions: !secret,
        autocorrect: !secret,
        maxLength: secret ? 128 : 200,
        decoration: InputDecoration(labelText: title),
      );
  String describe(PlantAnalysisRecord r) => switch (r.status) {
    'hypothesis' =>
      'Hipótesis: ${r.label!.replaceAll('_', ' ')} · puntuación ${(r.score! * 100).toStringAsFixed(1)} % (no es probabilidad de enfermedad)',
    'quality_rejected' => 'Imagen no adecuada (${r.reason}).',
    'uncertain' => 'No se obtuvo una hipótesis suficientemente fiable.',
    _ => 'Resultado no disponible',
  };
  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AgroSectionHeader(
            eyebrow: 'VISIÓN AGRÍCOLA',
            title: 'Escáner de plantas · QA',
            description:
                'Fotografía, cultivo autorizado y resultado orientativo. Alcance candidato: vid, papa, maíz y tomate.',
          ),
          const SizedBox(height: 12),
          const AgroStatusLabel(
            label: 'Diagnóstico de campo pendiente de validación',
            icon: Icons.science_outlined,
          ),
          const Text(
            'La cámara externa y galería cierran la sesión. Vuelve a entrar con la misma cuenta y espacio. La foto se mantiene solo durante la operación; se conserva la huella y el resultado si lo autorizas. Guardar la fotografía saneada exige un consentimiento independiente y almacenamiento candidato disponible. La cámara candidata solicita el archivo de resolución completa a la cámara externa; sanea la foto y descarta el original temporal. Se rechazan archivos mayores a 10 MiB o 12 megapíxeles.',
          ),
          if (write) ...[
            if (!desktopWorkerSupported)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: ready ? () => widget.pick('gallery') : null,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Galería (JPEG/PNG)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: ready ? () => widget.pick('camera') : null,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Cámara QA · foto completa'),
                  ),
                ],
              ),
            if (widget.available || desktopWorkerSupported) ...[
              const Text(
                'Selección disponible temporalmente. Selecciona un cultivo autorizado antes de abrirla.',
              ),
              OutlinedButton(
                onPressed: ready ? () => listCrops() : null,
                child: const Text('Cargar cultivos'),
              ),
              for (final c in crops)
                ListTile(
                  title: Text(c.label),
                  selected: crop == c.id,
                  onTap: ready
                      ? () => setState(() {
                          crop = c.id;
                          clearPhoto();
                          result = null;
                        })
                      : null,
                ),
              if (crops.length == 50)
                TextButton(
                  onPressed: ready
                      ? () => listCrops(after: crops.last.id)
                      : null,
                  child: const Text('Más cultivos'),
                ),
              if (widget.available)
                FilledButton(
                  onPressed: ready && crop != null ? () => readPhoto() : null,
                  child: const Text('Abrir imagen seleccionada'),
                ),
              if (desktopWorkerSupported) ...[
                LocalFileBrowser(
                  extensions: const {
                    'jpg',
                    'jpeg',
                    'png',
                    'webp',
                    'bmp',
                    'tiff',
                    'tif',
                    'pdf',
                  },
                  current: widget.current,
                  enabled: ready,
                  selected: changePath,
                ),
                TextField(
                  controller: imagePath,
                  enabled: ready,
                  maxLength: 1024,
                  onChanged: (_) => setState(() {
                    clearPhoto();
                    result = null;
                    pdfDigest = null;
                    pdfImages = const [];
                    pdfSelected = null;
                  }),
                  decoration: const InputDecoration(
                    labelText: 'Ruta local de foto o PDF',
                  ),
                ),
                if (imagePath.text.toLowerCase().endsWith('.pdf')) ...[
                  OutlinedButton(
                    onPressed: ready ? inspectPdf : null,
                    child: const Text('Consultar imágenes del PDF'),
                  ),
                  for (final row in pdfImages)
                    ListTile(
                      title: Text(
                        'Página ${row["page"]} · imagen ${row["index"]}',
                      ),
                      subtitle: Text('${row["width"]} × ${row["height"]}'),
                      selected: identical(row, pdfSelected),
                      onTap: ready
                          ? () => setState(() {
                              clearPhoto();
                              result = null;
                              pdfSelected = row;
                            })
                          : null,
                    ),
                  const Text(
                    'Confirma que la imagen seleccionada es una fotografía de una planta, no un gráfico ni una página.',
                  ),
                ],
                OutlinedButton(
                  onPressed:
                      ready &&
                          crop != null &&
                          (!imagePath.text.toLowerCase().endsWith('.pdf') ||
                              pdfSelected != null)
                      ? () => readPhoto(desktop: true)
                      : null,
                  child: const Text('Importar fotografía local'),
                ),
              ],
            ],
            if (photo != null) ...[
              Text(photoOrigin ?? 'Imagen local'),
              Semantics(
                label: 'Vista previa de la foto seleccionada',
                image: true,
                child: RawImage(
                  image: preview,
                  height: 220,
                  fit: BoxFit.contain,
                ),
              ),
              if (localAvailable)
                SwitchListTile(
                  value: offline,
                  onChanged: ready
                      ? (v) => setState(() {
                          offline = v;
                          consent = false;
                        })
                      : null,
                  title: const Text(
                    'Inferencia offline con modelo QA revisado',
                  ),
                ),
              Text(
                offline && localAvailable
                    ? 'La imagen se procesa en CPU en este dispositivo. No se envía a un proveedor.'
                    : 'Análisis mediante servidor local HTTPS autorizado. Se enviará solo esta imagen saneada a la organización online indicada. Revisa que la foto no muestre información privada.',
              ),
              if (!offline || !localAvailable) ...[
                field(server, 'Dirección HTTPS QA'),
                field(onlineOrg, 'Organización online QA'),
                field(onlineUser, 'Usuario online QA'),
                field(onlineSecret, 'Contraseña online QA', secret: true),
              ],
              field(localSecret, 'Contraseña local', secret: true),
              CheckboxListTile(
                value: consent,
                onChanged: ready
                    ? (v) => setState(() => consent = v == true)
                    : null,
                title: Text(
                  offline && localAvailable
                      ? 'Autorizo procesar esta imagen en el dispositivo.'
                      : 'Autorizo enviar esta imagen a mi servidor QA local para análisis.',
                ),
              ),
              CheckboxListTile(
                value: retain,
                onChanged: ready
                    ? (v) => setState(() {
                        retain = v == true;
                        if (!retain) retainImage = false;
                      })
                    : null,
                title: const Text(
                  'Guardar resultado y huella en el historial cifrado local',
                ),
              ),
              if (modelRegistryEnabled)
                CheckboxListTile(
                  value: retainImage,
                  onChanged: ready && retain
                      ? (v) => setState(() => retainImage = v == true)
                      : null,
                  title: const Text(
                    'Guardar también la fotografía saneada, cifrada y privada (máx. 2 MiB)',
                  ),
                ),
              FilledButton(
                onPressed: ready && consent ? analyze : null,
                child: const Text('Analizar imagen'),
              ),
              TextButton(
                onPressed: ready ? () => setState(clearPhoto) : null,
                child: const Text('Descartar foto'),
              ),
            ],
          ],
          if (result != null) ...[
            Text(describe(result!)),
            const Text(
              'Orientación, no diagnóstico definitivo. Consulta a un agrónomo.',
            ),
          ],
          OutlinedButton(
            onPressed: ready ? () => listHistory() : null,
            child: const Text('Consultar historial de análisis'),
          ),
          if (history?.isEmpty == true) const Text('No hay análisis visibles.'),
          for (final r in history ?? const <PlantAnalysisRecord>[])
            ListTile(
              title: Text(r.crop),
              subtitle: Text(
                '${DateTime.parse(r.observedAt).toLocal()}\n${describe(r)}',
              ),
              trailing: widget.access.roles.contains('Owner')
                  ? IconButton(
                      tooltip: 'Eliminar resultado del historial actual',
                      onPressed: ready
                          ? () => setState(() => removeId = r.id)
                          : null,
                      icon: const Icon(Icons.delete_outline),
                    )
                  : null,
            ),
          if (modelRegistryEnabled)
            for (final r in history ?? const <PlantAnalysisRecord>[])
              TextButton(
                onPressed: ready ? () => inspectProvenance(r) : null,
                child: Text(
                  'Procedencia · ${r.crop} · ${DateTime.parse(r.observedAt).toLocal()}',
                ),
              ),
          if (provenance != null) ...[
            AgroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Origen: ${provenance!.origin}'),
                  Text('Motor: ${provenance!.engine}'),
                  Text('Preprocesamiento: ${provenance!.preprocess}'),
                  if (provenance!.page != null)
                    Text(
                      'PDF · página ${provenance!.page} · imagen ${provenance!.index}',
                    ),
                  if (provenance!.sourceSha != null)
                    SelectableText(
                      'Huella documento: ${provenance!.sourceSha}',
                    ),
                  if (provenance!.abstention != null)
                    Text('Abstención: ${provenance!.abstention}'),
                  if (provenance!.assetId != null)
                    TextButton(
                      onPressed: ready
                          ? () => showSavedPhoto(provenance!.assetId!)
                          : null,
                      child: const Text('Ver fotografía privada'),
                    ),
                ],
              ),
            ),
          ],
          if (modelRegistryEnabled) ...[
            OutlinedButton(
              onPressed: ready ? listPhotos : null,
              child: const Text('Consultar mis fotografías privadas'),
            ),
            if (savedPhotos?.isEmpty == true)
              const Text('No hay fotografías privadas accesibles.'),
            for (final a in savedPhotos ?? const <PrivateAssetSummary>[])
              ListTile(
                title: Text('Fotografía · ${a.createdAt}'),
                subtitle: Text('${a.size} bytes'),
                onTap: ready ? () => showSavedPhoto(a.id) : null,
                trailing: IconButton(
                  tooltip: 'Preparar eliminación de fotografía',
                  onPressed: ready
                      ? () => setState(() => deleteAssetId = a.id)
                      : null,
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            if (deleteAssetId != null) ...[
              const Text(
                'Solo se elimina si no está vinculada a un diagnóstico. Los respaldos anteriores no se modifican.',
              ),
              FilledButton(
                onPressed: ready ? removeSavedPhoto : null,
                child: const Text('Confirmar eliminación de fotografía'),
              ),
              TextButton(
                onPressed: ready
                    ? () => setState(() => deleteAssetId = null)
                    : null,
                child: const Text('Cancelar'),
              ),
            ],
            if (savedPreview != null) ...[
              Semantics(
                image: true,
                label: 'Fotografía privada',
                child: RawImage(
                  image: savedPreview,
                  height: 200,
                  fit: BoxFit.contain,
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  savedPreview?.dispose();
                  savedPreview = null;
                }),
                child: const Text('Cerrar fotografía'),
              ),
            ],
          ],
          if (history?.length == 50)
            TextButton(
              onPressed: ready ? () => listHistory(after: history!.last) : null,
              child: const Text('Más resultados'),
            ),
          if (removeId != null) ...[
            const Text('La eliminación no elimina copias cifradas anteriores.'),
            field(removeSecret, 'Confirma contraseña local', secret: true),
            FilledButton(
              onPressed: ready
                  ? () => run(() async {
                      await widget.auth.removePlantAnalysis(
                        widget.org,
                        removeId!,
                        removeSecret.text,
                      );
                      if (mounted && widget.current()) {
                        setState(() {
                          removeId = null;
                          history = null;
                          provenance = null;
                          savedPhotos = null;
                          savedPreview?.dispose();
                          savedPreview = null;
                        });
                      }
                    })
                  : null,
              child: const Text('Confirmar eliminación'),
            ),
            TextButton(
              onPressed: ready ? () => setState(() => removeId = null) : null,
              child: const Text('Volver'),
            ),
          ],
          if (busy) ...[
            const LinearProgressIndicator(),
            if (analyzing)
              TextButton(
                onPressed: cancelAnalysis,
                child: const Text('Cancelar análisis'),
              ),
          ],
          if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        ],
      ),
    );
  }
}
