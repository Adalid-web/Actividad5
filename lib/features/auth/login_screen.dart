import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/appearance.dart';
import '../../core/widgets/agro_ui_components.dart';
import '../../core/widgets/dialogo.dart';
import '../../core/backend/agro_backend.dart';
import '../../core/widgets/salida_app.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen(
      {required this.onSignIn,
      this.onAcceso,
      this.urlApi = '',
      this.onConfigurarApi,
      super.key});

  final Future<void> Function(String correo, String clave)? onAcceso;
  final String urlApi;
  final Future<void> Function(String)? onConfigurarApi;
  final void Function({required String name, required String role}) onSignIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool _cargando = false;
  String? _error;

  Future<void> _cuenta(bool registrar) async {
    final backend = AgroBackend.instancia;
    if (backend == null) {
      setState(() => _error = 'No pudimos conectar. Inténtalo de nuevo.');
      return;
    }
    final nombre = TextEditingController();
    final usuario = TextEditingController();
    final correo = TextEditingController();
    final clave = TextEditingController();
    final confirmar = TextEditingController();
    final invitacion = TextEditingController();
    final formulario = GlobalKey<FormState>();
    final aceptar = await mostrarDialogoCompleto<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, actualizar) {
        final puntos = FortalezaClave.puntuacion(clave.text);
        return AlertDialog(
          scrollable: true,
          title: Text(registrar ? 'Crear cuenta' : 'Recuperar cuenta'),
          content: Form(
            key: formulario,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (registrar) ...[
                TextFormField(
                    controller: nombre,
                    decoration:
                        const InputDecoration(labelText: 'Nombre completo'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Ingresa tu nombre'
                        : null),
                TextFormField(
                    controller: usuario,
                    decoration: const InputDecoration(labelText: 'Usuario'),
                    validator: (v) =>
                        !RegExp(r'^[a-zA-Z0-9_]{3,30}$').hasMatch(v ?? '')
                            ? '3–30 letras, cifras o guiones bajos'
                            : null),
              ],
              TextFormField(
                  controller: correo,
                  decoration:
                      const InputDecoration(labelText: 'Correo electrónico'),
                  keyboardType: TextInputType.emailAddress,
                  validator: (v) =>
                      !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v ?? '')
                          ? 'Ingresa un correo válido'
                          : null),
              if (registrar) ...[
                TextFormField(
                  controller: invitacion,
                  decoration: const InputDecoration(
                      labelText: 'Código de invitación (opcional)',
                      helperText:
                          'Déjalo vacío para crear tu propia organización'),
                  autocorrect: false,
                ),
                TextFormField(
                    controller: clave,
                    obscureText: true,
                    maxLength: 72,
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                    onChanged: (_) => actualizar(() {}),
                    validator: (v) => FortalezaClave.valida(v ?? '')
                        ? null
                        : 'Usa 12–72 caracteres y como máximo 72 bytes'),
                LinearProgressIndicator(value: puntos / 4),
                Text(
                    'Fortaleza: $puntos de 4. Usa 12–72 caracteres, mezcla letras, números y símbolos.'),
                TextFormField(
                    controller: confirmar,
                    obscureText: true,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    decoration: const InputDecoration(
                        labelText: 'Confirmar contraseña'),
                    validator: (v) => v == clave.text
                        ? null
                        : 'Las contraseñas no coinciden'),
              ],
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () {
                  if (formulario.currentState!.validate()) {
                    Navigator.pop(context, true);
                  }
                },
                child: const Text('Continuar')),
          ],
        );
      }),
    );
    try {
      if (aceptar == true && mounted) {
        setState(() => _cargando = true);
        try {
          if (registrar) {
            await backend.registrar(nombre.text.trim(), usuario.text.trim(),
                correo.text.trim(), clave.text,
                invitacion: invitacion.text);
          } else {
            try {
              await backend.recuperar(correo.text.trim());
            } catch (_) {}
          }
          if (mounted) {
            setState(() => _error =
                'Si corresponde, recibirás instrucciones en tu correo.');
          }
        } catch (_) {
          if (mounted) {
            setState(() => _error =
                'No pudimos completar la solicitud. Inténtalo de nuevo.');
          }
        } finally {
          if (mounted) setState(() => _cargando = false);
        }
      }
    } finally {
      nombre.dispose();
      usuario.dispose();
      correo.dispose();
      clave.dispose();
      confirmar.dispose();
      invitacion.dispose();
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final acceso = widget.onAcceso;
    if (acceso == null) {
      setState(
          () => _error = 'No pudimos conectar. Puedes usar la cuenta local.');
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await acceso(_emailController.text.trim(), _passwordController.text);
      if (mounted) _passwordController.clear();
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            'No pudimos iniciar sesión. Verifica tus credenciales o vuelve a intentarlo más tarde.');
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SalidaApp(child: Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 850;
          return Row(
            children: [
              if (wide) const Expanded(flex: 11, child: _LoginIllustration()),
              Expanded(
                flex: wide ? 9 : 1,
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: wide ? 64 : 28,
                      vertical: 32,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: _buildForm(context),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ));
  }

  Widget _buildForm(BuildContext context) {
    return AutofillGroup(
        child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.constructBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: AppColors.signal.withValues(alpha: 0.45)),
                ),
                child: const Icon(Icons.eco_rounded,
                    color: AppColors.lime, size: 24),
              ),
              const SizedBox(width: 11),
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AgroSmart AI',
                      style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: context.agro.forest)),
                  Text('GESTIÓN AGRÍCOLA',
                      style: TextStyle(
                          fontSize: 8,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w700,
                          color: context.agro.muted)),
                ],
              )),
              const AppearanceMenu(),
            ],
          ),
          const SizedBox(height: 32),
          Text('Inicia sesión',
              style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 9),
          Text(
            'Accede a tus parcelas, actividades e inventario.',
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(color: context.agro.muted),
          ),
          const SizedBox(height: 32),
          if (_error != null)
            Text(_error!, style: TextStyle(color: context.agro.red)),
          const Text('Usuario o correo',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.text,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(
              hintText: 'Usuario o correo',
              prefixIcon: Icon(Icons.mail_outline_rounded, size: 19),
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Ingresa tu usuario o correo'
                : null,
          ),
          const SizedBox(height: 18),
          const Text('Contraseña',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 72,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Ingresa tu contraseña',
              prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
              suffixIcon: IconButton(
                tooltip: _obscurePassword
                    ? 'Mostrar contraseña'
                    : 'Ocultar contraseña',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19),
              ),
            ),
            validator: (value) => (value == null || value.isEmpty)
                ? 'Ingresa tu contraseña'
                : null,
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _cargando ? null : _submit,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Ingresar al sistema'),
            ),
          ),
          const SizedBox(height: 13),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _cargando
                  ? null
                  : () => widget.onSignIn(
                      name: 'María Fernanda', role: 'Administradora'),
              child: const Text('Explorar demostración'),
            ),
          ),
          Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 4, children: [
            TextButton(
                onPressed: _cargando ? null : () => _cuenta(true),
                child: const Text('Crear cuenta')),
            TextButton(
                onPressed: _cargando ? null : () => _cuenta(false),
                child: const Text('Recuperar acceso')),
          ]),
          const SizedBox(height: 16),
          if (widget.onAcceso == null)
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: context.agro.soft,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.wifi_off_rounded,
                      color: context.agro.forestSoft, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'La cuenta local guarda los cambios en este dispositivo. Accede a tu organización cuando haya conexión.',
                      style: TextStyle(
                          fontSize: 11,
                          height: 1.45,
                          color: context.agro.forestSoft),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 28),
          Center(
            child: Text(
                'AgroSmart AI · Tarija, Bolivia · v${const String.fromEnvironment('AGRO_APP_VERSION', defaultValue: '0.1.3')}',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    ));
  }
}

