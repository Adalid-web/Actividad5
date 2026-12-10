import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:cryptography/cryptography.dart' show Sha256;
import 'desktop_worker.dart';
import 'local_file_browser.dart';
import 'document_library.dart';
import '../auth/resource_access.dart' show ResourceSummary;
import '../auth/local_auth.dart';
import '../ui/agro_design.dart';

/// Session-only evidence. Indexing is explicit; visual generation requires
/// separate consent and a reviewed, isolated local daemon.
class AttachmentPanel extends StatefulWidget {
  final bool Function() current;
  final Future<void> Function() authorize;
  final LocalAuth? privateAuth;
  final LocalSession? privateSession;
  final String? privateOrg;
  final Future<void> Function(String, String, String, String, bool Function())?
  indexDocument;
  final Future<int> Function(List<(String, String)>, bool Function())?
  importProducers;
  final Set<String> importKinds;
  final Future<List<ResourceSummary>> Function(String, String)? importParents;
  final Future<int> Function(
    String,
    String?,
    List<List<String>>,
    bool Function(),
  )?
  importMapped;
  const AttachmentPanel({
    super.key,
    required this.current,
    required this.authorize,
    this.privateAuth,
    this.privateSession,
    this.privateOrg,
    this.indexDocument,
    this.importProducers,
    this.importKinds = const {},
    this.importParents,
    this.importMapped,
  });
  @override
  State<AttachmentPanel> createState() => _AttachmentPanelState();
}

