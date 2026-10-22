import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/auth_service.dart';
import '../services/personal_admin_service.dart';
import '../utils/password_validator.dart';
import '../widgets/password_requirements.dart';

class EditarPersonalScreen extends StatefulWidget {
  final Map<String, dynamic> personal;

  const EditarPersonalScreen({super.key, required this.personal});

  @override
  State<EditarPersonalScreen> createState() => _EditarPersonalScreenState();
}

class _EditarPersonalScreenState extends State<EditarPersonalScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombreController;
  late final TextEditingController _emailController;
  late final TextEditingController _telefonoController;
  late final TextEditingController _passwordController;
  late final TextEditingController _passwordConfirmController;
  late String _sexo;
  late String _rol;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;

  bool get _esAdminActual => widget.personal['rut'] == AuthService.usuario?['rut'];

  bool get _estaActivo => (widget.personal['activo'] ?? 1) == 1;

  @override
  void initState() {
    super.initState();
    _nombreController = TextEditingController(text: widget.personal['nombre'] ?? '');
    _emailController = TextEditingController(text: widget.personal['email'] ?? '');
    // El backend guarda con prefijo +56; el campo muestra solo los 9 dígitos
    final telCrudo = (widget.personal['telefono'] ?? '').toString();
    _telefonoController = TextEditingController(
      text: telCrudo.replaceFirst('+56', ''),
    );
    _passwordController = TextEditingController();
    _passwordConfirmController = TextEditingController();
    _sexo = widget.personal['sexo'] ?? '';
    _rol = widget.personal['rol'] ?? 'chofer';
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _emailController.dispose();
    _telefonoController.dispose();
    _passwordController.dispose();
    _passwordConfirmController.dispose();
    super.dispose();
  }

  List<String> _resumenCambios() {
    final cambios = <String>[];
    final nombre = _nombreController.text.trim();
    final email = _emailController.text.trim();
    final telefono = _telefonoController.text.trim();
    final password = _passwordController.text;

    if (nombre != (widget.personal['nombre'] ?? '')) {
      cambios.add('Nombre: "${widget.personal['nombre'] ?? ''}" → "$nombre"');
    }
    if (email != (widget.personal['email'] ?? '')) {
      cambios.add('Email: "${widget.personal['email'] ?? ''}" → "$email"');
    }
    if (telefono != (widget.personal['telefono'] ?? '')) {
      cambios.add('Teléfono: "${widget.personal['telefono'] ?? ''}" → "$telefono"');
    }
    if (_sexo != (widget.personal['sexo'] ?? '')) {
      cambios.add('Sexo: "${widget.personal['sexo'] ?? ''}" → "$_sexo"');
    }
    if (_rol != (widget.personal['rol'] ?? '')) {
      cambios.add('Rol: "${widget.personal['rol'] ?? ''}" → "$_rol"');
    }
    if (password.isNotEmpty) {
      cambios.add('Contraseña: se actualizará');
    }
    return cambios;
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;

    final cambios = _resumenCambios();
    final nombre = widget.personal['nombre'] ?? '';
    final rut = widget.personal['rut'] ?? '';

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.save_outlined, size: 48, color: Colors.blue),
        title: const Text('Confirmar cambios'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('¿Deseas guardar los cambios de $nombre ($rut)?'),
            if (cambios.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.maxFinite,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: cambios
                      .map((c) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('• $c', style: const TextStyle(fontSize: 13)),
                          ))
                      .toList(),
                ),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('No hay cambios que guardar.'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    setState(() => _isLoading = true);

    final tel = _telefonoController.text.trim();
    final datos = <String, dynamic>{
      'nombre': _nombreController.text.trim(),
      'email': _emailController.text.trim(),
      'telefono': tel.isEmpty ? '' : '+56$tel',
      'sexo': _sexo,
      'rol': _rol,
    };

    final password = _passwordController.text.trim();
    if (password.isNotEmpty) {
      datos['password'] = password;
    }

    final resultado = await PersonalAdminService.actualizarPersonal(rut, datos);

    setState(() => _isLoading = false);

    if (!mounted) return;

    if (resultado != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Usuario actualizado'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Error al actualizar'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _toggleActivo() async {
    final rut = widget.personal['rut'];
    final nombre = widget.personal['nombre'] ?? '';
    final activo = _estaActivo;

    if (_esAdminActual) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No puedes desactivarte a ti mismo'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(activo ? 'Deshabilitar usuario' : 'Habilitar usuario'),
        content: Text(activo
            ? '¿Deshabilitar a $nombre ($rut)? No podrá iniciar sesión; sus jornadas y datos se conservan.'
            : '¿Habilitar a $nombre ($rut)? Podrá iniciar sesión nuevamente.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: activo ? Colors.red : Colors.green,
            ),
            child: Text(activo ? 'Deshabilitar' : 'Habilitar'),
          ),
        ],
      ),
    );

    if (confirmar == true) {
      final exito = activo
          ? await PersonalAdminService.desactivarPersonal(rut)
          : await PersonalAdminService.activarPersonal(rut);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(exito
                ? (activo ? 'Usuario deshabilitado' : 'Usuario habilitado')
                : 'Error al actualizar el estado'),
            backgroundColor: exito ? Colors.green : Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        if (exito) Navigator.pop(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Editar usuario'),
        actions: [
          if (!_esAdminActual)
            IconButton(
              icon: Icon(
                _estaActivo ? Icons.person_off_outlined : Icons.check_circle_outline,
                color: _estaActivo ? Colors.red : Colors.green,
              ),
              tooltip: _estaActivo ? 'Deshabilitar' : 'Habilitar',
              onPressed: _toggleActivo,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.badge_outlined, color: Colors.blue),
                    const SizedBox(width: 12),
                    Text(
                      widget.personal['rut'] ?? '',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nombreController,
                maxLength: 50,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  prefixIcon: Icon(Icons.person_outlined),
                ),
                validator: (value) {
                  final n = value?.trim() ?? '';
                  if (n.length < 2 || n.length > 50) {
                    return 'El nombre debe tener entre 2 y 50 caracteres';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email *',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (value) {
                  final e = value?.trim() ?? '';
                  if (e.isEmpty) return 'Email requerido';
                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(e)) {
                    return 'Correo electrónico inválido';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: 'CL',
                    decoration: const InputDecoration(
                      labelText: 'País',
                      prefixIcon: Icon(Icons.public_outlined),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'CL', child: Text('CL +56')),
                    ],
                    onChanged: (_) {}, // solo CL por ahora; el dropdown admite más códigos a futuro
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _telefonoController,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 9,
                      decoration: const InputDecoration(
                        labelText: 'Teléfono',
                        hintText: 'Ej: 9 1234 5678',
                        counterText: '',
                      ),
                      validator: (value) {
                        final t = value?.trim() ?? '';
                        if (t.isEmpty) return null;
                        if (!RegExp(r'^9\d{8}$').hasMatch(t)) {
                          return 'Celular: 9 dígitos empezando por 9';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _sexo.isEmpty ? null : _sexo,
                decoration: const InputDecoration(
                  labelText: 'Sexo *',
                  prefixIcon: Icon(Icons.wc_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: 'M', child: Text('Masculino')),
                  DropdownMenuItem(value: 'F', child: Text('Femenino')),
                  DropdownMenuItem(value: 'Otro', child: Text('Otro')),
                ],
                validator: (value) {
                  if (value == null || value.isEmpty) return 'Selecciona el sexo';
                  return null;
                },
                onChanged: (value) => setState(() => _sexo = value ?? ''),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _rol,
                decoration: const InputDecoration(
                  labelText: 'Rol *',
                  prefixIcon: Icon(Icons.admin_panel_settings_outlined),
                ),
                items: const [
                  DropdownMenuItem(value: 'chofer', child: Text('Chofer')),
                  DropdownMenuItem(value: 'admin', child: Text('Administrador')),
                ],
                onChanged: _esAdminActual ? null : (value) => setState(() => _rol = value ?? 'chofer'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Nueva contraseña (dejar vacío para no cambiar)',
                  prefixIcon: const Icon(Icons.lock_outlined),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: validarPasswordFuerteOpcional,
              ),
              PasswordRequirements(controller: _passwordController),
              const SizedBox(height: 8),
              TextFormField(
                controller: _passwordConfirmController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'Confirmar nueva contraseña',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
                validator: (value) {
                  final nueva = _passwordController.text;
                  if (nueva.isEmpty) return null;
                  if (value == null || value.isEmpty) return 'Confirma la contraseña';
                  if (value != nueva) return 'Las contraseñas no coinciden';
                  return null;
                },
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _isLoading ? null : _guardar,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Guardar cambios', style: TextStyle(fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
