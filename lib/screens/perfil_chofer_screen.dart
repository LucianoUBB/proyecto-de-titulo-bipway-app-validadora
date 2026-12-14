import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import '../services/chofer_service.dart';
import 'login_screen.dart';

class PerfilChoferScreen extends StatefulWidget {
  final double recaudacion;
  final int viajesTotales;
  final int syncPendientes;
  final bool jornadaActiva;
  final Future<void> Function()? onCerrarJornada;

  const PerfilChoferScreen({
    super.key,
    this.recaudacion = 0,
    this.viajesTotales = 0,
    this.syncPendientes = 0,
    this.jornadaActiva = false,
    this.onCerrarJornada,
  });

  @override
  State<PerfilChoferScreen> createState() => _PerfilChoferScreenState();
}

class _PerfilChoferScreenState extends State<PerfilChoferScreen> {
  int _avatarIndex = 0;

  static const List<IconData> _avatars = [
    Icons.person,
    Icons.face,
    Icons.emoji_emotions,
    Icons.sentiment_very_satisfied,
    Icons.sentiment_satisfied,
    Icons.directions_bus,
    Icons.local_shipping,
    Icons.engineering,
  ];

  static const List<Color> _avatarColors = [
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.teal,
    Colors.red,
    Colors.indigo,
    Colors.brown,
  ];

  @override
  void initState() {
    super.initState();
    _loadAvatar();
  }

  Future<void> _loadAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _avatarIndex = prefs.getInt('chofer_avatar_index') ?? 0;
    });
  }

  Future<void> _saveAvatar(int index) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('chofer_avatar_index', index);
    setState(() => _avatarIndex = index);
  }

  void _showAvatarPicker() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Seleccionar avatar'),
        content: SizedBox(
          width: 350,
          child: GridView.builder(
            shrinkWrap: true,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: _avatars.length,
            itemBuilder: (context, index) {
              final selected = index == _avatarIndex;
              return GestureDetector(
                onTap: () {
                  _saveAvatar(index);
                  Navigator.pop(context);
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: _avatarColors[index].withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? _avatarColors[index] : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  child: Icon(
                    _avatars[index],
                    size: 36,
                    color: _avatarColors[index],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usuario = AuthService.usuario;
    final nombre = usuario?['nombre'] ?? 'Chofer';
    final rut = usuario?['rut'] ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi Perfil'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Avatar + nombre
            Center(
              child: GestureDetector(
                onTap: _showAvatarPicker,
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 56,
                      backgroundColor: _avatarColors[_avatarIndex].withAlpha(30),
                      child: Icon(
                        _avatars[_avatarIndex],
                        size: 56,
                        color: _avatarColors[_avatarIndex],
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.edit, size: 16, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                nombre,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
            ),
            Center(
              child: Text(
                rut,
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              ),
            ),
            const SizedBox(height: 32),

            // Estadísticas
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Estadísticas de hoy',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const Divider(),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _statCard(
                            'Recaudación',
                            '\$${widget.recaudacion.toStringAsFixed(0)}',
                            Icons.attach_money,
                            Colors.green,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _statCard(
                            'Viajes',
                            '${widget.viajesTotales}',
                            Icons.directions_bus,
                            Colors.blue,
                          ),
                        ),
                      ],
                    ),
                    if (widget.syncPendientes > 0) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange[50],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.cloud_upload, color: Colors.orange, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              '${widget.syncPendientes} eventos pendientes de sincronización',
                              style: const TextStyle(color: Colors.orange, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Info de jornada
            if (widget.jornadaActiva)
              Card(
                color: Colors.green[50],
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.green,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Jornada activa',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),

            // Cerrar jornada
            if (widget.jornadaActiva && widget.onCerrarJornada != null)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () async {
                    final confirmar = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Cerrar Jornada'),
                        content: const Text('¿Estás seguro de cerrar la jornada?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancelar'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: Colors.red),
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Cerrar'),
                          ),
                        ],
                      ),
                    );
                    if (confirmar == true) {
                      await widget.onCerrarJornada!();
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  icon: const Icon(Icons.stop),
                  label: const Text('Cerrar Jornada'),
                ),
              ),
            const SizedBox(height: 12),

            // Cerrar sesión
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final confirmar = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Cerrar Sesión'),
                      content: Text(
                        widget.jornadaActiva
                            ? 'Tienes una jornada activa. Al cerrar sesión se cerrará tu jornada. ¿Continuar?'
                            : '¿Estás seguro de cerrar sesión?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancelar'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Cerrar Sesión'),
                        ),
                      ],
                    ),
                  );
                  if (confirmar == true) {
                    // Cerrar jornada si está activa
                    if (widget.jornadaActiva) {
                      await ChoferService.cerrarJornada();
                    }
                    await AuthService.logout();
                    if (context.mounted) {
                      Navigator.pushAndRemoveUntil(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                        (route) => false,
                      );
                    }
                  }
                },
                icon: const Icon(Icons.logout),
                label: const Text('Cerrar Sesión'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red,
                  side: const BorderSide(color: Colors.red),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withAlpha(15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: color),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color),
          ),
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        ],
      ),
    );
  }
}
