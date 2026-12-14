import 'package:flutter/material.dart';
import '../services/buses_admin_service.dart';
import '../utils/patente_validator.dart';

/// Catálogo de patentes de buses (alta, edición y baja lógica).
/// La baja solo la hace el admin; el chofer deja de ver el bus en su
/// selector (/api/tablet/buses filtra activo=1).
class BusesScreen extends StatefulWidget {
  const BusesScreen({super.key});

  @override
  State<BusesScreen> createState() => _BusesScreenState();
}

class _BusesScreenState extends State<BusesScreen> {
  List<Map<String, dynamic>> _buses = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final data = await BusesAdminService.listar();
    if (!mounted) return;
    if (data['exito'] == true) {
      setState(() {
        _buses = List<Map<String, dynamic>>.from(data['buses'] ?? []);
        _loading = false;
      });
    } else {
      setState(() {
        _error = data['mensaje'] ?? 'Error al cargar patentes';
        _loading = false;
      });
    }
  }

  Future<void> _mostrarDialogo({Map<String, dynamic>? bus}) async {
    final patenteController = TextEditingController(
      text: bus?['patente']?.toString() ?? '',
    );
    final pasajerosController = TextEditingController(
      text: bus != null ? (bus['pasajeros']?.toString() ?? '40') : '40',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(bus == null ? 'Agregar patente' : 'Editar patente'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: patenteController,
                    maxLength: 7,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Patente *',
                      hintText: 'AB1234 o BCDF12',
                      counterText: '',
                    ),
                  ),
                  TextField(
                    controller: pasajerosController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Pasajeros (1-200)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () async {
                  final error = validarPatente(patenteController.text);
                  if (error != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(error)),
                    );
                    return;
                  }
                  final pasajeros = int.tryParse(pasajerosController.text.trim());
                  if (pasajeros == null || pasajeros < 1 || pasajeros > 200) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Pasajeros debe ser un entero entre 1 y 200'),
                      ),
                    );
                    return;
                  }
                  final data = bus == null
                      ? await BusesAdminService.crear(
                          patenteController.text,
                          pasajeros: pasajeros,
                        )
                      : await BusesAdminService.actualizar(
                          bus['id'],
                          patente: patenteController.text,
                          pasajeros: pasajeros,
                        );
                  if (!context.mounted) return;
                  if (data['exito'] == true) {
                    Navigator.pop(context, true);
                  } else {
                    // El backend es la autoridad (DV incluido): su mensaje se muestra tal cual
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(data['mensaje'] ?? 'Error')),
                    );
                  }
                },
                child: Text(bus == null ? 'Agregar' : 'Guardar'),
              ),
            ],
          );
        },
      ),
    );

    if (result == true) _load();
  }

  Future<void> _toggleActivo(Map<String, dynamic> bus) async {
    final activo = bus['activo'] == 1;
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(activo ? 'Desactivar patente' : 'Activar patente'),
        content: Text(activo
            ? '¿Dar de baja ${bus['patente']}? Dejará de aparecer en el selector del chofer.'
            : '¿Habilitar ${bus['patente']}? Volverá a aparecer en el selector del chofer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(activo ? 'Desactivar' : 'Activar'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;

    final data = activo
        ? await BusesAdminService.desactivar(bus['id'])
        : await BusesAdminService.activar(bus['id']);
    if (!mounted) return;
    if (data['exito'] == true) {
      _load();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data['mensaje'] ?? '')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(data['mensaje'] ?? 'Error al cambiar estado')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Buses / Patentes'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 8),
                      FilledButton.tonal(onPressed: _load, child: const Text('Reintentar')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _buses.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 120),
                            Icon(Icons.directions_bus_outlined, size: 64, color: Colors.grey),
                            SizedBox(height: 8),
                            Center(child: Text('No hay patentes registradas')),
                          ],
                        )
                      : ListView.builder(
                          itemCount: _buses.length,
                          itemBuilder: (context, index) {
                            final bus = _buses[index];
                            final activo = bus['activo'] == 1;
                            return Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              child: ListTile(
                                leading: Icon(
                                  Icons.directions_bus,
                                  color: activo ? Colors.green : Colors.grey,
                                ),
                                title: Text(
                                  bus['patente']?.toString() ?? '',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text('${bus['pasajeros']} pasajeros'),
                                trailing: PopupMenuButton<String>(
                                  onSelected: (valor) {
                                    if (valor == 'editar') _mostrarDialogo(bus: bus);
                                    if (valor == 'toggle') _toggleActivo(bus);
                                  },
                                  itemBuilder: (context) => [
                                    const PopupMenuItem(value: 'editar', child: Text('Editar')),
                                    PopupMenuItem(
                                      value: 'toggle',
                                      child: Text(activo ? 'Desactivar' : 'Activar'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _mostrarDialogo(),
        icon: const Icon(Icons.add),
        label: const Text('Agregar patente'),
      ),
    );
  }
}
