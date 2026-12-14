import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/reportes_service.dart';

class ReportesScreen extends StatefulWidget {
  const ReportesScreen({super.key});

  @override
  State<ReportesScreen> createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen> {
  DateTime _fechaInicio = DateTime.now().subtract(const Duration(days: 7));
  DateTime _fechaFin = DateTime.now();
  bool _isLoading = false;
  Map<String, dynamic>? _reporte;
  String? _error;

  Future<void> _seleccionarFecha(bool esInicio) async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: esInicio ? _fechaInicio : _fechaFin,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );

    if (fecha != null) {
      setState(() {
        if (esInicio) {
          _fechaInicio = fecha;
        } else {
          _fechaFin = fecha;
        }
      });
    }
  }

  Future<void> _generarReporte() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final inicio = DateFormat('yyyy-MM-dd').format(_fechaInicio);
      final fin = DateFormat('yyyy-MM-dd').format(_fechaFin);

      final reporte = await ReportesService.obtenerReporte(
        inicio: inicio,
        fin: fin,
      );

      if (!mounted) return;
      setState(() {
        _reporte = reporte.isEmpty ? null : reporte;
        _error = reporte.isEmpty ? 'No se pudo generar el reporte' : null;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _descargarPdf() async {
    setState(() => _isLoading = true);

    try {
      final inicio = DateFormat('yyyy-MM-dd').format(_fechaInicio);
      final fin = DateFormat('yyyy-MM-dd').format(_fechaFin);

      final path = await ReportesService.descargarPdf(
        inicio: inicio,
        fin: fin,
      );

      if (!mounted) return;

      if (path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF guardado en: $path'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se guardó el PDF (cancelado o con error)'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes Operativos'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          // Selector de fechas
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Periodo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _fechaButton(
                          label: 'Desde',
                          fecha: _fechaInicio,
                          onTap: () => _seleccionarFecha(true),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _fechaButton(
                          label: 'Hasta',
                          fecha: _fechaFin,
                          onTap: () => _seleccionarFecha(false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _isLoading ? null : _generarReporte,
                      icon: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.search),
                      label: Text(_isLoading ? 'Generando...' : 'Generar Reporte'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Error
          if (_error != null)
            Card(
              color: Colors.red.shade50,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_error!, style: const TextStyle(color: Colors.red))),
                  ],
                ),
              ),
            ),

          // Resultados
          if (_reporte != null) ...[
            _buildResumenCard(),
            const SizedBox(height: 16),
            _buildRecargasCard(),
            const SizedBox(height: 16),
            if ((_reporte!['por_dia'] as List).isNotEmpty) _buildPorDiaCard(),
            const SizedBox(height: 16),
            if ((_reporte!['por_ruta'] as List).isNotEmpty) _buildPorRutaCard(),
            const SizedBox(height: 24),

            // Boton descargar PDF
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: _isLoading ? null : _descargarPdf,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Descargar PDF'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fechaButton({
    required String label,
    required DateTime fecha,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              DateFormat('dd/MM/yyyy').format(fecha),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResumenCard() {
    final totales = _reporte!['totales'];
    final periodo = _reporte!['periodo'];

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.summarize, color: Color(0xFF1565C0)),
                const SizedBox(width: 8),
                const Text('Resumen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${periodo['inicio']} a ${periodo['fin']}',
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _statCard('Viajes', '${totales['viajes_completados']}', Icons.directions_bus, Colors.blue)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Pasajeros', '${totales['pasajeros_unicos']}', Icons.people, Colors.green)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('En curso', '${totales['viajes_en_curso']}', Icons.access_time, Colors.orange)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Ingresos', '\$${(totales['ingresos_totales'] ?? 0).toStringAsFixed(0)}', Icons.attach_money, Colors.purple)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecargasCard() {
    final recargas = _reporte!['recargas'];

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance_wallet, color: Colors.green),
                const SizedBox(width: 8),
                const Text('Recargas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _statCard('Total', '${recargas['total_recargas']}', Icons.receipt, Colors.blue)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Monto', '\$${(recargas['monto_total'] ?? 0).toStringAsFixed(0)}', Icons.attach_money, Colors.green)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPorDiaCard() {
    final porDia = _reporte!['por_dia'] as List;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_today, color: Color(0xFF1565C0)),
                const SizedBox(width: 8),
                const Text('Por Dia', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            ...porDia.map((dia) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      dia['dia'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Text('${dia['viajes']} viajes', style: const TextStyle(color: Colors.grey)),
                  const SizedBox(width: 16),
                  Text(
                    '\$${(dia['ingresos'] ?? 0).toStringAsFixed(0)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildPorRutaCard() {
    final porRuta = _reporte!['por_ruta'] as List;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.route, color: Colors.orange),
                const SizedBox(width: 8),
                const Text('Por Ruta', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            ...porRuta.map((ruta) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      ruta['ruta'] ?? 'Sin ruta',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                  Text('${ruta['viajes']} viajes', style: const TextStyle(color: Colors.grey)),
                  const SizedBox(width: 16),
                  Text(
                    '\$${(ruta['ingresos'] ?? 0).toStringAsFixed(0)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                  ),
                ],
              ),
            )),
          ],
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }
}
