import 'dart:async';

import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/personal_admin_service.dart';
import 'login_screen.dart';
import 'crear_personal_screen.dart';
import 'editar_personal_screen.dart';
import 'reportes_screen.dart';
import 'buses_screen.dart';

class HomeAdminScreen extends StatefulWidget {
  const HomeAdminScreen({super.key});

  @override
  State<HomeAdminScreen> createState() => _HomeAdminScreenState();
}

class _HomeAdminScreenState extends State<HomeAdminScreen> {
  /// Umbral para considerar al chofer "en línea" (heartbeat cada 30s → 3 perdidos).
  static const Duration _presenciaUmbral = Duration(seconds: 90);

  /// Auto-refresh del panel (presencia en línea / sin conexión).
  static const Duration _autoRefresh = Duration(seconds: 30);

  List<dynamic> _personal = [];
  List<dynamic> _personalFiltrado = [];
  bool _isLoading = true;
  bool _accionesAbiertas = false;
  Timer? _refreshTimer;
  final _buscadorController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cargarPersonal();
    _refreshTimer = Timer.periodic(_autoRefresh, (_) {
      if (mounted) _cargarPersonalSilencioso();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _buscadorController.dispose();
    super.dispose();
  }

  Future<void> _cargarPersonal() async {
    setState(() => _isLoading = true);
    final lista = await PersonalAdminService.listarPersonal();
    if (!mounted) return;
    setState(() {
      _personal = lista;
      _personalFiltrado = lista;
      _isLoading = false;
    });
    final q = _buscadorController.text;
    if (q.isNotEmpty) _filtrar(q);
  }

  /// Refresco periódico sin spinner (evita parpadeo del panel).
  Future<void> _cargarPersonalSilencioso() async {
    final lista = await PersonalAdminService.listarPersonal();
    if (!mounted || lista.isEmpty && _personal.isNotEmpty) return;
    setState(() {
      _personal = lista;
      final q = _buscadorController.text;
      if (q.isEmpty) {
        _personalFiltrado = lista;
      } else {
        final ql = q.toLowerCase();
        _personalFiltrado = lista.where((p) {
          final nombre = (p['nombre'] ?? '').toString().toLowerCase();
          final rut = (p['rut'] ?? '').toString().toLowerCase();
          return nombre.contains(ql) || rut.contains(ql);
        }).toList();
      }
    });
  }

  void _filtrar(String query) {
    setState(() {
      if (query.isEmpty) {
        _personalFiltrado = _personal;
      } else {
        final q = query.toLowerCase();
        _personalFiltrado = _personal.where((p) {
          final nombre = (p['nombre'] ?? '').toString().toLowerCase();
          final rut = (p['rut'] ?? '').toString().toLowerCase();
          return nombre.contains(q) || rut.contains(q);
        }).toList();
      }
    });
  }

  Future<void> _toggle(String rut, String nombre, bool activo) async {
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
        if (exito) _cargarPersonal();
      }
    }
  }

  Future<void> _cerrarSesion() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cerrar Sesión'),
        content: const Text('¿Estás seguro de cerrar sesión?'),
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
    if (confirmar != true) return;

    await AuthService.logout();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Color _rolColor(String? rol) {
    switch (rol) {
      case 'admin':
        return Colors.purple;
      case 'chofer':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  IconData _rolIcon(String? rol) {
    switch (rol) {
      case 'admin':
        return Icons.admin_panel_settings;
      case 'chofer':
        return Icons.directions_bus;
      default:
        return Icons.person;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Administración BipWay'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            onPressed: _cerrarSesion,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _buscadorController,
              decoration: InputDecoration(
                labelText: 'Buscar por nombre o RUT',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: _buscadorController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _buscadorController.clear();
                          _filtrar('');
                        },
                      )
                    : null,
              ),
              onChanged: _filtrar,
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _personalFiltrado.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.people_outline, size: 64, color: Colors.grey[400]),
                            const SizedBox(height: 16),
                            Text(
                              _personal.isEmpty
                                  ? 'No hay usuarios de personal'
                                  : 'No se encontraron resultados',
                              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _cargarPersonal,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          itemCount: _personalFiltrado.length,
                          itemBuilder: (context, index) {
                            final p = _personalFiltrado[index];
                            final rol = p['rol'] ?? 'chofer';
                            final jornadaActiva = p['jornada'] == '1';
                            final esAdminActual = p['rut'] == AuthService.usuario?['rut'];

                            final patente = (p['bus_patente'] ?? '').toString();
                            final rutaNombre = (p['ruta_nombre'] ?? '').toString();
                            final dir = (p['direccion_jornada'] ?? '').toString();
                            final origen = (p['ruta_origen'] ?? '').toString();
                            final destino = (p['ruta_destino'] ?? '').toString();

                            String? sentidoTexto;
                            if (dir == 'IDA' && origen.isNotEmpty && destino.isNotEmpty) {
                              sentidoTexto = 'IDA ($origen → $destino)';
                            } else if (dir == 'VUELTA' && origen.isNotEmpty && destino.isNotEmpty) {
                              sentidoTexto = 'VUELTA ($destino → $origen)';
                            } else if (dir.isNotEmpty) {
                              sentidoTexto = dir;
                            }

                            DateTime? presencia;
                            final presenciaRaw = p['ultima_presencia'];
                            if (presenciaRaw != null && presenciaRaw.toString().isNotEmpty) {
                              presencia = DateTime.tryParse(presenciaRaw.toString());
                            }
                            final enLinea = jornadaActiva &&
                                presencia != null &&
                                DateTime.now().difference(presencia) <= _presenciaUmbral;

                            // Estados: cuenta (deshabilitado) tiene prioridad sobre presencia
                            final activo = (p['activo'] ?? 1) == 1;
                            final Color colorEstado;
                            final String textoEstado;
                            if (!activo) {
                              colorEstado = Colors.red;
                              textoEstado = 'Deshabilitado';
                            } else if (!jornadaActiva) {
                              colorEstado = Colors.grey;
                              textoEstado = 'Offline';
                            } else if (enLinea) {
                              colorEstado = Colors.green;
                              textoEstado = 'En línea';
                            } else {
                              colorEstado = Colors.orange;
                              textoEstado = 'Sin conexión';
                            }

                            final partesServicio = <String>[
                              if (patente.isNotEmpty) patente,
                              if (rutaNombre.isNotEmpty) rutaNombre,
                              ? sentidoTexto,
                            ];

                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: _rolColor(rol).withValues(alpha: 0.1),
                                  child: Icon(_rolIcon(rol), color: _rolColor(rol)),
                                ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        p['nombre'] ?? 'Sin nombre',
                                        style: const TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: _rolColor(rol).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        rol.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: _rolColor(rol),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(p['rut'] ?? ''),
                                        const SizedBox(width: 8),
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: colorEstado,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        Text(
                                          textoEstado,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colorEstado,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (jornadaActiva && partesServicio.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          partesServicio.join(' · '),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colorEstado,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: esAdminActual
                                    ? null
                                    : PopupMenuButton<String>(
                                        onSelected: (value) {
                                          if (value == 'editar') {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => EditarPersonalScreen(personal: p),
                                              ),
                                            ).then((_) => _cargarPersonal());
                                          } else if (value == 'toggle') {
                                            _toggle(p['rut'], p['nombre'] ?? '', activo);
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          const PopupMenuItem(
                                            value: 'editar',
                                            child: Row(
                                              children: [
                                                Icon(Icons.edit, size: 18),
                                                SizedBox(width: 8),
                                                Text('Editar'),
                                              ],
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'toggle',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  activo ? Icons.person_off_outlined : Icons.check_circle_outline,
                                                  size: 18,
                                                  color: activo ? Colors.red : Colors.green,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  activo ? 'Deshabilitar' : 'Habilitar',
                                                  style: TextStyle(
                                                    color: activo ? Colors.red : Colors.green,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                onTap: esAdminActual
                                    ? null
                                    : () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => EditarPersonalScreen(personal: p),
                                          ),
                                        ).then((_) => _cargarPersonal());
                                      },
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
      // FAB "+" desplegable: Reportes · Crear usuario · Agregar patente
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_accionesAbiertas) ...[
            _accionRapida(
              icon: Icons.analytics_outlined,
              label: 'Reportes',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportesScreen()),
              ),
            ),
            const SizedBox(height: 10),
            _accionRapida(
              icon: Icons.person_add,
              label: 'Crear usuario',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CrearPersonalScreen()),
              ).then((_) => _cargarPersonal()),
            ),
            const SizedBox(height: 10),
            _accionRapida(
              icon: Icons.directions_bus_outlined,
              label: 'Agregar patente',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BusesScreen()),
              ),
            ),
            const SizedBox(height: 14),
          ],
          FloatingActionButton(
            onPressed: () =>
                setState(() => _accionesAbiertas = !_accionesAbiertas),
            tooltip: 'Acciones',
            child: Icon(_accionesAbiertas ? Icons.close : Icons.add),
          ),
        ],
      ),
    );
  }

  // Entrada del menú desplegable del FAB "+"
  Widget _accionRapida({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
          ),
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        FloatingActionButton.small(
          heroTag: label,
          onPressed: onTap,
          child: Icon(icon, size: 20),
        ),
      ],
    );
  }
}
