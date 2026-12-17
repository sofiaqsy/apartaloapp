import 'package:flutter/material.dart';

/// Cantidades de un pedido (17 dic 2026): el café por kilo acepta decimales (67.5); bolsas, packs y unidades van enteros.
/// El servidor aplica la misma regla.
bool seVendePorKilo(String? unidad, num? contenido) => (unidad ?? '').trim().toLowerCase() == 'kg' && contenido == 1;

/// 67.5 → "67.5"; 2.0 → "2". Nunca más de 3 decimales.
String textoCantidad(num cantidad) {
  final t = cantidad.toStringAsFixed(3);
  return t.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Sin los restos de la suma de decimales (0.1 + 0.2).
double redondearCantidad(num cantidad) => (cantidad * 1000).round() / 1000;

/// "67.5" y "67,5" valen lo mismo. Null si no es una cantidad.
double? leerCantidad(String texto) {
  final v = double.tryParse(texto.trim().replaceAll(',', '.'));
  if (v == null || !v.isFinite) return null;
  final q = redondearCantidad(v);
  return q > 0 ? q : null;
}

/// Pide la cantidad de un producto. Devuelve null si se cancela.
Future<double?> pedirCantidad(BuildContext context, {required String titulo, required num actual, required bool porKilo}) =>
    showDialog<double>(
      context: context,
      builder: (_) => _CantidadDialog(titulo: titulo, actual: actual, porKilo: porKilo),
    );

class _CantidadDialog extends StatefulWidget {
  final String titulo;
  final num actual;
  final bool porKilo;

  const _CantidadDialog({required this.titulo, required this.actual, required this.porKilo});

  @override
  State<_CantidadDialog> createState() => _CantidadDialogState();
}

class _CantidadDialogState extends State<_CantidadDialog> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = textoCantidad(widget.actual);
    _ctrl = TextEditingController(text: t)..selection = TextSelection(baseOffset: 0, extentOffset: t.length);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _guardar() {
    final v = leerCantidad(_ctrl.text);
    if (v == null) return setState(() => _error = 'Escribe una cantidad mayor que cero.');
    if (!widget.porKilo && v % 1 != 0) return setState(() => _error = 'Este producto se vende en unidades enteras.');
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: _ctrl,
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: widget.porKilo),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            hintText: 'Cantidad',
            suffixText: widget.porKilo ? 'kg' : null,
            errorText: _error,
            errorMaxLines: 3,
            filled: true,
            fillColor: Colors.grey.shade100,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
          onSubmitted: (_) => _guardar(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: _guardar,
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade600, foregroundColor: Colors.white),
            child: const Text('OK'),
          ),
        ],
      );
}
