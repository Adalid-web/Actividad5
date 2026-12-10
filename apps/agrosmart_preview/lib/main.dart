import 'dart:async';
import 'dart:typed_data' as typed;
import 'package:flutter/foundation.dart' as foundation;
import 'package:flutter/services.dart' as services;
import 'package:material_ui/material_ui.dart';
import 'auth/identity_database.dart';
import 'auth/local_auth.dart';
import 'auth/passwords.dart';
import 'auth/portable_archive.dart';
import 'auth/resource_access.dart';
import 'preview_page.dart';
import 'agriculture_panel.dart';
import 'build_capabilities.dart';
import 'intelligence/agricultural_intelligence_panel.dart';
import 'intelligence/library_panel.dart';
import 'intelligence/farm_insights_panel.dart';
import 'agricultural_services_panel.dart';
import 'intelligence/plant_scanner_panel.dart';
import 'auth/qa_recovery_store.dart' as qa;
import 'auth/credential_recovery_protocol.dart';
import 'auth/native_recovery_registry.dart';
import 'phase1/persistence_probe.dart' show ProbeFailure;
import 'ui/presentation_policy.dart';
import 'ui/device_profile.dart';
import 'ui/visible_snapshot.dart';
import 'ui/workspace_dashboard.dart';
import 'ui/agro_design.dart';
import 'ui/agro_navigation.dart';
import 'intelligence/agricultural_assistant.dart' show AssistantKind;

void main() => runApp(
  agricultureCandidateSource && !agricultureEnabled
      ? const MaterialApp(home: UnsupportedPlatformPage())
      : const AgroSmartApp(),
);