class _AttachmentPanelState extends State<AttachmentPanel>
    with WidgetsBindingObserver {
  final path = TextEditingController(),
      question = TextEditingController(),
      title = TextEditingController(),
      source = TextEditingController(),
      rights = TextEditingController();
  int? selectedTable, selectedDoc, nameColumn, communityColumn;
  bool confirmWrite = false;
  final worker = LocalComputeWorker();
  List<PrivateAssetSummary>? retained;
  int? saveAssetIndex;
  String? deleteAssetId;
  bool assetConsent = false;
  bool get hasVault =>
      widget.privateAuth != null &&
      widget.privateSession != null &&
      widget.privateOrg != null;
  static const fields = <String, List<String>>{
    'plot': ['Nombre', 'Ubicación', 'Superficie ha (decimal con punto)'],
    'crop': [
      'Cultivo',
      'Variedad (puede estar vacía)',
      'Siembra YYYY-MM-DD',
      'Cosecha estimada YYYY-MM-DD (opcional)',
    ],
    'activity': [
      'Tipo (planting, irrigation, fertilization, pestControl, other)',
      'Descripción (opcional)',
      'Fecha/hora UTC ISO 8601 con Z',
    ],
    'harvest': [
      'Descripción (opcional)',
      'Fecha/hora UTC ISO 8601 con Z',
      'Cantidad decimal (hasta tres decimales)',
      'Unidad kg, l o unit',
    ],
    'input': ['Nombre', 'Categoría', 'Unidad kg, l o unit'],
  };
  static const kindLabels = {
    'plot': 'Parcelas',
    'crop': 'Cultivos',
    'activity': 'Actividades',
    'harvest': 'Registros de cosecha',
    'input': 'Insumos sin saldo inicial',
  };
  String? importKind, parent;
  int? mappedTable;
  List<int?> mapping = [];
  List<ResourceSummary> parents = const [];
  final parentQuery = TextEditingController();
  bool get mappedReady =>
      mappedTable != null &&
      importKind != null &&
      mapping.isNotEmpty &&
      mapping.every((v) => v != null) &&
      mapping.toSet().length == mapping.length &&
      (importKind == 'input' || parent != null);
  void clearMapped() {
    mappedTable = null;
    importKind = null;
    parent = null;
    mapping = [];
    parents = const [];
    parentQuery.clear();
    confirmWrite = false;
  }

  final model = TextEditingController(), modelPin = TextEditingController();
  String profile = 'light';
  bool localOnly = false, visualConsent = false;
  int? selectedImage;
  String? visualAnswer, visualPartial, capability;
  final List<Map<String, Object?>> evidence = [];
  ui.Image? image;
  String? notice;
  List<String> matches = const [];
  bool busy = false, consent = false;
  int epoch = 0;
  bool get ready => mounted && widget.current() && !busy;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void clear() {
    epoch++;
    worker.cancel();
    image?.dispose();
    image = null;
    evidence.clear();
    matches = const [];
    path.clear();
    question.clear();
    title.clear();
    source.clear();
    rights.clear();
    selectedTable = null;
    selectedDoc = null;
    nameColumn = null;
    communityColumn = null;
    confirmWrite = false;
    busy = false;
    consent = false;
    notice = null;
    selectedImage = null;
    visualAnswer = null;
    visualPartial = null;
    capability = null;
    localOnly = false;
    visualConsent = false;
    model.clear();
    modelPin.clear();
    retained = null;
    saveAssetIndex = null;
    deleteAssetId = null;
    assetConsent = false;
    clearMapped();
  }

  @override
  void didUpdateWidget(covariant AttachmentPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.current()) clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) setState(clear);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clear();
    path.dispose();
    question.dispose();
    title.dispose();
    source.dispose();
    rights.dispose();
    model.dispose();
    modelPin.dispose();
    parentQuery.dispose();
    super.dispose();
  }

  Future<void> load({bool ocr = false}) async {
    if (!ready || !consent || path.text.trim().isEmpty) return;
    final e = ++epoch, selected = path.text.trim();
    bool current() => mounted && widget.current() && e == epoch;
    setState(() {
      busy = true;
      notice = null;
      matches = const [];
    });
    ui.Image? decoded;
    Uint8List? bytes;
    ui.Codec? codec;
    try {
      await widget.authorize();
      if (!current()) return;
      final r = await worker.previewAttachment(
        selected,
        current: current,
        ocr: ocr,
        profile: profile,
      );
      await widget.authorize();
      if (!current()) return;
      final digest = r['sha256'];
      if (digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        throw const FormatException('Digest');
      }
      if (r['jpeg'] is String) {
        bytes = base64Decode(r['jpeg'] as String);
        if (bytes.length > 1024 * 1024) {
          throw const FormatException('Image size');
        }
        codec = await ui.instantiateImageCodec(bytes);
        decoded = (await codec.getNextFrame()).image;
      }
      if (!current()) return;
      setState(() {
        final existing = evidence.indexWhere((v) => v['sha256'] == digest);
        if (existing >= 0) {
          if (ocr) {
            evidence[existing]['text'] = r['text'];
            evidence[existing]['warning'] = r['warning'];
          } else {
            notice = 'Este archivo ya está adjunto.';
          }
        } else {
          if (evidence.length >= 2) evidence.removeAt(0);
          final entry = Map<String, Object?>.from(r);
          entry['localPath'] = selected;
          entry['profile'] = profile;
          evidence.add(entry);
        }
        if (decoded != null) {
          image?.dispose();
          image = decoded;
          decoded = null;
        }
        consent = false;
        saveAssetIndex = null;
        deleteAssetId = null;
        assetConsent = false;
        selectedTable = null;
        selectedDoc = null;
        nameColumn = null;
        communityColumn = null;
        confirmWrite = false;
        selectedImage = null;
        visualConsent = false;
        visualAnswer = null;
        visualPartial = null;
        capability = null;
        clearMapped();
      });
    } catch (_) {
      if (current()) {
        setState(
          () => notice =
              'No se pudo procesar. Comprueba formato, límites y disponibilidad del motor local.',
        );
      }
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      decoded?.dispose();
      codec?.dispose();
      if (current()) setState(() => busy = false);
    }
  }

  Future<void> search() async {
    if (!ready) return;
    final e = ++epoch;
    setState(() => busy = true);
    try {
      await widget.authorize();
      if (!mounted || !widget.current() || e != epoch) return;
      final terms = LibraryText.terms(question.text).toSet().take(12).toSet();
      final found = <(int, String)>[];
      for (var i = 0; i < evidence.length; i++) {
        final entry = evidence[i],
            text = entry['selectedPage'] ?? entry['text'];
        void add(String label, String part) {
          final score = LibraryText.terms(
            part,
          ).toSet().intersection(terms).length;
          if (score > 0) found.add((score, 'Adjunto ${i + 1} · $label: $part'));
        }

        if (text is String && text.trim().isNotEmpty) {
          final sections = text.split(
            RegExp(r'\n\n(?=\[(?:Página|Sección|Texto) \d+\])'),
          );
          for (final section in sections) {
            final heading =
                RegExp(
                  r'^\[(?:Página|Sección|Texto) \d+\]',
                ).firstMatch(section)?.group(0) ??
                'OCR/texto';
            for (final part in LibraryText.chunks(section)) {
              add(heading, part);
            }
          }
        }
        if (entry['rows'] is List && entry['columns'] is List) {
          final columns = entry['columns'] as List,
              rows = entry['rows'] as List;
          for (var j = 0; j < rows.length; j++) {
            final cells = rows[j] as List;
            add(
              'fila ${j + 2} de vista previa',
              [
                for (var k = 0; k < cells.length; k++)
                  '${columns[k]}: ${cells[k]}',
              ].join(' · '),
            );
          }
        }
      }
      found.sort((a, b) => b.$1.compareTo(a.$1));
      setState(() => matches = found.take(5).map((v) => v.$2).toList());
    } catch (_) {
      if (mounted && e == epoch) {
        setState(() {
          matches = const [];
          notice = 'Consulta no disponible o permiso revocado.';
        });
      }
    } finally {
      if (mounted && e == epoch) setState(() => busy = false);
    }
  }

  Future<void> selectPdfPart(int index, int page, int raster) async {
    if (!ready) return;
    final source = evidence[index], e = ++epoch;
    bool active() => mounted && widget.current() && e == epoch;
    setState(() {
      busy = true;
      notice = null;
      resetVisual();
      selectedImage = null;
    });
    try {
      await widget.authorize();
      if (!active()) return;
      final stored = source['assetId'];
      final r = stored is String && hasVault
          ? await widget.privateAuth!.selectPrivatePdf(
              widget.privateOrg!,
              stored,
              page,
              raster,
              expected: widget.privateSession!,
              worker: worker,
              active: active,
            )
          : await worker.selectPdf(
              source['localPath'] as String,
              page,
              raster,
              source['sha256'] as String,
              current: active,
              profile: source['profile'] as String,
            );
      await widget.authorize();
      if (!active()) return;
      setState(() {
        if (raster == 0) {
          source['selectedPage'] = r['text'];
          source['selectedPageNumber'] = page;
          notice =
              'Página $page extraída; ${r['ocr'] == true ? 'OCR local, revisa el texto.' : 'texto del PDF.'}';
        } else {
          source['jpeg'] = r['jpeg'];
          source['selectedRaster'] = 'Página $page · imagen $raster';
          notice =
              'Fotografía seleccionada. Pulsa seleccionar imagen para consulta visual.';
        }
      });
    } catch (_) {
      if (active()) {
        setState(
          () => notice =
              'No se pudo extraer la página o imagen; archivo modificado, no compatible o sin permiso.',
        );
      }
    } finally {
      if (active()) setState(() => busy = false);
    }
  }

  Future<void> vault(String action, {PrivateAssetSummary? item}) async {
    if (!ready || !hasVault) return;
    if ((action == 'save' || action == 'delete') && !assetConsent) return;
    final token = ++epoch;
    bool active() => mounted && widget.current() && epoch == token;
    final entry = action == 'save' && saveAssetIndex != null
        ? evidence[saveAssetIndex!]
        : null;
    final selectedDelete = deleteAssetId;
    setState(() {
      busy = true;
      notice = null;
      assetConsent = false;
      saveAssetIndex = null;
      deleteAssetId = null;
    });
    try {
      await widget.authorize();
      if (!active()) return;
      final auth = widget.privateAuth!,
          session = widget.privateSession!,
          org = widget.privateOrg!;
      if (action == 'save') {
        if (entry == null ||
            entry['localPath'] is! String ||
            entry['sha256'] is! String) {
          throw const AuthDenied();
        }
        final saved = await auth.retainVerifiedAttachment(
          org,
          entry['localPath'] as String,
          entry['sha256'] as String,
          expected: session,
          consent: true,
          worker: worker,
          active: active,
        );
        if (active()) {
          setState(() {
            entry['assetId'] = saved.id;
            notice =
                'Archivo conservado en el almacén cifrado local (o duplicado verificado).';
          });
        }
      } else if (action == 'open' && item != null) {
        final result = await auth.previewPrivateAsset(
          org,
          item.id,
          expected: session,
          worker: worker,
          active: active,
        );
        if (!active() || result['sha256'] != item.digest) {
          throw const AuthDenied();
        }
        setState(() {
          final copy = Map<String, Object?>.from(result);
          copy['assetId'] = item.id;
          copy['profile'] = 'light';
          final at = evidence.indexWhere((e) => e['sha256'] == item.digest);
          if (at >= 0) {
            evidence[at] = copy;
          } else {
            if (evidence.length >= 2) evidence.removeAt(0);
            evidence.add(copy);
          }
          selectedDoc = null;
          selectedTable = null;
          selectedImage = null;
          resetVisual();
          clearMapped();
          image?.dispose();
          image = null;
          matches = const [];
          notice = 'Adjunto privado abierto para esta sesión.';
        });
      } else if (action == 'delete' && selectedDelete != null) {
        await auth.deletePrivateAsset(
          org,
          selectedDelete,
          expected: session,
          consent: true,
        );
        if (active()) {
          setState(() {
            evidence.removeWhere((e) => e['assetId'] == selectedDelete);
            selectedDoc = null;
            selectedTable = null;
            selectedImage = null;
            resetVisual();
            clearMapped();
            matches = const [];
            image?.dispose();
            image = null;
            notice =
                'Archivo eliminado del almacén actual. Las copias de seguridad anteriores pueden conservarlo.';
          });
        }
      } else if (action != 'list') {
        throw const AuthDenied();
      }
      final rows = await auth.privateAssets(org, expected: session);
      if (active()) {
        setState(() => retained = rows.where((r) => r.cropId == null).toList());
      }
    } catch (_) {
      if (active()) {
        setState(
          () => notice =
              'Operación privada denegada: comprueba permisos, límite, integridad o vínculos.',
        );
      }
    } finally {
      if (active()) setState(() => busy = false);
    }
  }

  Future<void> chooseImage(int index) async {
    if (!ready) return;
    final e = ++epoch;
    setState(() {
      busy = true;
      selectedImage = null;
      resetVisual();
    });
    Uint8List? raw;
    ui.Codec? codec;
    ui.Image? decoded;
    try {
      await widget.authorize();
      if (!mounted || !widget.current() || e != epoch) return;
      raw = base64Decode(evidence[index]['jpeg'] as String);
      codec = await ui.instantiateImageCodec(raw);
      decoded = (await codec.getNextFrame()).image;
      await widget.authorize();
      if (!mounted || !widget.current() || e != epoch) return;
      setState(() {
        image?.dispose();
        image = decoded;
        decoded = null;
        selectedImage = index;
      });
    } catch (_) {
      if (mounted && widget.current() && e == epoch) {
        setState(() => notice = 'Vista previa no disponible.');
      }
    } finally {
      raw?.fillRange(0, raw.length, 0);
      codec?.dispose();
      decoded?.dispose();
      if (mounted && e == epoch) setState(() => busy = false);
    }
  }

  void resetVisual() {
    visualConsent = false;
    visualAnswer = null;
    visualPartial = null;
    capability = null;
  }

  Future<void> visual({required bool probe}) async {
    if (!ready ||
        !localOnly ||
        profile == 'light' ||
        (!probe &&
            (!visualConsent ||
                selectedImage == null ||
                question.text.trim().isEmpty))) {
      return;
    }
    final e = ++epoch;
    bool current() => mounted && widget.current() && e == epoch;
    final request = <String, Object?>{
      'model': model.text.trim(),
      'digest': modelPin.text.trim(),
      'profile': profile,
      'local_only': true,
    };
    final selected = selectedImage;
    setState(() {
      busy = true;
      visualConsent = false;
      visualAnswer = null;
      visualPartial = null;
      notice = null;
      capability = null;
    });
    Uint8List? bytes;
    try {
      await widget.authorize();
      if (!current()) return;
      if (probe) {
        final result = await worker.visualProbe(request, current: current);
        await widget.authorize();
        if (current() && result['status'] == 'visual_available') {
          setState(
            () => capability =
                'Modelo visual disponible: ${result['model']} · ${(result['model_bytes'] as num) / 1000000000} GB de archivo; RAM no certificada.',
          );
        }
      } else {
        final jpeg = evidence[selected!]['jpeg'];
        if (jpeg is! String) throw const FormatException('Image');
        bytes = base64Decode(jpeg);
        final pin = (await Sha256().hash(
          bytes,
        )).bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
        if (!current()) return;
        request.addAll({
          'question': question.text.trim(),
          'jpeg': jpeg,
          'image_sha256': pin,
          'consent': true,
        });
        final result = await worker.visualChat(
          request,
          current: current,
          progress: (text) async {
            await widget.authorize();
            if (!current()) throw StateError('Revoked');
            setState(() => visualPartial = text);
          },
        );
        await widget.authorize();
        if (!current() ||
            result['image_sha256'] != pin ||
            result['model'] != request['model'] ||
            result['text'] is! String) {
          throw const FormatException('Result');
        }
        setState(() {
          visualAnswer = result['text'] as String;
          visualPartial = null;
        });
      }
    } catch (_) {
      if (current()) {
        setState(() {
          resetVisual();
          notice =
              'Motor visual no disponible, permiso revocado o respuesta incompleta. Puedes usar OCR y consultas documentales.';
        });
      }
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      request.clear();
      if (current()) setState(() => busy = false);
    }
  }

  Future<void> findParents() async {
    if (!ready ||
        importKind == null ||
        importKind == 'input' ||
        widget.importParents == null) {
      return;
    }
    final e = ++epoch, kind = importKind!;
    setState(() {
      busy = true;
      parent = null;
      parents = const [];
      confirmWrite = false;
    });
    try {
      await widget.authorize();
      final rows = await widget.importParents!(kind, parentQuery.text.trim());
      if (mounted && widget.current() && e == epoch) {
        setState(() => parents = rows);
      }
    } catch (_) {
      if (mounted && widget.current() && e == epoch) {
        setState(() => notice = 'No se pudieron obtener recursos autorizados.');
      }
    } finally {
      if (mounted && e == epoch) setState(() => busy = false);
    }
  }

  Future<void> saveMapped() async {
    if (!ready ||
        !mappedReady ||
        !confirmWrite ||
        widget.importMapped == null) {
      return;
    }
    final e = ++epoch;
    bool active() => mounted && widget.current() && e == epoch;
    final row = evidence[mappedTable!],
        kind = importKind!,
        selectedParent = parent,
        columns = List<int?>.of(mapping);
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await widget.authorize();
      if (!active()) return;
      final rows = row['rows'] as List;
      if (rows.length != row['row_count'] || rows.isEmpty || rows.length > 20) {
        throw const FormatException('Incomplete preview');
      }
      final mapped = rows
          .map((r) => [for (final c in columns) (r as List)[c!] as String])
          .toList(growable: false);
      final count = await widget.importMapped!(
        kind,
        selectedParent,
        mapped,
        active,
      );
      if (active()) {
        setState(() => notice = '$count registros creados en una transacción.');
      }
    } catch (_) {
      if (active()) {
        setState(
          () => notice =
              'Importación rechazada: revisa permisos, fechas, cantidades y duplicados. No se aplicó un lote parcial.',
        );
      }
    } finally {
      if (active()) {
        setState(() {
          busy = false;
          clearMapped();
        });
      }
    }
  }

  Future<void> save({required bool table}) async {
    if (!ready || !confirmWrite) return;
    final e = ++epoch;
    bool active() => mounted && widget.current() && e == epoch;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await widget.authorize();
      if (!active()) return;
      if (table) {
        final row = evidence[selectedTable!];
        final rows = row['rows'] as List;
        final a = nameColumn!, b = communityColumn!;
        if (a == b ||
            rows.length != row['row_count'] ||
            rows.isEmpty ||
            rows.length > 20) {
          throw const FormatException('Mapping');
        }
        final count = await widget.importProducers!(
          rows
              .map((r) {
                final cells = r as List;
                return (cells[a] as String, cells[b] as String);
              })
              .toList(growable: false),
          active,
        );
        if (active()) {
          setState(
            () => notice =
                '$count productores registrados en una sola transacción.',
          );
        }
      } else {
        final row = evidence[selectedDoc!];
        if (source.text.trim().isEmpty) throw const FormatException('Source');
        final page = row['selectedPageNumber'];
        final provenance =
            '${source.text.trim()} · SHA-256 del archivo: ${row['sha256']}${page == null ? '' : ' · página $page'}';
        if (provenance.length > 500) throw const FormatException('Source');
        await widget.indexDocument!(
          title.text,
          provenance,
          rights.text,
          (row['selectedPage'] ?? row['text']) as String,
          active,
        );
        if (active()) {
          setState(
            () => notice = 'Texto autorizado indexado en la biblioteca.',
          );
        }
      }
    } catch (_) {
      if (active()) {
        setState(
          () => notice =
              'No se pudo guardar. Verifica permiso, datos y duplicados.',
        );
      }
    } finally {
      if (active()) {
        setState(() {
          busy = false;
          confirmWrite = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current() || !desktopWorkerSupported) {
      return const SizedBox.shrink();
    }
    return ExpansionTile(
      title: const Text('Adjuntar archivos · procesamiento local'),
      children: [
        const Text(
          'Máximo dos adjuntos temporales. Ligero: 2 MiB. Equilibrado: imágenes 6 MiB, PDF 4 MiB. Avanzado: imágenes 10 MiB, PDF 8 MiB. OCR, SVG y tablas conservan 2 MiB. No se envían ni guardan automáticamente. El escáner agrícola es independiente.',
        ),
        DropdownButtonFormField<String>(
          initialValue: profile,
          decoration: const InputDecoration(
            labelText: 'Presupuesto local de archivos y motor visual',
          ),
          items: const [
            DropdownMenuItem(
              value: 'light',
              child: Text('Ligero · OCR/documentos'),
            ),
            DropdownMenuItem(
              value: 'balanced',
              child: Text('Equilibrado · visual 3B opcional'),
            ),
            DropdownMenuItem(
              value: 'advanced',
              child: Text('Avanzado · visual hasta 7B opcional'),
            ),
          ],
          onChanged: ready
              ? (v) => setState(() {
                  profile = v ?? 'light';
                  resetVisual();
                })
              : null,
        ),
        LocalFileBrowser(
          extensions: const {
            'jpg',
            'jpeg',
            'png',
            'webp',
            'bmp',
            'tif',
            'tiff',
            'gif',
            'svg',
            'heic',
            'heif',
            'pdf',
            'docx',
            'txt',
            'csv',
            'xlsx',
            'json',
          },
          current: widget.current,
          enabled: ready,
          selected: (v) => setState(() => path.text = v),
        ),
        TextField(
          controller: path,
          enabled: ready,
          maxLength: 1024,
          decoration: const InputDecoration(labelText: 'Archivo local'),
        ),
        CheckboxListTile(
          value: consent,
          onChanged: ready ? (v) => setState(() => consent = v == true) : null,
          title: const Text('Autorizo procesar este archivo localmente'),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: ready && consent ? () => load() : null,
              child: const Text('Adjuntar y revisar'),
            ),
            OutlinedButton(
              onPressed: ready && consent ? () => load(ocr: true) : null,
              child: const Text('OCR de imagen'),
            ),
          ],
        ),
        if (hasVault) ...[
          const AgroSectionHeader(
            eyebrow: 'PERSISTENCIA PRIVADA',
            title: 'Archivos cifrados',
            description:
                'Retención explícita, local y sin sincronización. Máximo 2 MiB por archivo y 8 MiB por base de datos.',
          ),
          OutlinedButton(
            onPressed: ready ? () => vault('list') : null,
            child: const Text('Consultar mis archivos'),
          ),
          if (retained?.isEmpty == true)
            const Text('Sin archivos privados conservados.'),
          for (final item in retained ?? const <PrivateAssetSummary>[])
            ListTile(
              title: Text('${item.format.toUpperCase()} · ${item.createdAt}'),
              subtitle: Text('${item.size} bytes'),
              onTap: ready ? () => vault('open', item: item) : null,
              trailing: IconButton(
                tooltip: 'Preparar eliminación',
                onPressed: ready
                    ? () => setState(() {
                        deleteAssetId = item.id;
                        saveAssetIndex = null;
                        assetConsent = false;
                      })
                    : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (saveAssetIndex != null || deleteAssetId != null) ...[
            CheckboxListTile(
              value: assetConsent,
              onChanged: ready
                  ? (v) => setState(() => assetConsent = v == true)
                  : null,
              title: Text(
                saveAssetIndex != null
                    ? 'Autorizo conservar los bytes originales en el almacén cifrado local'
                    : 'Confirmo eliminar el archivo del almacén actual; respaldos anteriores no se modifican',
              ),
            ),
            FilledButton(
              onPressed: ready && assetConsent
                  ? () => vault(saveAssetIndex != null ? 'save' : 'delete')
                  : null,
              child: const Text('Confirmar operación privada'),
            ),
            TextButton(
              onPressed: ready
                  ? () => setState(() {
                      saveAssetIndex = null;
                      deleteAssetId = null;
                      assetConsent = false;
                    })
                  : null,
              child: const Text('Cancelar'),
            ),
          ],
        ],
        if (busy) const LinearProgressIndicator(),
        if (image != null)
          Semantics(
            image: true,
            label: 'Última vista previa saneada',
            child: RawImage(image: image, height: 200, fit: BoxFit.contain),
          ),
        for (var i = 0; i < evidence.length; i++) ...[
          ListTile(
            title: Text('Adjunto ${i + 1} · ${evidence[i]['format']}'),
            subtitle: Text('SHA-256: ${evidence[i]['sha256']}'),
            trailing: IconButton(
              tooltip: 'Retirar adjunto',
              onPressed: ready
                  ? () => setState(() {
                      evidence.removeAt(i);
                      saveAssetIndex = null;
                      deleteAssetId = null;
                      assetConsent = false;
                      image?.dispose();
                      image = null;
                      matches = const [];
                      selectedDoc = null;
                      selectedTable = null;
                      confirmWrite = false;
                      selectedImage = null;
                      resetVisual();
                      clearMapped();
                    })
                  : null,
              icon: const Icon(Icons.close),
            ),
          ),
          if (hasVault &&
              evidence[i]['localPath'] is String &&
              evidence[i]['assetId'] == null &&
              evidence[i]['size'] is int &&
              (evidence[i]['size'] as int) <= 2 * 1024 * 1024)
            TextButton(
              onPressed: ready
                  ? () => setState(() {
                      saveAssetIndex = i;
                      deleteAssetId = null;
                      assetConsent = false;
                    })
                  : null,
              child: const Text('Preparar retención cifrada'),
            ),
          if (evidence[i]['assetId'] != null)
            const Text('Archivo privado conservado localmente'),
          if (evidence[i]['jpeg'] is String)
            TextButton(
              onPressed: ready ? () => chooseImage(i) : null,
              child: Text(
                selectedImage == i
                    ? 'Imagen seleccionada para consulta visual'
                    : 'Seleccionar esta imagen para consulta visual',
              ),
            ),
          if (evidence[i]['frames'] != null)
            Text(
              'Vista previa del primer fotograma de ${evidence[i]['frames']}. No es diagnóstico.',
            ),
          if (evidence[i]['warning'] != null) Text('${evidence[i]['warning']}'),
          if (evidence[i]['unread_pages'] != null)
            Text('Páginas sin texto completo: ${evidence[i]['unread_pages']}'),
          if (evidence[i]['text'] is String) ...[
            SelectableText(evidence[i]['text'] as String),
            if (widget.indexDocument != null &&
                (evidence[i]['text'] as String).trim().isNotEmpty)
              TextButton(
                onPressed: ready
                    ? () => setState(() {
                        clearMapped();
                        selectedDoc = i;
                        selectedTable = null;
                        confirmWrite = false;
                      })
                    : null,
                child: const Text('Preparar indexación en biblioteca'),
              ),
          ],
          if (evidence[i]['pages'] is int)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var p = 1; p <= (evidence[i]['pages'] as int); p++)
                  ActionChip(
                    label: Text('Página $p'),
                    onPressed: ready ? () => selectPdfPart(i, p, 0) : null,
                  ),
              ],
            ),
          if (evidence[i]['selectedPage'] is String) ...[
            const Text('Página seleccionada para recuperación'),
            SelectableText(evidence[i]['selectedPage'] as String),
            if (widget.indexDocument != null)
              TextButton(
                onPressed: ready
                    ? () => setState(() {
                        clearMapped();
                        selectedDoc = i;
                        selectedTable = null;
                        confirmWrite = false;
                      })
                    : null,
                child: const Text('Preparar indexación de página seleccionada'),
              ),
          ],
          if (evidence[i]['images'] is List)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final raw in evidence[i]['images'] as List)
                  ActionChip(
                    label: Text('Pág. ${raw['page']} · imagen ${raw['index']}'),
                    onPressed: ready
                        ? () => selectPdfPart(
                            i,
                            raw['page'] as int,
                            raw['index'] as int,
                          )
                        : null,
                  ),
              ],
            ),
          if (evidence[i]['selectedRaster'] is String)
            Text('Origen seleccionado: ${evidence[i]['selectedRaster']}'),
          if (evidence[i]['columns'] is List) ...[
            Text(
              '${evidence[i]['row_count']} filas · ${evidence[i]['duplicate_rows']} duplicadas. Vista previa; sin cambios automáticos.',
            ),
            if (widget.importProducers != null &&
                (evidence[i]['row_count'] as int) <= 20)
              TextButton(
                onPressed: ready
                    ? () => setState(() {
                        clearMapped();
                        selectedTable = i;
                        selectedDoc = null;
                        nameColumn = null;
                        communityColumn = null;
                        confirmWrite = false;
                      })
                    : null,
                child: const Text('Mapear como productores (hasta 20 filas)'),
              ),
            if (widget.importMapped != null &&
                widget.importKinds.isNotEmpty &&
                (evidence[i]['row_count'] as int) <= 20)
              TextButton(
                onPressed: ready
                    ? () => setState(() {
                        clearMapped();
                        selectedTable = null;
                        selectedDoc = null;
                        mappedTable = i;
                      })
                    : null,
                child: const Text('Mapear otro recurso agrícola'),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [
                  for (final c in evidence[i]['columns'] as List)
                    DataColumn(label: Text('$c')),
                ],
                rows: [
                  for (final row in evidence[i]['rows'] as List)
                    DataRow(
                      cells: [
                        for (final value in row as List)
                          DataCell(Text('$value')),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
        if (mappedTable != null) ...[
          const Text(
            'Selecciona un tipo y mapea todas las columnas. Un único recurso padre autorizado por lote; no se crean saldos ni se finalizan cultivos automáticamente.',
          ),
          DropdownButtonFormField<String>(
            initialValue: importKind,
            decoration: const InputDecoration(labelText: 'Recurso agrícola'),
            items: [
              for (final k in widget.importKinds)
                DropdownMenuItem(value: k, child: Text(kindLabels[k] ?? k)),
            ],
            onChanged: ready
                ? (v) => setState(() {
                    importKind = v;
                    mapping = List<int?>.filled(fields[v]?.length ?? 0, null);
                    parent = null;
                    parents = const [];
                    confirmWrite = false;
                  })
                : null,
          ),
          if (importKind != null && importKind != 'input') ...[
            TextField(
              controller: parentQuery,
              enabled: ready,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Buscar padre autorizado',
              ),
            ),
            OutlinedButton(
              onPressed: ready ? findParents : null,
              child: const Text('Consultar hasta 50 recursos'),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey((importKind, parents)),
              initialValue: parent,
              decoration: const InputDecoration(
                labelText: 'Seleccionar recurso padre',
              ),
              items: [
                for (final p in parents)
                  DropdownMenuItem(value: p.id, child: Text(p.label)),
              ],
              onChanged: ready
                  ? (v) => setState(() {
                      parent = v;
                      confirmWrite = false;
                    })
                  : null,
            ),
          ],
          if (importKind != null)
            for (var f = 0; f < mapping.length; f++)
              DropdownButtonFormField<int>(
                key: ValueKey((mappedTable, importKind, f)),
                initialValue: mapping[f],
                decoration: InputDecoration(labelText: fields[importKind]![f]),
                items: [
                  for (
                    var j = 0;
                    j < (evidence[mappedTable!]['columns'] as List).length;
                    j++
                  )
                    DropdownMenuItem(
                      value: j,
                      child: Text(
                        '${(evidence[mappedTable!]['columns'] as List)[j]}',
                      ),
                    ),
                ],
                onChanged: ready
                    ? (v) => setState(() {
                        mapping[f] = v;
                        confirmWrite = false;
                      })
                    : null,
              ),
          CheckboxListTile(
            value: confirmWrite,
            onChanged: ready && mappedReady
                ? (v) => setState(() => confirmWrite = v == true)
                : null,
            title: const Text(
              'Confirmo el mapeo, los datos y mis derechos de importación',
            ),
          ),
          FilledButton(
            onPressed: ready && mappedReady && confirmWrite ? saveMapped : null,
            child: const Text('Confirmar lote agrícola'),
          ),
        ],
        if (selectedDoc != null) ...[
          TextField(
            controller: title,
            enabled: ready,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Título'),
          ),
          TextField(
            controller: source,
            enabled: ready,
            maxLength: 400,
            decoration: const InputDecoration(labelText: 'Fuente'),
          ),
          TextField(
            controller: rights,
            enabled: ready,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Derechos y autorización',
            ),
          ),
        ],
        if (selectedTable != null) ...[
          for (final isName in [true, false])
            DropdownButtonFormField<int>(
              initialValue: isName ? nameColumn : communityColumn,
              decoration: InputDecoration(
                labelText: isName
                    ? 'Columna de nombre'
                    : 'Columna de comunidad',
              ),
              items: [
                for (
                  var j = 0;
                  j < (evidence[selectedTable!]['columns'] as List).length;
                  j++
                )
                  DropdownMenuItem(
                    value: j,
                    child: Text(
                      '${(evidence[selectedTable!]['columns'] as List)[j]}',
                    ),
                  ),
              ],
              onChanged: ready
                  ? (v) => setState(() {
                      if (isName) {
                        nameColumn = v;
                      } else {
                        communityColumn = v;
                      }
                      confirmWrite = false;
                    })
                  : null,
            ),
          const Text(
            'Se crearán únicamente productores nuevos. Si existe una fila duplicada o inválida se rechaza el lote completo. Los cambios usan las reglas de sincronización agrícola existentes.',
          ),
        ],
        if (selectedDoc != null || selectedTable != null) ...[
          CheckboxListTile(
            value: confirmWrite,
            onChanged: ready
                ? (v) => setState(() => confirmWrite = v == true)
                : null,
            title: const Text(
              'Confirmo los datos y mis derechos para conservarlos',
            ),
          ),
          FilledButton(
            onPressed:
                ready &&
                    confirmWrite &&
                    (selectedDoc != null ||
                        nameColumn != null &&
                            communityColumn != null &&
                            nameColumn != communityColumn)
                ? () => save(table: selectedTable != null)
                : null,
            child: Text(
              selectedTable != null
                  ? 'Confirmar importación transaccional'
                  : 'Guardar texto en biblioteca',
            ),
          ),
        ],
        if (evidence.isNotEmpty) ...[
          TextField(
            controller: question,
            enabled: ready,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Pregunta sobre adjuntos',
            ),
            onChanged: (_) => setState(() {
              resetVisual();
              matches = const [];
            }),
          ),
          OutlinedButton(
            onPressed: ready ? search : null,
            child: const Text('Consultar fragmentos locales'),
          ),
          for (final m in matches) SelectableText(m),
        ],
        if (profile != 'light' && selectedImage != null) ...[
          if (image != null)
            Semantics(
              image: true,
              label: 'Imagen seleccionada para motor visual',
              child: RawImage(image: image, height: 160, fit: BoxFit.contain),
            ),
          const Text(
            'Descripción visual generativa opcional. No es OCR ni diagnóstico. Solo una imagen saneada y la pregunta, sin registros agrícolas ni documentos adicionales. Daemon de confianza en loopback con nube deshabilitada y sin salida de red; la aplicación no puede certificar ese aislamiento.',
          ),
          TextField(
            controller: model,
            enabled: ready,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Modelo exacto (qwen2.5vl:3b o :7b según perfil)',
            ),
            onChanged: (_) => setState(resetVisual),
          ),
          TextField(
            controller: modelPin,
            enabled: ready,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: 'SHA-256 revisado del modelo',
            ),
            onChanged: (_) => setState(resetVisual),
          ),
          CheckboxListTile(
            value: localOnly,
            onChanged: ready
                ? (v) => setState(() {
                    localOnly = v == true;
                    resetVisual();
                  })
                : null,
            title: const Text(
              'Confirmo que el daemon es local, de confianza, sin nube y aislado de Internet',
            ),
          ),
          OutlinedButton(
            onPressed: ready && localOnly ? () => visual(probe: true) : null,
            child: const Text('Comprobar capacidad visual sin enviar imagen'),
          ),
          if (capability != null) Text(capability!),
          CheckboxListTile(
            value: visualConsent,
            onChanged: ready && localOnly
                ? (v) => setState(() => visualConsent = v == true)
                : null,
            title: const Text(
              'Autorizo enviar únicamente la imagen seleccionada y mi pregunta al daemon local',
            ),
          ),
          FilledButton(
            onPressed: ready && localOnly && visualConsent
                ? () => visual(probe: false)
                : null,
            child: const Text('Consultar modelo visual'),
          ),
          if (visualPartial != null) ...[
            const Text('Descripción provisional'),
            SelectableText(visualPartial!),
          ],
          if (visualAnswer != null) ...[
            const Text(
              'Descripción generativa no verificada · no se conserva automáticamente',
            ),
            SelectableText(visualAnswer!),
          ],
        ],
        if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        TextButton(
          onPressed: () => setState(clear),
          child: const Text(
            'Cancelar y eliminar adjuntos de esta sesión (no elimina registros ya confirmados)',
          ),
        ),
      ],
    );
  }
}
