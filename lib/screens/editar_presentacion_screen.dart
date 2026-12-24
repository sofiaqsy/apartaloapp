import 'dart:io';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/presentacion_form.dart';
import '../widgets/presentacion_fotos.dart';
import '../widgets/producto_estilo.dart';

/// Full screen to create or edit one presentation (design "Producto y presentaciones", 24 Dec 2026).
/// Photos are saved as soon as they are added or removed; everything else is saved with the bottom button,
/// which only appears when something changed. Leaving with changes asks first; closing never saves.
/// Returns true when something was saved or deleted.
class EditarPresentacionScreen extends StatefulWidget {
  const EditarPresentacionScreen({
    super.key,
    required this.nombreProducto,
    required this.onGuardar,
    this.presentacion,
    this.stockManual = false,
    this.mostrarMolienda = true,
    this.simboloMoneda = 'S/',
    this.onEliminar,
    this.onSubirFoto,
    this.onQuitarFoto,
    this.actual,
  });

  final String nombreProducto;
  final Presentacion? presentacion; // null: a new presentation
  final bool stockManual;
  final bool mostrarMolienda;
  final String simboloMoneda;
  final Future<String?> Function(PresentacionDatos datos) onGuardar;

  /// null hides "Eliminar presentación" (a new one, or the only presentation of the product).
  final Future<String?> Function()? onEliminar;
  final Future<String?> Function(File archivo)? onSubirFoto;
  final Future<String?> Function(FotoPresentacion foto)? onQuitarFoto;

  /// The presentation as the product screen has it now (after a photo was added or removed).
  final Presentacion? Function()? actual;

  @override
  State<EditarPresentacionScreen> createState() =>
      _EditarPresentacionScreenState();
}

class _EditarPresentacionScreenState extends State<EditarPresentacionScreen> {
  bool _sucio = false;
  bool _eliminando = false;
  late List<FotoPresentacion> _fotos = widget.presentacion?.fotos ?? const [];

  String get _titulo => widget.presentacion?.etiqueta ?? 'Nueva presentación';

  void _refrescarFotos() {
    final p = widget.actual?.call();
    if (p != null && mounted) setState(() => _fotos = p.fotos);
  }

  Future<void> _salir() async {
    if (!_sucio) {
      Navigator.of(context).pop();
      return;
    }
    final seguir = await hojaConfirmarProducto(
      context,
      titulo: 'Tienes cambios sin guardar',
      texto: 'Si sales ahora, se perderán los cambios de $_titulo.',
      primero: 'Seguir editando',
      segundo: 'Salir sin guardar',
      segundoRojo: true,
    );
    if (seguir == false && mounted) Navigator.of(context).pop();
  }

  Future<void> _pedirEliminar() async {
    final si = await hojaConfirmarProducto(
      context,
      titulo: '¿Eliminar $_titulo?',
      texto:
          'Se borrarán su precio, stock y fotos. Esta acción no se puede deshacer.',
      primero: 'Sí, eliminar',
      segundo: 'Volver',
      primeroRojo: true,
    );
    if (si != true || !mounted) return;
    setState(() => _eliminando = true);
    final error = await widget.onEliminar!();
    if (!mounted) return;
    setState(() => _eliminando = false);
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<String?> _guardar(PresentacionDatos d) async {
    final error = await widget.onGuardar(d);
    if (error == null && mounted) Navigator.of(context).pop(true);
    return error;
  }

  Widget _fotosSeccion() {
    final p = widget.presentacion;
    if (p == null || widget.onSubirFoto == null) {
      return const SeccionProducto(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Fotos', style: ProductoEstilo.titulo),
            SizedBox(height: 6),
            Text('Crea la presentación para poder agregarle fotos.',
                style: ProductoEstilo.secundario),
          ],
        ),
      );
    }
    return SeccionProducto(
      child: PresentacionFotos(
        fotos: _fotos,
        max: ApiService.maxFotosPresentacion,
        onSubir: (archivo) async {
          final error = await widget.onSubirFoto!(archivo);
          if (error == null) _refrescarFotos();
          return error;
        },
        onQuitar: (foto) async {
          final error = await widget.onQuitarFoto!(foto);
          if (error == null) _refrescarFotos();
          return error;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_sucio,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        backgroundColor: ProductoEstilo.fondo,
        appBar: CabeceraProducto(
            titulo: _titulo, derecha: widget.nombreProducto, onVolver: _salir),
        body: PresentacionForm(
          presentacion: widget.presentacion,
          stockManual: widget.stockManual,
          mostrarMolienda: widget.mostrarMolienda,
          simboloMoneda: widget.simboloMoneda,
          barraFija: true,
          onSucio: (s) {
            if (mounted && s != _sucio) setState(() => _sucio = s);
          },
          encabezado: _fotosSeccion(),
          pie: widget.onEliminar == null
              ? null
              : TextButton.icon(
                  onPressed: _eliminando ? null : _pedirEliminar,
                  style: TextButton.styleFrom(
                    foregroundColor: ProductoEstilo.rojo,
                    minimumSize: const Size(0, 48),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  icon: _eliminando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.delete_outline_rounded),
                  label: const Text('Eliminar presentación'),
                ),
          onGuardar: _guardar,
        ),
      ),
    );
  }
}