class AgroSmartApp extends StatelessWidget {
  const AgroSmartApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AgroSmart AI',
    debugShowCheckedModeBanner: false,
    theme: agroTheme(Brightness.light),
    darkTheme: agroTheme(Brightness.dark),
    highContrastTheme: agroTheme(Brightness.light, highContrast: true),
    highContrastDarkTheme: agroTheme(Brightness.dark, highContrast: true),
    home: supportedIdentityPlatform
        ? const AccountPage()
        : const UnsupportedPlatformPage(),
  );
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key})
    : _testDatabaseOpener = null,
      _testRecoveryStoreOpener = null;
  // Test-only fixture injection; the normal app never supplies an opener.
  const AccountPage.forTesting({
    super.key,
    required Future<IdentityDatabase> Function() openDatabase,
    Future<qa.QaRecoveryStore> Function()? openRecoveryStore,
  }) : _testDatabaseOpener = openDatabase,
       _testRecoveryStoreOpener = openRecoveryStore;
  final Future<IdentityDatabase> Function()? _testDatabaseOpener;
  final Future<qa.QaRecoveryStore> Function()? _testRecoveryStoreOpener;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> with WidgetsBindingObserver {
  LocalAuth? _auth;
  IdentityDatabase? _recoveryDb;
  final _recoveryCode = TextEditingController();
  String? _issuedCode;
  // 0: normal, 1: issue, 2: revoke, 3: reset.
  int _recoveryMode = 0;
  void _clearRecovery() {
    _issuedCode = null;
    _recoveryCode.clear();
    _recoveryMode = 0;
  }

  void _beginRecovery(int mode) {
    if (!credentialEnabled || _busy || _sessionPollPending || _auth == null) {
      return;
    }
    if ((mode == 3) != (_auth?.session == null)) return;
    setState(() {
      _clearRecovery();
      _password.clear();
      _newPassword.clear();
      _confirmation.clear();
      _clearManagement();
      _clearPortable(clearCipher: true);
      _message = null;
      _register = false;
      _legacyConsent = false;
      _recoveryMode = mode;
    });
  }

  Future<void> _runRecovery() async {
    final auth = _auth, db = _recoveryDb, mode = _recoveryMode;
    if (!credentialEnabled ||
        auth == null ||
        db == null ||
        _busy ||
        _sessionPollPending ||
        mode == 0) {
      return;
    }
    final observed = auth.session, epoch = auth.recoveryEpoch;
    if ((mode == 3) != (observed == null)) return;
    final password = _password.text,
        next = _newPassword.text,
        code = _recoveryCode.text.trim(),
        user = _user.text;
    if (mode == 3 &&
        (!LocalAuth.validLogin(user) ||
            !Passwords.valid(next) ||
            next != _confirmation.text ||
            code.length != 48)) {
      _notify('Comprueba usuario, código y confirmación de contraseña.');
      return;
    }
    if (mode != 3 && password.isEmpty) {
      _notify('Introduce la contraseña actual.');
      return;
    }
    setState(() {
      _busy = true;
      _issuedCode = null;
      _message = null;
      _password.clear();
      _newPassword.clear();
      _confirmation.clear();
      _recoveryCode.clear();
    });
    qa.QaRecoveryStore? androidRegistry;
    try {
      final native =
          nativeIdentityEnabled &&
          foundation.defaultTargetPlatform != foundation.TargetPlatform.android;
      final RecoveryRegistry registry;
      if (native) {
        registry = NativeRecoveryRegistry();
      } else {
        androidRegistry =
            await (widget._testRecoveryStoreOpener ??
                qa.QaRecoveryStore.open)();
        registry = androidRegistry;
      }
      if (!mounted ||
          auth.recoveryEpoch != epoch ||
          !identical(auth.session, observed)) {
        throw const AuthDenied();
      }
      final protocol = RecoveryAccountProtocol.forTesting(db, auth, registry);
      if (mode == 1) {
        final issue = await protocol.enroll(password);
        if (!mounted ||
            auth.recoveryEpoch != epoch ||
            !identical(auth.session, observed)) {
          return;
        }
        setState(() {
          _issuedCode = issue.code;
          _recoveryMode = 0;
        });
        _notify(
          'Código QA emitido. Guárdalo fuera de esta app; se muestra una sola vez.',
          error: false,
        );
      } else if (mode == 2) {
        await protocol.revoke(password);
        if (mounted) {
          _lock();
          _notify('Código QA revocado. Inicia sesión de nuevo.', error: false);
        }
      } else {
        await protocol.reset(user, code, next);
        if (mounted) {
          _lock();
          _notify(
            'Contraseña QA restablecida. Inicia sesión con la nueva.',
            error: false,
          );
        }
      }
    } on AuthDelayed {
      if (mounted) {
        _lock();
        _notify('Acceso temporalmente limitado.');
      }
    } catch (_) {
      if (mounted) {
        _lock();
        _notify('Operación QA denegada. No borres los datos ni las claves.');
      }
    } finally {
      androidRegistry?.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _recoveryPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(switch (_recoveryMode) {
        1 => 'Emitir código de recuperación QA',
        2 => 'Revocar código QA',
        _ => 'Restablecer contraseña QA',
      }, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const Text(
        'Solo cuentas ficticias. Almacenamiento protegido del dispositivo intacto; no recuperación de dispositivo completo.',
      ),
      if (_recoveryMode == 3) ...[
        _field(_user, 'Usuario', max: 40, username: true),
        _field(
          _recoveryCode,
          'Código de recuperación QA',
          max: 48,
          secret: true,
          recoverySecret: true,
        ),
        _field(
          _newPassword,
          'Nueva contraseña',
          max: 128,
          secret: true,
          newPassword: true,
        ),
        _field(
          _confirmation,
          'Confirmar nueva contraseña',
          max: 128,
          secret: true,
          newPassword: true,
        ),
      ] else
        _field(_password, 'Contraseña actual', max: 128, secret: true),
      FilledButton(
        onPressed: _busy ? null : _runRecovery,
        child: const Text('Confirmar operación QA'),
      ),
      TextButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                _clearRecovery();
                _password.clear();
                _newPassword.clear();
                _confirmation.clear();
              }),
        child: const Text('Cancelar'),
      ),
    ],
  );
  bool _opening = true, _busy = false, _register = false, _hidden = true;
  bool _legacyConsent = false;
  bool _changingPassword = false, _checkpointMode = false;
  String? _message;
  bool _error = false, _signedIn = false;
  List<LocalWorkspace> _spaces = [];
  WorkspaceAccess? _access;
  AuditFilter _auditFilter = AuditFilter.all;
  int? _auditBefore;
  void _clearAudit() {
    _auditFilter = AuditFilter.all;
    _auditBefore = null;
  }

  String? _selectedWorkspace, _resourceAfter;
  int _workspaceSection = 0, _intelligenceSection = 0;
  ResourceKind? _resourceKind;
  List<ResourceSummary> _resourceRows = const [];
  void _clearResources() {
    _resourceKind = null;
    _resourceAfter = null;
    _resourceRows = const [];
  }

  bool _manageOpen = false, _creatingMember = false;
  String? _memberAfter, _assignmentAfter;
  List<ManagedMember> _managedMembers = const [];
  ManagedMember? _managedMember;
  ManagedRole _managedRole = ManagedRole.viewer;
  ResourceKind? _assignmentScope;
  List<AssignmentState> _assignments = const [];
  final _memberUser = TextEditingController(),
      _memberName = TextEditingController(),
      _memberPassword = TextEditingController(),
      _memberConfirmation = TextEditingController(),
      _ownerPassword = TextEditingController();
  void _clearManagement() {
    _manageOpen = false;
    _creatingMember = false;
    _memberAfter = null;
    _assignmentAfter = null;
    _managedMembers = const [];
    _managedMember = null;
    _managedRole = ManagedRole.viewer;
    _assignmentScope = null;
    _assignments = const [];
    for (final c in [
      _memberUser,
      _memberName,
      _memberPassword,
      _memberConfirmation,
      _ownerPassword,
    ]) {
      c.clear();
    }
  }

  ResourceAssignmentRole? _assignmentRole(ManagedMember? member) {
    if (member == null || !member.active) return null;
    for (final role in ResourceAssignmentRole.values) {
      if (role.code == member.role) return role;
    }
    return null;
  }

  static const _plantPhotos = services.MethodChannel(
    'com.agrosmart/plant_photo_v1',
  );
  bool _photoPicking = false;
  String? _photoUser, _photoOrg;
  Timer? _photoExpiry;
  void _discardPhoto() {
    _photoExpiry?.cancel();
    _photoExpiry = null;
    _photoUser = null;
    _photoOrg = null;
    if (servicesEnabled) {
      unawaited(
        _plantPhotos.invokeMethod<void>('clear').catchError((Object _) {}),
      );
    }
  }

  Future<void> _pickPlantPhoto(String mode) async {
    final auth = _auth, org = _selectedWorkspace, session = _auth?.session;
    if (!servicesEnabled ||
        !const ['gallery', 'camera'].contains(mode) ||
        auth == null ||
        org == null ||
        session == null ||
        _busy ||
        _sessionPollPending ||
        _access?.permissions.contains('activity.create') != true) {
      return;
    }
    _discardPhoto();
    _photoPicking = true;
    setState(() => _busy = true);
    _lock();
    try {
      final selected = await _plantPhotos.invokeMethod<bool>(mode);
      if (!mounted || selected != true) {
        _discardPhoto();
        return;
      }
      _photoUser = session.userId;
      _photoOrg = org;
      _photoExpiry = Timer(const Duration(minutes: 2), () {
        if (mounted) setState(_discardPhoto);
      });
      _notify(
        'Imagen seleccionada. Inicia sesión con la misma cuenta y organización antes de abrirla.',
        error: false,
      );
    } catch (_) {
      _discardPhoto();
      if (mounted) _notify('No se pudo seleccionar la imagen.');
    } finally {
      _photoPicking = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<typed.Uint8List> _readPlantPhoto(String crop) async {
    final auth = _auth, org = _selectedWorkspace, session = _auth?.session;
    if (auth == null ||
        org == null ||
        session == null ||
        _photoUser != session.userId ||
        _photoOrg != org) {
      throw const AuthDenied();
    }
    await auth.authorizePlantCapture(org, crop);
    if (!mounted ||
        !identical(auth.session, session) ||
        _selectedWorkspace != org ||
        _photoUser != session.userId) {
      throw const AuthDenied();
    }
    typed.Uint8List? bytes;
    try {
      bytes = await _plantPhotos.invokeMethod<typed.Uint8List>('read');
      await auth.authorizePlantCapture(org, crop);
      if (!mounted ||
          !identical(auth.session, session) ||
          _selectedWorkspace != org ||
          _photoUser != session.userId ||
          bytes == null ||
          bytes.length > 2 * 1024 * 1024 ||
          bytes.isEmpty) {
        throw const AuthDenied();
      }
      return bytes;
    } catch (_) {
      if (bytes != null) bytes.fillRange(0, bytes.length, 0);
      rethrow;
    } finally {
      if (mounted) {
        setState(_discardPhoto);
      } else {
        _discardPhoto();
      }
    }
  }

  static const _documents = services.MethodChannel(
    'com.agrosmart/portable_documents_v1',
  );
  final _portablePassword = TextEditingController(),
      _archivePhrase = TextEditingController(),
      _archiveConfirm = TextEditingController();
  bool _portableForm = false, _portableReading = false;
  typed.Uint8List? _pendingArchive;
  Map<String, Object?>? _archiveView;
  String _archiveTable = 'producers';
  int _archivePage = 0;
  bool _portableAllowed(WorkspaceAccess? access) =>
      access?.canPortableArchive == true;
  void _clearPortable({bool clearCipher = false}) {
    _portableForm = false;
    _portableReading = false;
    _archiveView = null;
    _archivePage = 0;
    _archiveTable = 'producers';
    _portablePassword.clear();
    _archivePhrase.clear();
    _archiveConfirm.clear();
    if (clearCipher) _pendingArchive = null;
  }

  Future<void> _pickArchive() async {
    if (_busy ||
        _sessionPollPending ||
        _auth?.session == null ||
        !_portableAllowed(_access)) {
      return;
    }
    setState(() => _busy = true);
    _lock(); // Document picker must never keep an authenticated session alive.
    try {
      final bytes = await _documents.invokeMethod<typed.Uint8List>('pick');
      if (!mounted) return;
      if (bytes != null && PortableArchive.hasHeader(bytes)) {
        setState(() => _pendingArchive = bytes);
        _notify(
          'Archivo cifrado seleccionado. Inicia sesión y selecciona un espacio propio para abrirlo.',
          error: false,
        );
      } else {
        _notify('Selección cancelada o archivo no válido.');
      }
    } catch (_) {
      _notify('No se pudo leer el archivo cifrado.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runPortable() async {
    final auth = _auth, org = _selectedWorkspace;
    final observed = auth?.session;
    if (_busy ||
        _sessionPollPending ||
        auth == null ||
        org == null ||
        observed == null ||
        !_portableAllowed(_access)) {
      return;
    }
    final password = _portablePassword.text, phrase = _archivePhrase.text;
    final reading = _portableReading, bytes = _pendingArchive;
    if (password.isEmpty ||
        !PortableArchive.validPassphrase(phrase) ||
        (!reading && (phrase != _archiveConfirm.text || phrase == password))) {
      _notify(
        'Comprueba las contraseñas. La frase del archivo debe tener de 20 a 128 caracteres y ser independiente.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _portablePassword.clear();
      _archivePhrase.clear();
      _archiveConfirm.clear();
    });
    try {
      if (reading) {
        if (bytes == null) throw const AuthDenied();
        final data = await auth.inspectPortableArchive(
          org,
          password,
          phrase,
          bytes,
        );
        if (!mounted ||
            !identical(auth.session, observed) ||
            _selectedWorkspace != org) {
          return;
        }
        setState(() {
          _clearPortable(clearCipher: true);
          _archiveView = data;
        });
        _notify(
          'Archivo verificado. Consulta histórica; no se modificó la identidad ni la base activa.',
          error: false,
        );
      } else {
        final encrypted = await auth.createPortableArchive(
          org,
          password,
          phrase,
        );
        if (!mounted) return;
        _lock();
        final saved = await _documents.invokeMethod<bool>('save', encrypted);
        _notify(
          saved == true
              ? 'Archivo portátil cifrado guardado y verificado. Conserva su frase en un lugar seguro.'
              : 'Guardado cancelado. No se confirmó una copia externa.',
          error: saved != true,
        );
      }
    } catch (_) {
      if (!mounted) return;
      _lock();
      _notify(
        'No se pudo completar la operación. Verifica permisos, frase y archivo. Si el guardado falló, no confíes en el archivo parcial.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _beginPortable(bool reading) {
    if (_busy || _sessionPollPending || !_portableAllowed(_access)) return;
    setState(() {
      _clearPortable();
      _clearManagement();
      _portableForm = true;
      _portableReading = reading;
      _message = null;
    });
  }

  String _archiveLabel(String table) => switch (table) {
    'producers' => 'Productores',
    'plots' => 'Parcelas',
    'crop_batches' => 'Cultivos',
    'agricultural_activities' => 'Actividades',
    'agricultural_inputs' => 'Insumos',
    'activity_inputs' => 'Insumos utilizados',
    'inventory_movements' => 'Movimientos de inventario',
    'irrigation_plans' => 'Agenda de riegos',
    'plant_observations' => 'Observaciones',
    'plant_analyses' => 'Análisis de plantas',
    _ => 'Datos',
  };
  String _archiveField(String field) => switch (field) {
    'full_name' => 'Nombre',
    'name' => 'Nombre',
    'community' => 'Comunidad',
    'location' => 'Ubicación',
    'area_hectares' => 'Hectáreas',
    'crop_name' => 'Cultivo',
    'variety' => 'Variedad',
    'planting_date' => 'Siembra',
    'harvest_quantity_milli' => 'Cantidad cosechada (milésimas)',
    'harvest_unit' => 'Unidad de cosecha',
    'estimated_harvest_date' => 'Cosecha estimada',
    'status' => 'Estado',
    'activity_type' => 'Actividad',
    'description' => 'Descripción',
    'performed_at' => 'Fecha de operación',
    'category' => 'Categoría',
    'unit_of_measure' => 'Unidad',
    'quantity_milli' => 'Cantidad (milésimas)',
    'kind' => 'Tipo',
    'scheduled_at' => 'Programado',
    'note' => 'Nota',
    'observed_at' => 'Fecha de observación',
    'image_sha256' => 'Huella de foto',
    'model_sha256' => 'Huella del modelo',
    'label' => 'Hipótesis',
    'score' => 'Puntuación',
    'revision' => 'Revisión',
    'reason' => 'Motivo',
    'created_at' => 'Creación',
    'updated_at' => 'Actualización',
    'is_deleted' => 'Archivado',
    _ => '',
  };
  Widget _archiveSecret(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          maxLength: 128,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );
  Widget _portablePanel() {
    final view = _archiveView;
    final tables = view?['tables'] as Map<String, dynamic>?;
    final rows = tables?[_archiveTable] as List?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Text(
          'Respaldo agrícola portátil',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'Archivo cifrado de consulta histórica. Incluye registros agrícolas archivados, pero no cuentas, permisos, claves, teléfonos ni cola de sincronización. No sustituye la base activa.',
        ),
        if (!_portableForm) ...[
          TextButton(
            onPressed: _busy ? null : () => _beginPortable(false),
            child: const Text('Crear respaldo portátil'),
          ),
          TextButton(
            onPressed: _busy ? null : _pickArchive,
            child: const Text('Seleccionar archivo portátil'),
          ),
          if (_pendingArchive != null)
            TextButton(
              onPressed: _busy ? null : () => _beginPortable(true),
              child: const Text('Abrir archivo seleccionado'),
            ),
        ] else ...[
          _archiveSecret(_portablePassword, 'Contraseña actual'),
          _archiveSecret(
            _archivePhrase,
            'Frase del archivo (20 caracteres mínimo)',
          ),
          if (!_portableReading)
            _archiveSecret(_archiveConfirm, 'Confirmar frase del archivo'),
          FilledButton(
            onPressed: _busy ? null : _runPortable,
            child: Text(
              _portableReading ? 'Verificar y consultar' : 'Cifrar y guardar',
            ),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _clearPortable()),
            child: const Text('Cancelar respaldo'),
          ),
        ],
        if (view != null && tables != null && rows != null) ...[
          const Text(
            'Consulta histórica (solo lectura)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          Text('Origen: ${view['organization']}'),
          Text('Fecha: ${_eventTime(view['created'] as String)}'),
          Wrap(
            spacing: 4,
            children: [
              for (final key in portableColumns.keys.where(tables.containsKey))
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _archiveTable = key;
                          _archivePage = 0;
                        }),
                  child: Text(
                    '${_archiveLabel(key)} (${(tables[key] as List).length})',
                  ),
                ),
            ],
          ),
          for (final row in rows.skip(_archivePage * 20).take(20))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final field in (row as Map<String, dynamic>).entries)
                      if (_archiveField(field.key).isNotEmpty &&
                          field.value != null)
                        Text(
                          '${_archiveField(field.key)}: ${field.key == 'is_deleted' ? (field.value == 1 ? 'Sí' : 'No') : field.value}',
                        ),
                  ],
                ),
              ),
            ),
          if (_archivePage > 0)
            TextButton(
              onPressed: () => setState(() => _archivePage--),
              child: const Text('Página anterior'),
            ),
          if ((_archivePage + 1) * 20 < rows.length)
            TextButton(
              onPressed: () => setState(() => _archivePage++),
              child: const Text('Página siguiente'),
            ),
          TextButton(
            onPressed: () => setState(() => _clearPortable()),
            child: const Text('Cerrar consulta histórica'),
          ),
        ],
      ],
    );
  }

  Timer? _timer;
  FarmDeviceProfile _device = FarmDeviceProfile.fallback;
  FarmPerformanceProfile? _performance;
  final _sessionPollClock = Stopwatch()..start();
  Duration _lastSessionPoll = Duration.zero;
  bool _sessionPollPending = false;
  final _user = TextEditingController(),
      _name = TextEditingController(),
      _password = TextEditingController(),
      _confirmation = TextEditingController(),
      _workspace = TextEditingController(),
      _newPassword = TextEditingController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    services.HardwareKeyboard.instance.addHandler(_onKeyActivity);
    if (insightsEnabled) {
      unawaited(
        FarmDeviceProfile.read().then((value) {
          if (mounted) setState(() => _device = value);
        }),
      );
    }
    _open();
  }

  void _startSessionTimer() {
    _timer?.cancel();
    _lastSessionPoll = _sessionPollClock.elapsed;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_signedIn) return;
      if (_auth?.session == null) {
        _lock();
        return;
      }
      if (!_busy &&
          !_sessionPollPending &&
          _sessionPollClock.elapsed - _lastSessionPoll >=
              const Duration(seconds: 5)) {
        _lastSessionPoll = _sessionPollClock.elapsed;
        unawaited(_revalidateVisibleSession());
      }
    });
  }

  Future<void> _revalidateVisibleSession() async {
    final auth = _auth;
    if (auth == null || !_signedIn || _sessionPollPending) return;
    _sessionPollPending = true;
    final observed = auth.session;
    try {
      await auth.revalidateVisibleSession();
      if (!mounted || !identical(_auth, auth) || !_signedIn || _busy) return;
      if (auth.session == null) {
        _lock();
        _notify('Tu sesión ya no es válida. Inicia sesión nuevamente.');
        return;
      }
      if (!identical(observed, auth.session)) return;
      // Recheck visible organization and permission data; do not renew idle time.
      final selected = _selectedWorkspace;
      final kind = _resourceKind;
      final cursor = _resourceAfter;
      final spaces = await auth.workspaces();
      WorkspaceAccess? fresh;
      List<ResourceSummary> page = const [];
      var canKeepResources = false;
      if (selected != null && spaces.any((space) => space.id == selected)) {
        try {
          fresh = await auth.workspaceAccess(
            selected,
            auditBefore: _auditBefore,
            auditFilter: _auditFilter,
          );
          if (kind != null) {
            try {
              page = await auth.listResources(selected, kind, afterId: cursor);
              canKeepResources = true;
            } on AuthDenied {
              // Permission changed: never retain the previously visible page.
            }
          }
        } on AuthDenied {
          fresh = null;
        }
      }
      List<ManagedMember>? managed;
      ManagedMember? selectedMember;
      List<AssignmentState> assignmentPage = const [];
      var keepAssignments = false;
      final selectedId = _managedMember?.id;
      final scope = _assignmentScope;
      if (_manageOpen && fresh?.canManageMembers == true && selected != null) {
        try {
          managed = await auth.listManagedMembers(
            selected,
            afterId: _memberAfter,
          );
          for (final member in managed) {
            if (member.id == selectedId) selectedMember = member;
          }
          final role = _assignmentRole(selectedMember);
          if (role != null &&
              scope != null &&
              selectedMember != null &&
              selectedMember.role == _managedMember?.role) {
            try {
              assignmentPage = await auth.listAssignmentStates(
                selected,
                selectedMember.id,
                role,
                scope,
                afterId: _assignmentAfter,
              );
              keepAssignments = true;
            } on AuthDenied {
              /* Clear stale scope below. */
            }
          }
        } on AuthDenied {
          managed = null;
        }
      }
      if (!mounted ||
          !_signedIn ||
          _busy ||
          !identical(_auth, auth) ||
          !identical(auth.session, observed)) {
        return;
      }
      // Always query/revalidate first. Only avoid rebuilding an unchanged
      // presentation; never cache authorization or skip a required cleanup.
      if (fresh != null &&
          !_manageOpen &&
          fresh.events != null &&
          _portableAllowed(fresh) &&
          sameWorkspaces(_spaces, spaces) &&
          sameWorkspaceAccess(_access, fresh) &&
          ((kind == null && _resourceRows.isEmpty && _resourceAfter == null) ||
              (kind != null &&
                  canKeepResources &&
                  sameResources(_resourceRows, page)))) {
        return;
      }
      setState(() {
        _spaces = spaces;
        _access = fresh;
        if (fresh?.events == null) {
          _clearAudit();
        }
        if (!_portableAllowed(fresh)) {
          _clearPortable();
        }
        if (_manageOpen) {
          if (managed == null) {
            _clearManagement();
          } else {
            _managedMembers = managed;
            if (fresh?.canCreateMember != true && _creatingMember) {
              _creatingMember = false;
              for (final c in [
                _memberUser,
                _memberName,
                _memberPassword,
                _memberConfirmation,
                _ownerPassword,
              ]) {
                c.clear();
              }
            }
            if (selectedMember?.id != _managedMember?.id ||
                selectedMember?.role != _managedMember?.role ||
                selectedMember?.active != _managedMember?.active) {
              _ownerPassword.clear();
            }
            _managedMember = selectedMember;
            if (keepAssignments) {
              _assignments = assignmentPage;
            } else {
              _assignmentScope = null;
              _assignmentAfter = null;
              _assignments = const [];
            }
          }
        }
        if (fresh == null) {
          _selectedWorkspace = null;
        }
        if (fresh == null || !canKeepResources) {
          _clearResources();
        } else {
          _resourceRows = page;
        }
      });
    } catch (_) {
      if (mounted &&
          identical(_auth, auth) &&
          _signedIn &&
          (identical(observed, auth.session) || auth.session == null)) {
        _lock();
        _notify('No se pudo verificar el acceso. Inicia sesión nuevamente.');
      }
    } finally {
      _sessionPollPending = false;
    }
  }

  Future<void> _open() async {
    try {
      if (!foundation.kDebugMode &&
          (widget._testDatabaseOpener != null ||
              widget._testRecoveryStoreOpener != null)) {
        throw StateError('Test fixture unavailable outside debug');
      }
      final db = await (widget._testDatabaseOpener ?? openIdentityDatabase)();
      if (!mounted) {
        await db.close();
        return;
      }
      setState(() {
        _auth = LocalAuth(db);
        _recoveryDb = credentialEnabled ? db : null;
        _opening = false;
        _message = null;
      });
    } catch (error, stackTrace) {
      if (foundation.kDebugMode) {
        foundation.debugPrintStack(
          stackTrace: stackTrace,
          label:
              'AgroSmart protected storage startup failed (${error.runtimeType})',
          maxFrames: 16,
        );
      }
      if (mounted) {
        setState(() {
          _opening = false;
          _message = foundation.kDebugMode
              ? _startupFailureMessage(error)
              : 'No fue posible verificar el almacenamiento protegido. No borres los datos ni las claves.';
          _error = true;
        });
      }
    }
  }

  String _startupFailureMessage(Object error) {
    const message =
        'No fue posible verificar el almacenamiento protegido. No borres los datos ni las claves.';
    final diagnostic = error is ProbeFailure
        ? '${error.completed}/10 comprobaciones; ${error.detail}'
        : error.runtimeType.toString();
    return '$message\nDiagnóstico QA: $diagnostic';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final androidInactive =
        !foundation.kIsWeb &&
        foundation.defaultTargetPlatform == foundation.TargetPlatform.android &&
        state == AppLifecycleState.inactive;
    if (androidInactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _lock();
    }
  }

  void _recordActivity() {
    if (_signedIn && _auth?.recordUserActivity() != true) _lock();
  }

  bool _onKeyActivity(services.KeyEvent event) {
    if (event is services.KeyDownEvent) _recordActivity();
    return false;
  }

  void _lock() {
    _timer?.cancel();
    _timer = null;
    _auth?.logout();
    if (!_photoPicking) _discardPhoto();
    _password.clear();
    _confirmation.clear();
    _newPassword.clear();
    _hidden = true;
    _clearRecovery();
    _clearManagement();
    _clearAudit();
    _clearPortable(clearCipher: true);
    if (mounted) {
      setState(() {
        _signedIn = false;
        _spaces = [];
        _access = null;
        _selectedWorkspace = null;
        _workspaceSection = 0;
        _intelligenceSection = 0;
        _clearResources();
        _message = null;
        _register = false;
        _legacyConsent = false;
        _changingPassword = false;
        _checkpointMode = false;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    services.HardwareKeyboard.instance.removeHandler(_onKeyActivity);
    _timer?.cancel();
    _discardPhoto();
    for (final c in [
      _user,
      _name,
      _password,
      _confirmation,
      _workspace,
      _newPassword,
      _memberUser,
      _memberName,
      _memberPassword,
      _memberConfirmation,
      _ownerPassword,
      _portablePassword,
      _archivePhrase,
      _archiveConfirm,
    ]) {
      c.dispose();
    }
    _recoveryCode.dispose();
    _issuedCode = null;
    final auth = _auth;
    if (auth != null) unawaited(auth.close());
    super.dispose();
  }

  void _notify(String message, {bool error = true}) {
    if (mounted) {
      setState(() {
        _message = message;
        _error = error;
      });
    }
  }

  // Automatic post-registration checkpoints remain system-owned. A manual
  // request requires the current account password and closes its session.
  Future<void> _checkpoint({bool registered = false}) async {
    final auth = _auth;
    if (auth == null ||
        _busy ||
        _sessionPollPending ||
        (registered
            ? auth.session != null
            : (auth.session == null ||
                  !_checkpointMode ||
                  _password.text.isEmpty))) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (registered) {
        await auth.close();
      } else {
        final password = _password.text;
        _password.clear();
        await auth.closeForCheckpoint(password);
      }
      if (!mounted) return;
      _lock();
      setState(() {
        _opening = true;
        _auth = null;
        _recoveryDb = null;
      });
      await _open();
      if (mounted && _auth != null) {
        _notify(
          registered
              ? 'Cuenta local creada y punto de recuperación verificado. Inicia sesión.'
              : 'Punto de recuperación local verificado. Inicia sesión nuevamente. No protege contra desinstalación.',
          error: false,
        );
      }
    } on AuthDelayed {
      if (!mounted) return;
      _lock();
      _notify('Acceso temporalmente limitado. Inténtalo más tarde.');
    } catch (_) {
      if (!mounted) return;
      _lock();
      _notify(
        'No se pudo confirmar el punto de recuperación. No borres los datos ni las claves.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startCheckpoint() {
    if (_busy || _sessionPollPending || _auth?.session == null) return;
    _clearRecovery();
    _password.clear();
    setState(() {
      _clearManagement();
      _clearPortable();
      _checkpointMode = true;
      _hidden = true;
      _message = null;
    });
  }

  void _cancelCheckpoint() {
    _password.clear();
    setState(() {
      _checkpointMode = false;
      _hidden = true;
      _message = null;
    });
  }

  Future<void> _migrateLegacy() async {
    final auth = _auth;
    if (!legacyMigrationEnabled ||
        nativeIdentityEnabled ||
        auth == null ||
        _busy ||
        _sessionPollPending ||
        _register ||
        !_legacyConsent ||
        auth.session != null) {
      return;
    }
    final username = _user.text, password = _password.text;
    setState(() {
      _busy = true;
      _legacyConsent = false;
      _password.clear();
      _message = null;
    });
    try {
      await auth.migrateLegacyAccount(username, password, consent: true);
      if (mounted) {
        _notify(
          'Protección local establecida. Inicia sesión de nuevo.',
          error: false,
        );
      }
    } catch (_) {
      if (mounted) {
        _notify(
          'No se pudo migrar esta cuenta. Comprueba los datos; no borres claves ni archivos.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final auth = _auth;
    if (auth == null || _busy || _sessionPollPending) return;
    if (_register &&
        (!LocalAuth.validLogin(_user.text) ||
            _name.text.trim().isEmpty ||
            _workspace.text.trim().isEmpty ||
            !Passwords.valid(_password.text))) {
      _notify(
        'Completa los campos. Usuario de 3 a 40 caracteres (letras sin acento, números, punto, guion o guion bajo); contraseña de 15 a 128 caracteres.',
      );
      return;
    }
    if (_register && _password.text != _confirmation.text) {
      _notify('Las contraseñas no coinciden.');
      return;
    }
    final registering = _register;
    var registered = false;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (registering) {
        await auth.register(
          username: _user.text,
          displayName: _name.text,
          password: _password.text,
          workspace: _workspace.text,
        );
        registered = true;
        if (!mounted) return;
        setState(() {
          _register = false;
          _name.clear();
          _workspace.clear();
        });
        _notify(
          'Cuenta local creada. Inicia sesión para acceder a tu espacio.',
          error: false,
        );
      } else {
        await auth.login(_user.text, _password.text);
        if (_photoUser != null && auth.session?.userId != _photoUser) {
          _discardPhoto();
        }
        final spaces = await auth.workspaces();
        if (mounted && auth.session != null) {
          setState(() {
            _signedIn = true;
            _spaces = spaces;
            _access = null;
          });
          _startSessionTimer();
        }
      }
    } on AuthDelayed {
      if (!registering && mounted) _lock();
      _notify('Acceso temporalmente limitado. Inténtalo más tarde.');
    } catch (_) {
      if (!registering && mounted) _lock();
      _notify(
        registering
            ? 'No se pudo crear la cuenta con esos datos.'
            : 'No se pudo iniciar sesión con esos datos.',
      );
    } finally {
      if (mounted) {
        _password.clear();
        _confirmation.clear();
        setState(() => _busy = false);
      }
    }
    if (mounted && registered) await _checkpoint(registered: true);
  }

  void _startPasswordChange() {
    if (_busy || _sessionPollPending || _auth?.session == null) return;
    _password.clear();
    _newPassword.clear();
    _confirmation.clear();
    _clearRecovery();
    setState(() {
      _clearManagement();
      _clearPortable();
      _changingPassword = true;
      _hidden = true;
      _message = null;
    });
  }

  void _cancelPasswordChange() {
    _password.clear();
    _newPassword.clear();
    _confirmation.clear();
    setState(() {
      _changingPassword = false;
      _hidden = true;
      _message = null;
    });
  }

  Future<void> _changePassword() async {
    final auth = _auth;
    if (auth == null || _busy || _sessionPollPending || auth.session == null) {
      return;
    }
    if (!Passwords.valid(_newPassword.text) ||
        _newPassword.text != _confirmation.text ||
        _password.text == _newPassword.text ||
        _password.text.isEmpty) {
      _notify(
        'Introduce la contraseña actual y una nueva distinta de 15 a 128 caracteres. Confirma la nueva contraseña.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await auth.changePassword(_password.text, _newPassword.text);
      if (!mounted) return;
      _lock();
      _notify(
        'Contraseña actualizada. Inicia sesión con la nueva contraseña.',
        error: false,
      );
    } on AuthDelayed {
      if (!mounted) return;
      _lock();
      _notify('Acceso temporalmente limitado. Inténtalo más tarde.');
    } catch (_) {
      if (!mounted) return;
      _lock();
      _notify(
        'No se pudo confirmar el cambio. Verifica tus credenciales antes de volver a intentarlo.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _selectWorkspace(LocalWorkspace space) async {
    if (_photoOrg != null && _photoOrg != space.id) _discardPhoto();
    _recordActivity();
    final auth = _auth;
    if (auth == null || _busy || _sessionPollPending) return;
    setState(() {
      _busy = true;
      _message = null;
      _access = null;
      _selectedWorkspace = null;
      _workspaceSection = 0;
      _intelligenceSection = 0;
      _clearResources();
      _clearManagement();
      _clearPortable();
      _clearAudit();
    });
    try {
      final access = await auth.workspaceAccess(space.id);
      if (mounted && auth.session != null) {
        setState(() {
          _access = access;
          _selectedWorkspace = space.id;
        });
      }
    } catch (_) {
      if (mounted && auth.session == null) _lock();
      _notify('No tienes acceso a este espacio o tu sesión terminó.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadManagement({String? afterId}) async {
    final auth = _auth, org = _selectedWorkspace;
    if (auth == null || org == null || _busy || _sessionPollPending) return;
    final observed = auth.session;
    setState(() {
      _busy = true;
      _clearManagement();
      _message = null;
    });
    try {
      final rows = await auth.listManagedMembers(org, afterId: afterId);
      if (mounted &&
          _signedIn &&
          observed != null &&
          identical(auth.session, observed) &&
          _selectedWorkspace == org) {
        setState(() {
          _manageOpen = true;
          _managedMembers = rows;
          _memberAfter = afterId;
        });
      }
    } catch (_) {
      if (mounted && auth.session == null) _lock();
      _notify('No se pudo verificar la administración del espacio.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _loadAssignments(ResourceKind scope, {String? afterId}) async {
    final auth = _auth, org = _selectedWorkspace, member = _managedMember;
    final role = _assignmentRole(member);
    if (auth == null ||
        org == null ||
        member == null ||
        role == null ||
        _busy ||
        _sessionPollPending) {
      return;
    }
    final observed = auth.session;
    setState(() {
      _busy = true;
      _assignmentScope = null;
      _assignments = const [];
      _ownerPassword.clear();
    });
    try {
      final rows = await auth.listAssignmentStates(
        org,
        member.id,
        role,
        scope,
        afterId: afterId,
      );
      if (mounted &&
          _signedIn &&
          observed != null &&
          identical(auth.session, observed) &&
          _selectedWorkspace == org) {
        setState(() {
          _assignmentScope = scope;
          _assignmentAfter = afterId;
          _assignments = rows;
        });
      }
    } catch (_) {
      if (mounted && auth.session == null) _lock();
      _notify('No se pudo verificar el alcance de este miembro.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _runManagement(Future<void> Function() action) async {
    if (_busy ||
        _sessionPollPending ||
        !_signedIn ||
        _ownerPassword.text.isEmpty) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _ownerPassword.clear();
      _memberPassword.clear();
      _memberConfirmation.clear();
    });
    try {
      await action();
      if (!mounted) return;
      _lock();
      _notify('Operación registrada. Inicia sesión nuevamente.', error: false);
    } catch (_) {
      if (!mounted) return;
      _lock();
      _notify(
        'No se pudo confirmar la operación. Inicia sesión y verifica el estado.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  void _createMember() {
    final auth = _auth, org = _selectedWorkspace;
    if (auth == null || org == null) return;
    final username = _memberUser.text,
        name = _memberName.text,
        password = _memberPassword.text;
    final owner = _ownerPassword.text, role = _managedRole;
    if (password != _memberConfirmation.text || !Passwords.valid(password)) {
      _notify('Comprueba la nueva contraseña y su confirmación.');
      return;
    }
    unawaited(
      _runManagement(
        () => auth.createManagedMember(
          org: org,
          username: username,
          displayName: name,
          memberPassword: password,
          role: role,
          ownerPassword: owner,
        ),
      ),
    );
  }

  void _changeMember(ManagedRole? role) {
    final auth = _auth, org = _selectedWorkspace, member = _managedMember;
    if (auth == null || org == null || member == null) return;
    final password = _ownerPassword.text;
    unawaited(
      _runManagement(
        () => auth.changeManagedMember(
          org: org,
          memberId: member.id,
          role: role,
          password: password,
        ),
      ),
    );
  }

  void _changeAssignment(AssignmentState item) {
    final auth = _auth,
        org = _selectedWorkspace,
        member = _managedMember,
        scope = _assignmentScope;
    final role = _assignmentRole(member);
    if (auth == null ||
        org == null ||
        member == null ||
        scope == null ||
        role == null) {
      return;
    }
    final password = _ownerPassword.text;
    unawaited(
      _runManagement(
        () => auth.setResourceAssignment(
          organizationId: org,
          memberId: member.id,
          role: role,
          scope: scope,
          resourceId: item.id,
          grant: !item.assigned,
          password: password,
        ),
      ),
    );
  }

  Widget _managementSecret(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 128,
          decoration: InputDecoration(labelText: label),
        ),
      );
  Widget _managementRolePicker() => Wrap(
    spacing: 4,
    children: [
      for (final role in ManagedRole.values)
        TextButton(
          onPressed: _busy
              ? null
              : () {
                  if (_sessionPollPending) return;
                  setState(() {
                    _managedRole = role;
                    _ownerPassword.clear();
                  });
                },
          child: Text(
            '${_managedRole == role ? '✓ ' : ''}${_roleLabel(role.code)}',
          ),
        ),
    ],
  );
  Widget _managementPanel(WorkspaceAccess access) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        onPressed: _busy
            ? null
            : () {
                if (_sessionPollPending) return;
                if (_manageOpen) {
                  setState(_clearManagement);
                } else {
                  unawaited(_loadManagement());
                }
              },
        child: Text(
          _manageOpen ? 'Cerrar administración' : 'Administrar accesos',
        ),
      ),
      if (_manageOpen) ...[
        const Text(
          'Solo propietario. Cada cambio requiere tu contraseña y cierra la sesión.',
        ),
        if (access.canCreateMember)
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    if (_sessionPollPending) return;
                    setState(() {
                      _creatingMember = !_creatingMember;
                      _managedMember = null;
                      _assignmentScope = null;
                      _assignments = const [];
                      _managedRole = ManagedRole.viewer;
                      for (final c in [
                        _memberUser,
                        _memberName,
                        _memberPassword,
                        _memberConfirmation,
                        _ownerPassword,
                      ]) {
                        c.clear();
                      }
                    });
                  },
            child: Text(
              _creatingMember ? 'Cancelar alta' : 'Crear miembro local',
            ),
          ),
        if (_creatingMember) ...[
          const Text(
            'El nuevo miembro debe elegir y escribir su propia contraseña en este dispositivo. No se vincula una cuenta existente.',
          ),
          TextField(
            controller: _memberUser,
            enabled: !_busy,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Usuario nuevo'),
          ),
          TextField(
            controller: _memberName,
            enabled: !_busy,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Nombre del miembro'),
          ),
          _managementSecret(_memberPassword, 'Contraseña del nuevo miembro'),
          _managementSecret(
            _memberConfirmation,
            'Confirmar contraseña del miembro',
          ),
          _managementRolePicker(),
          _managementSecret(_ownerPassword, 'Tu contraseña de propietario'),
          FilledButton(
            onPressed: _busy ? null : _createMember,
            child: const Text('Confirmar alta local'),
          ),
        ] else ...[
          if (_managedMembers.isEmpty)
            const Text('No hay miembros administrables en esta página.'),
          for (final member in _managedMembers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(member.name),
              subtitle: Text(
                '${_roleLabel(member.role)} · ${member.active ? 'Activo' : 'Revocado'}',
              ),
              selected: _managedMember?.id == member.id,
              onTap: _busy
                  ? null
                  : () {
                      if (_sessionPollPending) return;
                      setState(() {
                        _managedMember = member;
                        _managedRole = ManagedRole.viewer;
                        _assignmentScope = null;
                        _assignmentAfter = null;
                        _assignments = const [];
                        _ownerPassword.clear();
                      });
                    },
            ),
          if (_memberAfter != null)
            TextButton(
              onPressed: _busy ? null : () => _loadManagement(),
              child: const Text('Primera página de miembros'),
            ),
          if (_managedMembers.length == 50)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _loadManagement(afterId: _managedMembers.last.id),
              child: const Text('Más miembros'),
            ),
          if (_managedMember != null) ...[
            Text(
              'Gestionar: ${_managedMember!.name}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'Cambiar rol o reactivar elimina todas las asignaciones anteriores.',
            ),
            _managementRolePicker(),
            _managementSecret(_ownerPassword, 'Tu contraseña de propietario'),
            if (_managedMember!.active || access.canCreateMember)
              FilledButton(
                onPressed: _busy ? null : () => _changeMember(_managedRole),
                child: Text(
                  _managedMember!.active
                      ? 'Confirmar cambio de rol'
                      : 'Confirmar reactivación',
                ),
              ),
            if (_managedMember!.active && access.canRevokeMember)
              TextButton(
                onPressed: _busy ? null : () => _changeMember(null),
                child: const Text('Revocar membresía'),
              ),
            if (_assignmentRole(_managedMember) != null) ...[
              const Text('Asignaciones individuales'),
              Wrap(
                children: [
                  for (final scope in [
                    ResourceKind.producer,
                    ResourceKind.plot,
                  ])
                    if (access.resourceKinds.contains(scope) &&
                        !(scope == ResourceKind.producer &&
                            _managedMember!.role == 'Worker'))
                      TextButton(
                        onPressed: _busy ? null : () => _loadAssignments(scope),
                        child: Text(_resourceLabel(scope)),
                      ),
                ],
              ),
              if (_assignmentScope != null) ...[
                if (_assignments.isEmpty)
                  const Text('No hay recursos en esta página.'),
                for (final item in _assignments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.label),
                    subtitle: Text(
                      item.assigned ? 'Asignado' : 'Sin asignación',
                    ),
                    trailing: TextButton(
                      onPressed: _busy ? null : () => _changeAssignment(item),
                      child: Text(item.assigned ? 'Retirar' : 'Conceder'),
                    ),
                  ),
                if (_assignmentAfter != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _loadAssignments(_assignmentScope!),
                    child: const Text('Primera página de asignaciones'),
                  ),
                if (_assignments.length == 50)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _loadAssignments(
                            _assignmentScope!,
                            afterId: _assignments.last.id,
                          ),
                    child: const Text('Más asignaciones'),
                  ),
              ],
            ],
          ],
        ],
      ],
    ],
  );
  String _resourceLabel(ResourceKind kind) => switch (kind) {
    ResourceKind.producer => 'Productores',
    ResourceKind.plot => 'Parcelas',
    ResourceKind.cropBatch => 'Cultivos',
    ResourceKind.activity => 'Actividades',
    ResourceKind.activityInput => 'Insumos utilizados',
    ResourceKind.input => 'Insumos',
    ResourceKind.inventoryMovement => 'Movimientos de inventario',
  };
  Future<void> _showResources(ResourceKind kind, {String? afterId}) async {
    final auth = _auth;
    final org = _selectedWorkspace;
    if (auth == null || org == null || _busy || _sessionPollPending) return;
    final observed = auth.session;
    setState(() {
      _busy = true;
      _message = null;
      _clearResources();
    });
    try {
      final page = await auth.listResources(org, kind, afterId: afterId);
      if (mounted &&
          _signedIn &&
          observed != null &&
          identical(auth.session, observed) &&
          _selectedWorkspace == org) {
        setState(() {
          _resourceKind = kind;
          _resourceAfter = afterId;
          _resourceRows = page;
        });
      }
    } catch (_) {
      if (mounted && auth.session == null) _lock();
      _notify('No tienes acceso a estos recursos o tu sesión terminó.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _resourcePanel(WorkspaceAccess access) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      const Text(
        'Recursos autorizados',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      Wrap(
        spacing: 4,
        children: [
          for (final kind in ResourceKind.values)
            if (access.resourceKinds.contains(kind))
              TextButton(
                onPressed: _busy ? null : () => _showResources(kind),
                child: Text(_resourceLabel(kind)),
              ),
        ],
      ),
      if (_resourceKind != null) ...[
        Text(
          _resourceLabel(_resourceKind!),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (_resourceRows.isEmpty)
          const Text('No hay recursos autorizados en esta página.'),
        for (final item in _resourceRows)
          ListTile(contentPadding: EdgeInsets.zero, title: Text(item.label)),
        if (_resourceAfter != null)
          TextButton(
            onPressed: _busy ? null : () => _showResources(_resourceKind!),
            child: const Text('Primera página'),
          ),
        if (_resourceRows.length == 50)
          TextButton(
            onPressed: _busy
                ? null
                : () => _showResources(
                    _resourceKind!,
                    afterId: _resourceRows.last.id,
                  ),
            child: const Text('Página siguiente'),
          ),
      ],
    ],
  );
  String _roleLabel(String code) => switch (code) {
    'Owner' => 'Propietario',
    'Administrator' => 'Administrador',
    'AgriculturalTechnician' => 'Técnico agrícola',
    'Worker' => 'Trabajador',
    'Viewer' => 'Lector',
    'Multiple' => 'Varios roles o sin rol',
    _ => 'Sin rol reconocido',
  };
  String _eventTime(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return 'Fecha no disponible';
    final time = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.day)}/${two(time.month)}/${time.year} ${two(time.hour)}:${two(time.minute)}:${two(time.second)} (hora local)';
  }

  String _eventLabel(String code) => switch (code) {
    'local.account.created' => 'Creación de cuenta local',
    'local.account.credential_verified' => 'Credencial de acceso verificada',
    'local.account.login_rejected' =>
      'Intento de acceso rechazado sobre cuenta',
    'local.portable.prepared' => 'Preparación de respaldo portátil',
    'local.portable.inspected' => 'Consulta de respaldo portátil',
    'local.account.password_changed' => 'Cambio de contraseña local',
    'local.account.password_recovered' =>
      'Restablecimiento de contraseña local',
    'local.account.recovery_code_issued' => 'Emisión de código de recuperación',
    'local.account.recovery_code_revoked' =>
      'Revocación de código de recuperación',
    'local.member.created' => 'Alta de miembro local',
    'local.member.role_changed' => 'Cambio de rol',
    'local.member.revoked' => 'Revocación de membresía',
    'local.member.reactivated' => 'Reactivación de membresía',
    'local.resource.assignment_granted' => 'Asignación de acceso a recurso',
    'local.resource.assignment_revoked' => 'Revocación de acceso a recurso',
    'local.resource.assignment_removed' => 'Retirada efectiva de asignación',
    'local.identity.checkpoint_requested' =>
      'Solicitud de punto de recuperación local',
    _ => 'Operación registrada',
  };
  String _auditFilterLabel(AuditFilter filter) => switch (filter) {
    AuditFilter.all => 'Todos',
    AuditFilter.account => 'Cuentas',
    AuditFilter.access => 'Accesos',
    AuditFilter.backup => 'Respaldos',
  };
  Future<void> _showAudit(AuditFilter filter, {int? before}) async {
    final auth = _auth, org = _selectedWorkspace;
    if (auth == null || org == null || _busy || _sessionPollPending) return;
    final observed = auth.session;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final access = await auth.workspaceAccess(
        org,
        auditBefore: before,
        auditFilter: filter,
      );
      if (mounted &&
          _signedIn &&
          observed != null &&
          identical(auth.session, observed) &&
          _selectedWorkspace == org) {
        setState(() {
          _access = access;
          if (access.events == null) {
            _clearAudit();
          } else {
            _auditFilter = filter;
            _auditBefore = before;
          }
        });
      }
    } catch (_) {
      if (mounted &&
          _signedIn &&
          (identical(auth.session, observed) || auth.session == null)) {
        _lock();
        _notify('No se pudo verificar la bitácora. Inicia sesión nuevamente.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _verifyAudit() async {
    final auth = _auth, org = _selectedWorkspace;
    if (auth == null || org == null || _busy || _sessionPollPending) return;
    final observed = auth.session;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await auth.verifyWorkspaceAudit(org);
      if (mounted &&
          _signedIn &&
          observed != null &&
          identical(auth.session, observed) &&
          _selectedWorkspace == org) {
        _notify(
          'Bitácora local íntegra en la comprobación. No certifica antigüedad ni recuperación.',
          error: false,
        );
      }
    } catch (_) {
      if (mounted &&
          _signedIn &&
          (identical(auth.session, observed) || auth.session == null)) {
        _lock();
        _notify(
          'No se pudo verificar la bitácora. Conserva los datos y los respaldos.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Widget _auditPanel(WorkspaceAccess access) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      const Text(
        'Bitácora de seguridad',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      const Text(
        'Orden de registro local, hasta 50 eventos por página. El sello histórico se generó al migrar.',
      ),
      Wrap(
        spacing: 4,
        children: [
          for (final filter in AuditFilter.values)
            TextButton(
              onPressed: _busy || _auditFilter == filter
                  ? null
                  : () => _showAudit(filter),
              child: Text(_auditFilterLabel(filter)),
            ),
        ],
      ),
      TextButton(
        onPressed: _busy ? null : _verifyAudit,
        child: const Text('Verificar integridad local'),
      ),
      if (access.events!.isEmpty)
        const Text('Sin eventos registrados en esta página.'),
      for (final event in access.events!)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_eventLabel(event.code)),
          subtitle: Text(
            [
              '#${event.sequence} · ${_eventTime(event.occurredAt)}${event.legacy ? " · Histórico" : ""}',
              if (event.associatedName != null)
                'Cuenta asociada: ${event.associatedName}',
              if (event.targetName != null)
                'Miembro afectado: ${event.targetName}',
              if (event.targetRole != null)
                'Rol: ${_roleLabel(event.targetRole!)}',
              if (event.targetScope != null)
                event.targetScope == 'plot'
                    ? 'Alcance: parcela'
                    : 'Alcance: productor',
            ].join('\n'),
          ),
        ),
      Wrap(
        spacing: 4,
        children: [
          if (_auditBefore != null)
            TextButton(
              onPressed: _busy ? null : () => _showAudit(_auditFilter),
              child: const Text('Más recientes'),
            ),
          if (access.auditHasOlder && access.events!.isNotEmpty)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _showAudit(
                      _auditFilter,
                      before: access.events!.last.sequence,
                    ),
              child: const Text('Más antiguos'),
            ),
        ],
      ),
    ],
  );
  Widget _farmQaPanel(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace;
    final observed = auth?.session;
    // Scoped roles may display the panel. The repository still checks
    // the actual permission and resource inside each transaction.
    if (!agricultureEnabled ||
        auth == null ||
        org == null ||
        observed == null ||
        access.roles.isEmpty ||
        access.resourceKinds.isEmpty &&
            !access.permissions.contains('producer.create') &&
            !access.permissions.contains('inventory.receive')) {
      return const SizedBox.shrink();
    }
    final permissions = access.permissions.toList()..sort();
    bool current() =>
        mounted &&
        identical(_auth, auth) &&
        _selectedWorkspace == org &&
        identical(auth.session, observed) &&
        _signedIn;
    return AgricultureQaPanel(
      key: ValueKey((
        observed,
        org,
        (access.roles.toList()..sort()).join('|'),
        permissions.join('|'),
        access.farmVisibilityStamp,
      )),
      auth: auth,
      org: org,
      access: access,
      enabled: !_busy && !_sessionPollPending,
      current: current,
      begin: () {
        if (!current() || _busy || _sessionPollPending) return false;
        setState(() => _busy = true);
        return true;
      },
      end: () {
        if (mounted) {
          if (auth.session == null) _lock();
          setState(() => _busy = false);
        }
      },
    );
  }

  Widget _plantScanner(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace, session = _auth?.session;
    if (!servicesEnabled ||
        auth == null ||
        org == null ||
        session == null ||
        !access.permissions.contains('activity.read')) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, session) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    return PlantScannerPanel(
      key: ValueKey((session, org, stamp)),
      auth: auth,
      org: org,
      access: access,
      current: current,
      available: _photoUser == session.userId && _photoOrg == org,
      enabled: !_busy && !_sessionPollPending,
      begin: () {
        if (!current() || _busy || _sessionPollPending) return false;
        setState(() => _busy = true);
        return true;
      },
      end: () {
        if (mounted) {
          if (auth.session == null) _lock();
          setState(() => _busy = false);
        }
      },
      pick: _pickPlantPhoto,
      read: _readPlantPhoto,
    );
  }

  Widget _servicesPanel(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace, observed = _auth?.session;
    if (!servicesEnabled ||
        auth == null ||
        org == null ||
        observed == null ||
        !access.permissions.contains('activity.read')) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, observed) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    return AgriculturalServicesPanel(
      key: ValueKey((observed, org, stamp)),
      auth: auth,
      org: org,
      access: access,
      enabled: !_busy && !_sessionPollPending,
      current: current,
      begin: () {
        if (!current() || _busy || _sessionPollPending) return false;
        setState(() => _busy = true);
        return true;
      },
      end: () {
        if (mounted) {
          if (auth.session == null) _lock();
          setState(() => _busy = false);
        }
      },
    );
  }

  Widget _insightsPanel(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace, observed = _auth?.session;
    if (!insightsEnabled || auth == null || org == null || observed == null) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, observed) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    return FarmInsightsPanel(
      key: ValueKey((observed, org, stamp)),
      auth: auth,
      org: org,
      access: access,
      current: current,
      enabled: !_busy && !_sessionPollPending,
      begin: () {
        if (!current() || _busy || _sessionPollPending) return false;
        setState(() => _busy = true);
        return true;
      },
      end: () {
        if (mounted) {
          if (auth.session == null) _lock();
          setState(() => _busy = false);
        }
      },
    );
  }

  Widget _libraryPanel(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace, observed = _auth?.session;
    if (!libraryEnabled || auth == null || org == null || observed == null) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, observed) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    return LibraryPanel(
      key: ValueKey((observed, org, stamp, 'library')),
      auth: auth,
      org: org,
      enabled: !_busy && !_sessionPollPending,
      current: current,
      begin: () {
        if (!current() || _busy || _sessionPollPending) return false;
        setState(() => _busy = true);
        return true;
      },
      end: () {
        if (mounted) {
          if (auth.session == null) _lock();
          setState(() => _busy = false);
        }
      },
    );
  }

  Widget _intelligencePanel(WorkspaceAccess access) {
    final auth = _auth, org = _selectedWorkspace, observed = _auth?.session;
    if (!assistantEnabled || auth == null || org == null || observed == null) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, observed) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    return AgriculturalIntelligencePanel(
      key: ValueKey((observed, org, stamp)),
      scope: org,
      current: current,
      libraryRevision: libraryEnabled ? () => auth.libraryRevision : null,
      privateAuth: modelRegistryEnabled && !_device.tv ? auth : null,
      privateSession: modelRegistryEnabled && !_device.tv ? observed : null,
      authorizeAttachment: libraryEnabled
          ? () async {
              if (!current()) throw const AuthDenied();
              await auth.authorizeAttachment(org, expected: observed);
              if (!current()) throw const AuthDenied();
            }
          : null,
      indexAttachment: libraryEnabled
          ? (title, source, rights, text, active) async {
              if (!current() || _busy || _sessionPollPending) {
                throw const AuthDenied();
              }
              setState(() => _busy = true);
              try {
                await auth.addLibraryDocument(
                  org,
                  title: title,
                  source: source,
                  rights: rights,
                  text: text,
                  consent: true,
                  expected: observed,
                  active: () => current() && active(),
                );
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            }
          : null,
      importProducers:
          libraryEnabled &&
              access.permissions.contains('producer.create') &&
              access.permissions.contains('producer.read')
          ? (rows, active) async {
              if (!current() || !active() || _busy || _sessionPollPending) {
                throw const AuthDenied();
              }
              setState(() => _busy = true);
              try {
                return await auth.importProducers(
                  org,
                  rows,
                  expected: observed,
                  confirmed: true,
                  active: () => current() && active(),
                );
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            }
          : null,
      importKinds: libraryEnabled
          ? {
              if (access.permissions.contains('plot.create') &&
                  access.permissions.contains('plot.read') &&
                  access.permissions.contains('producer.read'))
                'plot',
              if (access.permissions.contains('crop.create') &&
                  access.permissions.contains('crop.read') &&
                  access.permissions.contains('plot.read'))
                'crop',
              if (access.permissions.contains('activity.create') &&
                  access.permissions.contains('activity.read') &&
                  access.permissions.contains('crop.read')) ...{
                'activity',
                'harvest',
              },
              if (access.permissions.contains('inventory.receive') &&
                  access.permissions.contains('inventory.read'))
                'input',
            }
          : const {},
      importParents: libraryEnabled
          ? (kind, query) async {
              if (!current()) throw const AuthDenied();
              final resource = switch (kind) {
                'plot' => ResourceKind.producer,
                'crop' => ResourceKind.plot,
                'activity' || 'harvest' => ResourceKind.cropBatch,
                _ => throw const AuthDenied(),
              };
              final rows = await auth.browseFarm(org, resource, query: query);
              if (!current()) throw const AuthDenied();
              return rows;
            }
          : null,
      importMapped: libraryEnabled
          ? (kind, parent, rows, active) async {
              if (!current() || !active() || _busy || _sessionPollPending) {
                throw const AuthDenied();
              }
              setState(() => _busy = true);
              try {
                return await auth.importMappedFarm(
                  org,
                  kind,
                  parent,
                  rows,
                  expected: observed,
                  confirmed: true,
                  active: () => current() && active(),
                );
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            }
          : null,
      searchDocuments: libraryEnabled
          ? (question) async {
              if (!current()) throw const AuthDenied();
              final hits = await auth.searchLibrary(
                org,
                question,
                expected: observed,
              );
              if (!current()) throw const AuthDenied();
              return hits;
            }
          : null,
      streamRemote: conversationsEnabled && access.canPortableArchive
          ? (
              q,
              server,
              user,
              password,
              organization,
              localPassword,
              active,
              context,
              progress,
            ) async {
              if (!current() || !active() || _busy || _sessionPollPending) {
                throw const AuthDenied();
              }
              setState(() => _busy = true);
              try {
                return await auth.askGeneralConversation(
                  org,
                  question: q,
                  server: server,
                  onlineUser: user,
                  onlinePassword: password,
                  onlineOrganization: organization,
                  localPassword: localPassword,
                  consent: true,
                  current: () => current() && active(),
                  context: context,
                  progress: progress,
                );
              } finally {
                if (mounted) {
                  if (auth.session == null) _lock();
                  setState(() => _busy = false);
                }
              }
            }
          : null,
      loadConversations: conversationsEnabled
          ? () async {
              if (!current()) throw const AuthDenied();
              final rows = await auth.savedConversations(
                org,
                expected: observed,
              );
              if (!current()) throw const AuthDenied();
              return rows;
            }
          : null,
      saveTurn: conversationsEnabled
          ? (conversation, question, reply) async {
              if (!current()) throw const AuthDenied();
              await auth.saveGeneralTurn(
                org,
                conversation,
                question,
                reply,
                expected: observed,
              );
            }
          : null,
      deleteConversation: conversationsEnabled
          ? (id) async {
              if (!current()) throw const AuthDenied();
              await auth.deleteGeneralConversation(org, id, expected: observed);
            }
          : null,
      askRemote: insightsEnabled && access.canPortableArchive
          ? (
              q,
              server,
              user,
              password,
              organization,
              localPassword,
              active,
            ) async {
              if (!current() || !active() || _busy || _sessionPollPending) {
                throw const AuthDenied();
              }
              setState(() => _busy = true);
              try {
                return await auth.askGeneralAssistant(
                  org,
                  question: q,
                  server: server,
                  onlineUser: user,
                  onlinePassword: password,
                  onlineOrganization: organization,
                  localPassword: localPassword,
                  consent: true,
                  current: () => current() && active(),
                );
              } finally {
                if (mounted) {
                  if (auth.session == null) _lock();
                  setState(() => _busy = false);
                }
              }
            }
          : null,
      loadHistory: insightsEnabled
          ? () async {
              if (!current()) throw const AuthDenied();
              final rows = await auth.savedAssistantQueries(org);
              if (!current()) throw const AuthDenied();
              return rows;
            }
          : null,
      saveQuery: insightsEnabled
          ? (q) async {
              if (!current()) throw const AuthDenied();
              await auth.saveAssistantQuery(org, q);
            }
          : null,
      clearHistory: insightsEnabled
          ? () async {
              if (!current()) throw const AuthDenied();
              await auth.clearAssistantQueries(org);
            }
          : null,
      load: (kind) async {
        if (!current()) throw const AuthDenied();
        final projection = await auth.assistantProjection(org, kind);
        if (!current()) throw const AuthDenied();
        return projection;
      },
    );
  }

  Widget _legacyWorkspaceDetails(WorkspaceAccess access) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            access.name,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text('Tus roles: ${access.roles.map(_roleLabel).join(', ')}'),
          if (access.producerCount != null)
            Text('Productores registrados: ${access.producerCount}'),
          if (access.members != null) ...[
            const SizedBox(height: 16),
            const Text(
              'Miembros · hasta 100 asignaciones',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            for (final member in access.members!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(member.name),
                subtitle: Text(
                  '${_roleLabel(member.role)} · ${member.status == 'active' ? 'Activo' : 'Revocado'}',
                ),
              ),
          ],
          if (access.events != null) _auditPanel(access),
          const SizedBox(height: 12),
          _resourcePanel(access),
          if (access.canManageMembers) _managementPanel(access),
          if (_portableAllowed(access)) _portablePanel(),
          if (agricultureEnabled) _farmQaPanel(access),
          if (servicesEnabled) _servicesPanel(access),
          if (servicesEnabled) _plantScanner(access),
          if (assistantEnabled) _intelligencePanel(access),
          if (libraryEnabled) _libraryPanel(access),
          if (insightsEnabled) _insightsPanel(access),
          Text(
            agricultureEnabled
                ? 'La sincronización remota aún no está disponible.'
                : 'La edición agrícola y las invitaciones remotas aún no están disponibles.',
          ),
        ],
      ),
    ),
  );
  bool get _showWorkspaceNav =>
      modelRegistryEnabled &&
      !_device.tv &&
      _signedIn &&
      _auth?.session != null &&
      _access != null &&
      _selectedWorkspace != null &&
      !_checkpointMode &&
      !_changingPassword &&
      _recoveryMode == 0;
  void _chooseWorkspaceSection(int value, {int intelligence = 0}) {
    if (!_showWorkspaceNav ||
        _busy ||
        _sessionPollPending ||
        value < 0 ||
        value > 4) {
      return;
    }
    if (value == _workspaceSection &&
        (_workspaceSection != 2 || intelligence == _intelligenceSection)) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _workspaceSection = value;
      _intelligenceSection = intelligence;
      _clearManagement();
      _clearPortable();
      _clearResources();
      _clearAudit();
    });
  }

  Widget _intelligenceSpace(WorkspaceAccess access) {
    final tabs = [
      if (assistantEnabled) (0, 'Asistente', Icons.chat_bubble_outline),
      if (servicesEnabled && access.permissions.contains('activity.read'))
        (1, 'Escáner', Icons.photo_camera_outlined),
      if (libraryEnabled) (2, 'Biblioteca', Icons.menu_book_outlined),
      if (insightsEnabled) (3, 'Centro predictivo', Icons.insights_outlined),
    ];
    if (tabs.isEmpty) {
      return const AgroEmptyState(
        message: 'No hay servicios inteligentes habilitados para este espacio.',
      );
    }
    final chosen = tabs.any((t) => t.$1 == _intelligenceSection)
        ? _intelligenceSection
        : tabs.first.$1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AgroSectionHeader(
          eyebrow: 'INTELIGENCIA PARA CULTIVAR',
          title: 'Centro de inteligencia artificial',
          description:
              'Asistencia, análisis documental, modelos predictivos y visión agrícola según capacidades y permisos.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in tabs)
              ChoiceChip(
                avatar: Icon(t.$3),
                label: Text(t.$2),
                selected: chosen == t.$1,
                onSelected: _busy || _sessionPollPending
                    ? null
                    : (_) => _chooseWorkspaceSection(2, intelligence: t.$1),
              ),
          ],
        ),
        const SizedBox(height: 12),
        const AgroStatusLabel(
          label: 'Capacidades candidatas · solo QA',
          icon: Icons.verified_user_outlined,
        ),
        const SizedBox(height: 12),
        switch (chosen) {
          1 => _plantScanner(access),
          2 => _libraryPanel(access),
          3 => _insightsPanel(access),
          _ => _intelligencePanel(access),
        },
      ],
    );
  }

  Widget _workspaceDetails(WorkspaceAccess access) {
    if (!modelRegistryEnabled) return _legacyWorkspaceDetails(access);
    final auth = _auth, org = _selectedWorkspace, observed = _auth?.session;
    if (auth == null || org == null || observed == null) {
      return const SizedBox.shrink();
    }
    final stamp = access.farmVisibilityStamp, tv = _device.tv;
    bool current() =>
        mounted &&
        _signedIn &&
        identical(_auth, auth) &&
        identical(auth.session, observed) &&
        _selectedWorkspace == org &&
        _access?.farmVisibilityStamp == stamp;
    final section = tv ? 0 : _workspaceSection;
    final canScan =
        servicesEnabled && access.permissions.contains('activity.read');
    final allowed = <AssistantKind>{
      if (access.resourceKinds.contains(ResourceKind.producer))
        AssistantKind.producer,
      if (access.resourceKinds.contains(ResourceKind.plot)) AssistantKind.plot,
      if (access.resourceKinds.contains(ResourceKind.cropBatch)) ...{
        AssistantKind.crop,
        AssistantKind.harvest,
        if (insightsEnabled) AssistantKind.harvestProjection,
      },
      if (access.resourceKinds.contains(ResourceKind.activity)) ...{
        AssistantKind.activityHistory,
        if (servicesEnabled) ...{AssistantKind.task, AssistantKind.irrigation},
        if (insightsEnabled) AssistantKind.overdueIrrigation,
      },
      if (access.permissions.contains('inventory.read')) ...{
        AssistantKind.lowStock,
        if (insightsEnabled && access.permissions.contains('report.read'))
          AssistantKind.supplyProjection,
      },
      if (insightsEnabled) AssistantKind.weather,
    };
    Widget body() => switch (section) {
      1 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AgroSectionHeader(
            eyebrow: 'DEL CAMPO A TUS REGISTROS',
            title: 'Gestión agrícola',
            description:
                'Productores, parcelas, cultivos, cosechas e inventario. Cada acción conserva su autorización.',
          ),
          const SizedBox(height: 12),
          _farmQaPanel(access),
        ],
      ),
      2 => _intelligenceSpace(access),
      3 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AgroSectionHeader(
            eyebrow: 'PLANIFICA CON INFORMACIÓN',
            title: 'Agenda y análisis',
            description:
                'Riegos, calendario, mapas, alertas, meteorología y modelos predictivos disponibles.',
          ),
          const SizedBox(height: 12),
          _servicesPanel(access),
          _insightsPanel(access),
        ],
      ),
      4 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AgroSectionHeader(
            eyebrow: 'TU ORGANIZACIÓN',
            title: 'Administración',
            description:
                'Miembros, permisos, auditoría, recuperación y privacidad.',
          ),
          const SizedBox(height: 12),
          Text('Tus roles: ${access.roles.map(_roleLabel).join(', ')}'),
          if (access.members != null) ...[
            const Text('Miembros · hasta 100 asignaciones'),
            for (final member in access.members!)
              ListTile(
                title: Text(member.name),
                subtitle: Text(
                  '${_roleLabel(member.role)} · ${member.status == 'active' ? 'Activo' : 'Revocado'}',
                ),
              ),
          ],
          _resourcePanel(access),
          if (access.events != null) _auditPanel(access),
          if (access.canManageMembers) _managementPanel(access),
          if (_portableAllowed(access)) _portablePanel(),
        ],
      ),
      _ => WorkspaceDashboard(
        key: ValueKey((observed, org, stamp, 'dashboard')),
        current: current,
        enabled: !_busy && !_sessionPollPending,
        tv: tv,
        allowed: allowed,
        openAssistant: !tv && assistantEnabled
            ? () => _chooseWorkspaceSection(2)
            : null,
        openScanner: !tv && canScan
            ? () => _chooseWorkspaceSection(2, intelligence: 1)
            : null,
        openFarm: !tv && agricultureEnabled
            ? () => _chooseWorkspaceSection(1)
            : null,
        openAgenda: !tv && insightsEnabled
            ? () => _chooseWorkspaceSection(3)
            : null,
        load: (kind) async {
          if (!current()) throw const AuthDenied();
          return auth.assistantProjection(org, kind);
        },
        begin: () {
          if (!current() || _busy || _sessionPollPending) return false;
          setState(() => _busy = true);
          return true;
        },
        end: () {
          if (mounted) {
            if (auth.session == null) _lock();
            setState(() => _busy = false);
          }
        },
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AgroCard(
          child: Row(
            children: [
              Icon(
                Icons.landscape_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Organización activa',
                      style: TextStyle(fontSize: 12),
                    ),
                    Semantics(
                      header: true,
                      child: Text(
                        access.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        AgroStatusLabel(
          label: farmSyncEnabled
              ? 'Modo local · sincronización QA voluntaria'
              : 'Modo local · sin sincronización remota',
          icon: Icons.cloud_off_outlined,
        ),
        const SizedBox(height: 12),
        body(),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int? max,
    bool secret = false,
    bool username = false,
    bool newPassword = false,
    bool recoverySecret = false,
    void Function(String)? onSubmitted,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      enabled: !_busy,
      maxLength: max,
      textInputAction: onSubmitted == null
          ? services.TextInputAction.next
          : services.TextInputAction.done,
      onSubmitted: onSubmitted,
      obscureText: secret && _hidden,
      autocorrect: !secret && !username,
      enableSuggestions: !secret,
      autofillHints: recoverySecret
          ? null
          : secret
          ? [
              newPassword
                  ? services.AutofillHints.newPassword
                  : services.AutofillHints.password,
            ]
          : username
          ? [services.AutofillHints.username]
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: secret
            ? IconButton(
                tooltip: _hidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
              )
            : null,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final session = _auth?.session;
    final colors = Theme.of(context).colorScheme;
    final profile = _performance ?? _device.suggested;
    final layout = PresentationLayout.forWidth(
      MediaQuery.sizeOf(context).width,
      signedIn: session != null,
      adaptive: insightsEnabled,
      tv: insightsEnabled && _device.tv,
    );
    final nav = _showWorkspaceNav;
    final viewport = MediaQuery.sizeOf(context);
    final desktop =
        nav &&
        viewport.width >= AgroTokens.desktop &&
        MediaQuery.textScalerOf(context).scale(13) <= 20;
    final rail =
        nav &&
        !desktop &&
        viewport.width >= AgroTokens.breakpoint &&
        viewport.height >= 600 &&
        MediaQuery.textScalerOf(context).scale(13) <= 20;
    final navigationEnabled = !_busy && !_sessionPollPending;
    void change(int value) => _chooseWorkspaceSection(value);
    final page = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: layout.maxWidth),
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: ListView(
              key: ValueKey((
                session != null,
                _selectedWorkspace,
                _workspaceSection,
                _intelligenceSection,
              )),
              scrollCacheExtent: insightsEnabled
                  ? ScrollCacheExtent.pixels(
                      profile == FarmPerformanceProfile.light
                          ? 100.0
                          : profile == FarmPerformanceProfile.balanced
                          ? 250.0
                          : 500.0,
                    )
                  : null,
              padding: EdgeInsets.all(layout.padding),
              children: [
                if (!_opening && session == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: AgroLogo(),
                  ),
                if (insightsEnabled && _device.tv)
                  const Text(
                    'Vista para pantalla grande · navegación con flechas y selección',
                  ),
                if (insightsEnabled && session != null)
                  ExpansionTile(
                    title: const Text('Rendimiento visual'),
                    children: [
                      const Text(
                        'Afecta solo animaciones y precarga visual. No cambia cifrado, permisos ni límites del modelo.',
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final p in FarmPerformanceProfile.values)
                            ChoiceChip(
                              label: Text(switch (p) {
                                FarmPerformanceProfile.light => 'Ligero',
                                FarmPerformanceProfile.balanced =>
                                  'Equilibrado',
                                FarmPerformanceProfile.advanced => 'Avanzado',
                              }),
                              selected: profile == p,
                              onSelected: (_busy
                                  ? null
                                  : (_) => setState(() => _performance = p)),
                            ),
                          ActionChip(
                            label: const Text('Automático'),
                            onPressed: _busy
                                ? null
                                : () => setState(() => _performance = null),
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                Semantics(
                  header: true,
                  child: Text(
                    session == null
                        ? (_register
                              ? 'Crea tu cuenta local'
                              : 'Bienvenido al campo')
                        : 'Hola, ${session.displayName}',
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  session == null
                      ? 'Tu espacio agrícola, incluso sin Internet.'
                      : 'Selecciona un espacio de trabajo autorizado.',
                ),
                const SizedBox(height: 16),
                const AgroCard(
                  child: Text(
                    farmSyncEnabled
                        ? 'Versión QA aislada. Solo datos ficticios; sincronización voluntaria con servicio QA HTTPS.'
                        : 'Versión de pruebas locales. Usa únicamente datos de ejemplo. Sin cuenta global ni sincronización remota.',
                  ),
                ),
                const SizedBox(height: 16),
                if (_opening) ...[
                  const AgroLoadingState(
                    message: 'Verificando almacenamiento protegido',
                  ),
                  const SizedBox(height: 12),
                  const Text('Verificando almacenamiento protegido…'),
                ] else if (_auth == null)
                  FilledButton(
                    onPressed: () {
                      setState(() => _opening = true);
                      _open();
                    },
                    child: const Text('Volver a verificar'),
                  )
                else if (credentialEnabled && _recoveryMode != 0)
                  _recoveryPanel()
                else if (session == null) ...[
                  AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_register)
                          _field(_name, 'Nombre para mostrar', max: 80),
                        _field(_user, 'Usuario', max: 40, username: true),
                        if (_register)
                          _field(
                            _workspace,
                            'Nombre del espacio agrícola',
                            max: 100,
                          ),
                        _field(
                          _password,
                          'Contraseña',
                          max: 128,
                          secret: true,
                          newPassword: _register,
                          onSubmitted: _register
                              ? null
                              : (_) => unawaited(_submit()),
                        ),
                        if (_register)
                          _field(
                            _confirmation,
                            'Confirmar contraseña',
                            max: 128,
                            secret: true,
                            newPassword: true,
                            onSubmitted: (_) => unawaited(_submit()),
                          ),
                      ],
                    ),
                  ),
                  if (_register)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        credentialEnabled
                            ? 'Cuenta local de prueba. Recuperación QA mediante código; sin biometría.'
                            : 'Usa una frase larga. Esta cuenta existe únicamente en este dispositivo. Todavía no hay restablecimiento de contraseña ni acceso biométrico.',
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        credentialEnabled
                            ? 'Acceso local mediante contraseña. Recuperación QA con código emitido previamente.'
                            : 'Acceso local mediante contraseña. Los puntos de recuperación no restablecen una contraseña olvidada.',
                      ),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _register ? 'Crear cuenta local' : 'Iniciar sesión',
                    ),
                  ),
                  if (!(modelRegistryEnabled && _device.tv))
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _register = !_register;
                              _legacyConsent = false;
                              _message = null;
                              _password.clear();
                              _confirmation.clear();
                            }),
                      child: Text(
                        _register ? 'Ya tengo cuenta' : 'Crear cuenta local',
                      ),
                    ),
                  if (credentialEnabled &&
                      !_register &&
                      !(modelRegistryEnabled && _device.tv))
                    TextButton(
                      onPressed: _busy ? null : () => _beginRecovery(3),
                      child: const Text('Olvidé mi contraseña (QA)'),
                    ),
                  if (legacyMigrationEnabled &&
                      !nativeIdentityEnabled &&
                      !_register &&
                      !(modelRegistryEnabled && _device.tv))
                    ExpansionTile(
                      title: const Text('Migrar cuenta local antigua · QA'),
                      children: [
                        const Text(
                          'Introduce arriba tu usuario y contraseña existentes. Solo para cuentas de prueba sin protección anterior. Esta migración no puede acreditar el historial previo de una cuenta antigua.',
                        ),
                        CheckboxListTile(
                          value: _legacyConsent,
                          onChanged: _busy
                              ? null
                              : (v) =>
                                    setState(() => _legacyConsent = v == true),
                          title: const Text(
                            'Confirmo la migración explícita de esta cuenta QA sin borrar sus datos.',
                          ),
                        ),
                        FilledButton(
                          onPressed: _busy || !_legacyConsent
                              ? null
                              : _migrateLegacy,
                          child: const Text('Verificar y migrar cuenta QA'),
                        ),
                      ],
                    ),
                  if (foundation.kDebugMode && !_busy)
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PreviewPage(),
                        ),
                      ),
                      child: const Text('Comprobaciones de desarrollo'),
                    ),
                ] else if (_checkpointMode) ...[
                  const Text(
                    'Crear punto de recuperación local',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    'Confirma tu contraseña. La copia permanece cifrada en este dispositivo. No protege contra desinstalación. Al finalizar se cerrará la sesión.',
                  ),
                  const SizedBox(height: 12),
                  _field(
                    _password,
                    'Contraseña actual',
                    max: 128,
                    secret: true,
                  ),
                  FilledButton(
                    onPressed: _busy ? null : () => _checkpoint(),
                    child: const Text('Confirmar punto de recuperación'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _cancelCheckpoint,
                    child: const Text('Cancelar'),
                  ),
                ] else if (_changingPassword) ...[
                  const Text(
                    'Cambiar contraseña',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    'Confirma tu identidad. Al finalizar se cerrará la sesión.',
                  ),
                  const SizedBox(height: 12),
                  _field(
                    _password,
                    'Contraseña actual',
                    max: 128,
                    secret: true,
                  ),
                  _field(
                    _newPassword,
                    'Nueva contraseña',
                    max: 128,
                    secret: true,
                    newPassword: true,
                  ),
                  _field(
                    _confirmation,
                    'Confirmar nueva contraseña',
                    max: 128,
                    secret: true,
                    newPassword: true,
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _changePassword,
                    child: const Text('Guardar nueva contraseña'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _cancelPasswordChange,
                    child: const Text('Cancelar'),
                  ),
                ] else ...[
                  if (_spaces.isEmpty)
                    const Text('No tienes espacios locales activos.'),
                  for (final space in _spaces)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.landscape),
                        title: Text(space.name),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _busy ? null : () => _selectWorkspace(space),
                      ),
                    ),
                  if (_access != null) _workspaceDetails(_access!),
                  if (credentialEnabled &&
                      !(modelRegistryEnabled && _device.tv)) ...[
                    if (_issuedCode != null) ...[
                      const Text('Código de recuperación QA — guárdalo ahora'),
                      SelectableText(_issuedCode!),
                      TextButton(
                        onPressed: () => setState(() => _issuedCode = null),
                        child: const Text('Ocultar código'),
                      ),
                    ],
                    OutlinedButton(
                      onPressed: _busy ? null : () => _beginRecovery(1),
                      child: const Text('Emitir código de recuperación QA'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _beginRecovery(2),
                      child: const Text('Revocar código de recuperación QA'),
                    ),
                  ],
                  if (!(modelRegistryEnabled && _device.tv)) ...[
                    OutlinedButton(
                      onPressed: _busy ? null : _startPasswordChange,
                      child: const Text('Cambiar contraseña'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _startCheckpoint,
                      child: const Text('Crear punto de recuperación local'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _lock,
                    child: const Text('Cerrar sesión'),
                  ),
                ],
                if (_busy)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Operación en curso',
                  ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _message!,
                        style: TextStyle(
                          color: _error ? colors.error : colors.primary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final content = Listener(
      onPointerDown: (_) => _recordActivity(),
      onPointerSignal: (_) => _recordActivity(),
      onPointerPanZoomStart: (_) => _recordActivity(),
      child: Scaffold(
        appBar: _opening
            ? null
            : AppBar(
                title: const AgroLogo(compact: true),
                actions: [
                  if (nav)
                    IconButton(
                      tooltip: 'Agenda y alertas',
                      onPressed: navigationEnabled ? () => change(3) : null,
                      icon: const Icon(Icons.notifications_none),
                    ),
                  if (nav)
                    IconButton(
                      tooltip: 'Administración y perfil',
                      onPressed: navigationEnabled ? () => change(4) : null,
                      icon: const Icon(Icons.account_circle_outlined),
                    ),
                  if (session != null)
                    IconButton(
                      tooltip: 'Cerrar sesión',
                      onPressed: _lock,
                      icon: const Icon(Icons.logout),
                    ),
                ],
                bottom: desktop
                    ? PreferredSize(
                        preferredSize: const Size.fromHeight(84),
                        child: AgroNavigation.desktop(
                          _workspaceSection,
                          navigationEnabled ? change : null,
                        ),
                      )
                    : null,
              ),
        bottomNavigationBar: nav && !desktop && !rail
            ? AgroNavigation.mobile(
                _workspaceSection,
                navigationEnabled ? change : null,
              )
            : null,
        body: _opening
            ? const AgroSplash()
            : session == null
            ? AgroAuthLayout(form: page, opening: _opening)
            : rail
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AgroNavigation.rail(
                    _workspaceSection,
                    navigationEnabled ? change : null,
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: page),
                ],
              )
            : page,
      ),
    );
    if (!insightsEnabled) return content;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations:
            MediaQuery.of(context).disableAnimations ||
            profile == FarmPerformanceProfile.light,
      ),
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(services.LogicalKeyboardKey.select): ActivateIntent(),
        },
        child: content,
      ),
    );
  }
}
