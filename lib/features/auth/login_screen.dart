import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({required this.onSignIn, this.onAcceso, super.key});

  final Future<void> Function(String correo, String clave)? onAcceso;
  final void Function({required String name, required String role}) onSignIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _remember = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool _cargando = false;
  String? _error;

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final acceso = widget.onAcceso;
    if (acceso == null) {
      widget.onSignIn(name: 'María Fernanda', role: 'Administradora');
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await acceso(_emailController.text.trim(), _passwordController.text);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
    );
  }

  Widget _buildForm(BuildContext context) {
    return Form(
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
                  color: AppColors.forest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.eco_rounded,
                    color: Colors.white, size: 25),
              ),
              const SizedBox(width: 11),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AgroSmart AI',
                      style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.forest)),
                  Text('GESTIÓN AGRÍCOLA INTELIGENTE',
                      style: TextStyle(
                          fontSize: 8,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 54),
          Text('Bienvenida de nuevo',
              style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 9),
          Text(
            'Gestiona tu producción, organiza el trabajo en campo y mantén tus datos disponibles, incluso sin conexión.',
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 32),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          const Text('Correo electrónico',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              hintText: 'nombre@ejemplo.com',
              prefixIcon: Icon(Icons.mail_outline_rounded, size: 19),
            ),
            validator: (value) {
              if (value == null ||
                  !value.contains('@') ||
                  !value.contains('.')) {
                return 'Ingresa un correo válido';
              }
              return null;
            },
          ),
          const SizedBox(height: 18),
          const Text('Contraseña',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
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
            validator: (value) => (value == null || value.length < 4)
                ? 'Ingresa al menos 4 caracteres'
                : null,
          ),
          const SizedBox(height: 12),
          if (widget.onAcceso == null)
            Row(
              children: [
                SizedBox(
                  height: 28,
                  child: Checkbox(
                    value: _remember,
                    activeColor: AppColors.forest,
                    onChanged: (value) =>
                        setState(() => _remember = value ?? false),
                  ),
                ),
                const Expanded(
                  child: Text(
                    'Mantener sesión en este dispositivo',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 20),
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
          const SizedBox(height: 25),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF3E9),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.wifi_off_rounded,
                    color: AppColors.forestSoft, size: 18),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Modo demostración: los datos son ficticios y las acciones se simulan localmente. No se conecta a ningún servicio.',
                    style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: AppColors.forestSoft),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Center(
            child: Text('AgroSmart AI · Tarija, Bolivia · v0.1.0',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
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
        color: AppColors.forest,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Stack(
        children: [
          Positioned(
              right: -70,
              top: -60,
              child: _Orb(
                  size: 300, color: Colors.white.withValues(alpha: 0.045))),
          Positioned(
              left: -90,
              bottom: -100,
              child: _Orb(
                  size: 340, color: AppColors.leaf.withValues(alpha: 0.2))),
          Padding(
            padding: const EdgeInsets.all(52),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.eco_rounded, color: AppColors.lime, size: 28),
                    SizedBox(width: 10),
                    Text('AGROSMART AI',
                        style: TextStyle(
                            color: Colors.white,
                            letterSpacing: 2,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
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