class _LoginIllustration extends StatelessWidget {
  const _LoginIllustration();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.constructBg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.signal.withValues(alpha: 0.22)),
      ),
      child: Stack(
        children: [
          Positioned(
              right: -70,
              top: -60,
              child: _Orb(
                  size: 320, color: AppColors.lime.withValues(alpha: 0.14))),
          Positioned(
              left: -90,
              bottom: -100,
              child: _Orb(
                  size: 360, color: AppColors.signal.withValues(alpha: 0.16))),
          Padding(
            padding: const EdgeInsets.all(52),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    KortexBotAvatar(size: 40),
                    SizedBox(width: 12),
                    Text('AGROSMART AI',
                        style: TextStyle(
                            color: Colors.white,
                            letterSpacing: 2,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                    Spacer(),
                    HudTelemetryChip(
                      label: 'NEXUS 4.0',
                      color: AppColors.lime,
                    ),
                  ],
                ),
                const Spacer(),
                const Text(
                  'El futuro del campo empieza con\nmejores decisiones.',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 37,
                      fontWeight: FontWeight.w800,
                      height: 1.17,
                      letterSpacing: -1.1),
                ),
                const SizedBox(height: 18),
                Text(
                  'Una sola herramienta para conectar productores, parcelas y operaciones agrícolas en todo Tarija.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 15,
                      height: 1.55),
                ),
                const SizedBox(height: 42),
                const _FeatureLine(
                    icon: Icons.cloud_off_outlined,
                    text: 'Trabaja incluso sin internet'),
                const SizedBox(height: 16),
                const _FeatureLine(
                    icon: Icons.sync_rounded,
                    text: 'Sincroniza cuando vuelvas a conectarte'),
                const SizedBox(height: 16),
                const _FeatureLine(
                    icon: Icons.insights_outlined,
                    text: 'Toda tu operación, en un solo lugar'),
                const Spacer(),
                Text('HECHO PARA EL CAMPO TARIJEÑO',
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 10,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  const _FeatureLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: AppColors.lime, size: 19),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}
