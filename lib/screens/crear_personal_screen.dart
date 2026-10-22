import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/personal_admin_service.dart';
import '../formatters/rut_formatter.dart';
import '../utils/password_validator.dart';
import '../utils/rut_validator.dart';
import '../widgets/password_requirements.dart';

class CrearPersonalScreen extends StatefulWidget {
  const CrearPersonalScreen({super.key});

  @override
  State<CrearPersonalScreen> createState() => _CrearPersonalScreenState();
}

class _CrearPersonalScreenState extends State<CrearPersonalScreen> {
  final _formKey = GlobalKey<FormState>();
  final _rutController = TextEditingController();
  final _nombreController = TextEditingController();
  final _emailController = TextEditingController();
  final _telefonoController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordConfirmController = TextEditingController();
  String _sexo = '';
  String _rol = 'chofer';
  String _codPais = 'CL';
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _rutController.dispose();
    _nombreController.dispose();
    _emailController.dispose();
    _telefonoController.dispose();
    _passwordController.dispose();
    _passwordConfirmController.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final tel = _telefonoController.text.trim();
    final datos = {
      'rut': _rutController.text.trim(),
      'nombre': _nombreController.text.trim(),
      'email': _emailController.text.trim(),
      'telefono': tel.isEmpty ? '' : '+56$tel',
      'sexo': _sexo,
      'rol': _rol,
      'password': _passwordController.text,
    };

    final resultado = await PersonalAdminService.crearPersonal(datos);

    setState(() => _isLoading = false);

    if (!mounted) return;

    if (resultado != null && resultado['exito'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Usuario creado exitosamente'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(resultado?['mensaje'] ?? 'Error al crear usuario (¿RUT ya existe?)'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crear usuario'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _rutController,
                inputFormatters: [RutFormatter()],
                keyboardType: TextInputType.text,
                decoration: const InputDecoration(
                  labelText: 'RUT *',
                  hintText: '12.345.678-9',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                validator: validarRut,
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
                    initialValue: _codPais,
                    decoration: const InputDecoration(
                      labelText: 'País',
                      prefixIcon: Icon(Icons.public_outlined),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'CL', child: Text('CL +56')),
                    ],
                    onChanged: (value) => setState(() => _codPais = value ?? 'CL'),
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
                        if (t.isEmpty) return null; // opcional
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
                onChanged: (value) => setState(() => _rol = value ?? 'chofer'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Contraseña *',
                  prefixIcon: const Icon(Icons.lock_outlined),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: validarPasswordFuerte,
              ),
              PasswordRequirements(controller: _passwordController),
              const SizedBox(height: 8),
              TextFormField(
                controller: _passwordConfirmController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'Confirmar contraseña *',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return 'Confirma la contraseña';
                  if (value != _passwordController.text) return 'Las contraseñas no coinciden';
                  return null;
                },
              ),
              const SizedBox(height: 32),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _isLoading ? null : _crear,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Crear usuario', style: TextStyle(fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
