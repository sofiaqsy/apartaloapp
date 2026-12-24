import 'package:apartalo_app/widgets/cantidad_dialog.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:printing/printing.dart' show PdfPreview, PdfPreviewAction, Printing;
import '../../../../../services/api_service.dart';
import '../../../../../services/printer_service.dart';
import '../../../../../services/ultimo_registro.dart';
import '../../../../../providers/printer_provider.dart';
import '../../helpers/estado_pago_helper.dart';
import '../../helpers/producto_parser.dart';
import 'seccion_pago_widget.dart';
import '../../../../registrar_pago_comprobante_screen.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'editar_entrega_screen.dart';
import 'header_pedido_widget.dart';
import 'info_basica_widget.dart';
import 'lista_productos_widget.dart';
import 'pedido_estilo.dart';
import 'agregar_producto_screen.dart';
import '../../../../../services/pedido_pdf_service.dart';
import '../../../../detalle_cliente_screen.dart';

/// Widget principal del detalle de un pedido
/// Muestra toda la información del pedido y permite actualizaciones
class DetallePedidoSheet extends StatefulWidget {
  final Map<String, dynamic> pedido;
  final VoidCallback onActualizado;
  final String? businessName;

  const DetallePedidoSheet({
    super.key,
    required this.pedido,
    required this.onActualizado,
    this.businessName,
  });

  /// Opens the order detail as a full screen (General Manager, 24 Dec 2026: "make the detail of the pedido in a full
  /// window"). X closes it, and swiping right from the left edge too. Before, it was a bottom sheet at 92% height.
  static Future<void> abrir(
    BuildContext context, {
    required Map<String, dynamic> pedido,
    required VoidCallback onActualizado,
    String? businessName,
  }) =>
      Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => DetallePedidoSheet(pedido: Map<String, dynamic>.from(pedido), onActualizado: onActualizado, businessName: businessName),
      ));

  @override
  State<DetallePedidoSheet> createState() => _DetallePedidoSheetState();
}

class _DetallePedidoSheetState extends State<DetallePedidoSheet> {
  bool _actualizando = false;
  bool _subiendoEvidencia = false;
  late List<Map<String, dynamic>> _evidencias;
  late List<Map<String, dynamic>> _pagos;
  late String _estadoPago;
  late double _montoPagado;
  bool _datosAbiertos = false; // "Datos del pedido" se abre y se cierra
  final ImagePicker _picker = ImagePicker();

  // Productos enriquecidos con presentaciones
  List<Map<String, dynamic>>? _productosEnriquecidos;

  // Quién creó el pedido y por dónde (se pide al abrir; null en los pedidos de antes del 11 nov 2026)
  Map<String, dynamic>? _creadoPor;

  // Delivery data
  Map<String, dynamic>? _delivery;
  bool _loadingDelivery = false;
  bool _deliveryLoaded = false;

  @override
  void initState() {
    super.initState();
    UltimoRegistro.pedido(ApiService.businessId, widget.pedido); // para ofrecerlo al compartir un comprobante
    // Deduplicar por URL para evitar duplicados visuales en la carga inicial
    final rawEv = (widget.pedido['evidencias'] as List? ?? []).cast<Map<String, dynamic>>();
    final seenUrls = <String>{};
    _evidencias = rawEv.where((e) => seenUrls.add(e['url']?.toString() ?? '')).toList();
    _estadoPago = EstadoPagoHelper.determinarEstadoPago(widget.pedido);
    _montoPagado = (widget.pedido['montoPagado'] ?? 0).toDouble();
    final rawPagos = widget.pedido['pagos'];
    _pagos = rawPagos is List
        ? List<Map<String, dynamic>>.from(rawPagos.map((p) => Map<String, dynamic>.from(p as Map)))
        : [];

    // Diseño 24 dic 2026: una sola pantalla (sin pestañas PEDIDO / ENTREGA / PAGO); la entrega se pide al abrir.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _enriquecerProductos();
      _loadCreadoPor();
      _loadDelivery();
    });
  }

  // ==================== ENRIQUECIMIENTO DE PRESENTACIONES ====================

  List<Map<String, dynamic>> _parseBase() {
    final rawDetalle = widget.pedido['productosDetalle'];
    return (rawDetalle is List && rawDetalle.isNotEmpty)
        ? parseProductos(rawDetalle)
        : parseProductos(widget.pedido['productos']);
  }

  Future<void> _enriquecerProductos() async {
    final base = _parseBase();
    if (base.isEmpty) return;

    final enriquecidos = base.map((p) => Map<String, dynamic>.from(p)).toList();

    // Recopilar los codigos que necesitan enriquecerse:
    // - siempre si tiene presentacionId (para obtener molienda aunque unit ya esté seteado)
    // - si unit está vacío o es 'unidad' (para obtener label y molienda)
    final codigosNecesarios = <String>{};
    for (final p in enriquecidos) {
      final presentacionId = (p['presentacionId'] ?? '').toString().trim();
      final unit = (p['unit'] ?? '').toString().trim();
      final needsEnrich = presentacionId.isNotEmpty || unit.isEmpty || unit == 'unidad';
      if (!needsEnrich) continue;
      final codigo = (p['codigo'] ?? p['id'] ?? '').toString().trim();
      if (codigo.isNotEmpty) codigosNecesarios.add(codigo);
    }

    if (codigosNecesarios.isEmpty) {
      if (mounted) setState(() => _productosEnriquecidos = enriquecidos);
      return;
    }

    // Cargar todas las presentaciones en paralelo
    final resultados = await Future.wait(
      codigosNecesarios.map((c) => ApiService.getPresentaciones(c)),
    );
    final presMap = <String, List<Presentacion>>{};
    int idx = 0;
    for (final codigo in codigosNecesarios) {
      final r = resultados[idx++];
      presMap[codigo] = (r.isSuccess ? r.data?.presentaciones : null) ?? [];
    }

    for (int i = 0; i < enriquecidos.length; i++) {
      final p = enriquecidos[i];
      final presentacionId = (p['presentacionId'] ?? '').toString().trim();
      final unit = (p['unit'] ?? '').toString().trim();
      final needsEnrich = presentacionId.isNotEmpty || unit.isEmpty || unit == 'unidad';
      if (!needsEnrich) continue;

      final codigo = (p['codigo'] ?? p['id'] ?? '').toString().trim();
      final presentaciones = presMap[codigo] ?? [];
      if (presentaciones.isEmpty) continue;

      Presentacion? match;

      // 1. Por ID directo
      if (presentacionId.isNotEmpty) {
        try {
          match = presentaciones.firstWhere((pr) => pr.id == presentacionId);
        } catch (_) {}
      }
      // 2. Por precio
      if (match == null) {
        final precio = (p['precio'] as num?)?.toDouble() ?? 0.0;
        if (precio > 0) {
          try {
            match = presentaciones.firstWhere((pr) => (pr.precio - precio).abs() < 0.02);
          } catch (_) {}
        }
      }
      // 3. Una sola presentación
      match ??= presentaciones.length == 1 ? presentaciones.first : null;

      if (match != null) {
        enriquecidos[i] = {
          ...p,
          if (unit.isEmpty || unit == 'unidad') 'unit': match.etiqueta,
          'molienda': match.molienda,
          'porKilo': seVendePorKilo(match.unidad, match.contenido),
          if (match.imageUrl != null && match.imageUrl!.isNotEmpty) 'imageUrl': match.imageUrl,
        };
      }
    }

    if (mounted) setState(() => _productosEnriquecidos = enriquecidos);
  }

  // ==================== DELIVERY ====================

  Future<void> _loadCreadoPor() async {
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;
    final c = await ApiService.getOrigenPedido(pedidoId);
    if (mounted && c != null) setState(() => _creadoPor = c);
  }

  Future<void> _loadDelivery() async {
    if (_deliveryLoaded || _loadingDelivery) return;
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;
    setState(() => _loadingDelivery = true);
    final result = await ApiService.getDelivery(pedidoId);
    if (mounted) {
      setState(() {
        _delivery = result;
        _deliveryLoaded = true;
        _loadingDelivery = false;
      });
    }
  }

  // ==================== MÉTODOS DE ACTUALIZACIÓN ====================

  Future<void> _cambiarEstado(String nuevoEstado) async {
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;

    setState(() => _actualizando = true);
    final result = await ApiService.actualizarPedido(pedidoId: pedidoId, estado: nuevoEstado);
    setState(() => _actualizando = false);

    if (result.isSuccess) {
      // The detail stays open and shows the new state (GM, 24 Dec 2026); the list refreshes behind it.
      if (mounted) setState(() => widget.pedido['estado'] = nuevoEstado);
      widget.onActualizado();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Estado del pedido: ${PedidoEstilo.nombreEstado(nuevoEstado)}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } else if (mounted) {
      _mostrarErrorAccion(result.error ?? 'Error actualizando pedido', code: result.code);
    }
  }

  /// Muestra un dialog prominente cuando una acción está bloqueada (código conocido)
  /// o un snackbar rojo para errores genéricos.
  void _mostrarErrorAccion(String mensaje, {String? code}) {
    // Códigos conocidos que merecen un dialog explicativo
    const codigosDialog = {'PREVENTA_STATUS_LOCKED', 'STOCK_INSUFICIENTE'};
    final icono = <String, IconData>{
      'PREVENTA_STATUS_LOCKED': Icons.lock_clock,
      'STOCK_INSUFICIENTE': Icons.inventory_2_outlined,
    };
    final titulo = <String, String>{
      'PREVENTA_STATUS_LOCKED': 'Acción no permitida',
      'STOCK_INSUFICIENTE': 'Sin stock disponible',
    };

    if (code != null && codigosDialog.contains(code)) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(icono[code] ?? Icons.info_outline, color: Colors.orange, size: 36),
          title: Text(titulo[code] ?? 'No se puede realizar esta acción'),
          content: Text(mensaje, style: const TextStyle(fontSize: 14)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(mensaje),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  /// [esNuevoPago] = true → acumula el monto en el historial de pagos.
  /// [esNuevoPago] = false → reemplaza directamente (usado para revertir con monto:0).
  Future<void> _cambiarEstadoPago(
    String nuevoEstadoPago, {
    double? monto,
    bool? esNuevoPago,
  }) async {
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;

    final bool acumular = esNuevoPago ?? true;

    setState(() => _actualizando = true);

    final result = await ApiService.actualizarEstadoPago(
      pedidoId: pedidoId,
      estadoPago: nuevoEstadoPago,
      nuevoPago: acumular ? monto : null,
      montoPagado: acumular ? null : monto,
    );

    setState(() => _actualizando = false);

    if (result.isSuccess) {
      final data = result.data;
      setState(() {
        _estadoPago = (data?['estadoPago'] as String?) ?? nuevoEstadoPago;
        _montoPagado =
            (data?['montoPagado'] as num?)?.toDouble() ?? (acumular ? _montoPagado + (monto ?? 0) : monto ?? 0);
        if (data?['pagos'] != null) {
          _pagos = (data!['pagos'] as List).map((p) => Map<String, dynamic>.from(p as Map)).toList();
        } else if (acumular && monto != null && monto > 0) {
          _montoPagado += monto;
        } else if (!acumular && (monto ?? 0) == 0) {
          _pagos.clear();
        }
        if (data?['evidencias'] != null) {
          final rawEv = (data!['evidencias'] as List).cast<Map<String, dynamic>>();
          final seenUrls = <String>{};
          _evidencias = rawEv.where((e) => seenUrls.add(e['url']?.toString() ?? '')).toList();
        }
      });
      widget.onActualizado();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nuevoEstadoPago == EstadoPagoHelper.PAGADO
                  ? '✅ Pago completado'
                  : acumular
                      ? '✅ Abono registrado: S/ ${monto?.toStringAsFixed(2)}'
                      : 'Estado de pago actualizado',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: ${result.error}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// Registrar pago empezando por el comprobante: la foto se lee y el pago y su comprobante se guardan juntos.
  Future<void> _registrarPagoConComprobante() async {
    String? aviso;
    final guardado = await Navigator.of(context).push<bool>(CupertinoPageRoute(
      builder: (_) => RegistrarPagoComprobanteScreen(
        pedido: widget.pedido,
        montoPagado: _montoPagado,
        guardar: (monto, imagen, operacion) async {
          final (error, datos) = await registrarPagoPedido(
              pedido: widget.pedido,
              montoPagado: _montoPagado,
              pagosAntes: _pagos,
              monto: monto,
              imagen: imagen,
              operacion: operacion);
          if (error != null || datos == null) return error;
          if (!mounted) return null;
          setState(() {
            _estadoPago = (datos['estadoPago'] as String?) ?? _estadoPago;
            _montoPagado = (datos['montoPagado'] as num?)?.toDouble() ?? _montoPagado + monto;
            if (datos['pagos'] is List) {
              _pagos = (datos['pagos'] as List).map((p) => Map<String, dynamic>.from(p as Map)).toList();
            }
            if (datos['evidencias'] is List) {
              _evidencias = (datos['evidencias'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
            }
            final nueva = datos['evidenciaNueva'];
            if (nueva is Map && !_evidencias.any((e) => e['url'] == nueva['url']))
              _evidencias.add(Map<String, dynamic>.from(nueva));
          });
          widget.onActualizado();
          aviso = datos['sinComprobante'] == true
              ? 'Pago guardado. El comprobante no se unió: agrégalo con el + del pago.'
              : _estadoPago == EstadoPagoHelper.PAGADO
                  ? '✅ Pago completado'
                  : '✅ Abono registrado: S/ ${monto.toStringAsFixed(2)}';
          return null;
        },
      ),
    ));
    if (guardado == true && aviso != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(aviso!), backgroundColor: Colors.green));
    }
  }

  // ==================== ELIMINAR PAGO ====================

  Future<void> _eliminarPago(String pagoId) async {
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;

    setState(() => _actualizando = true);
    final result = await ApiService.eliminarPago(pedidoId: pedidoId, pagoId: pagoId);
    setState(() => _actualizando = false);

    if (result.isSuccess && result.data != null) {
      final data = result.data!;
      setState(() {
        _estadoPago = data['estadoPago']?.toString() ?? EstadoPagoHelper.PENDIENTE_PAGO;
        _montoPagado = (data['montoPagado'] as num?)?.toDouble() ?? 0.0;
        _pagos = (data['pagos'] as List? ?? []).map((p) => Map<String, dynamic>.from(p as Map)).toList();
        _evidencias = (data['evidencias'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
      widget.onActualizado();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pago eliminado correctamente'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: ${result.error}'), backgroundColor: Colors.red),
      );
    }
  }

  // ==================== MÉTODOS DE EVIDENCIAS ====================

  Future<void> _agregarEvidencia(ImageSource source, {String? paymentId}) async {
    try {
      final XFile? imagen = await _picker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (imagen == null) return;

      setState(() => _subiendoEvidencia = true);

      final result = await ApiService.uploadImage(File(imagen.path));

      if (result.isSuccess && result.data != null) {
        final nuevaEvidencia = {
          'url': result.data,
          'tipo': 'APP',
          'fecha': DateTime.now().toIso8601String(),
          'descripcion': 'Comprobante agregado desde la app',
          if (paymentId != null) 'paymentId': paymentId,
        };

        final pedidoId = widget.pedido['id']?.toString() ?? '';
        final saveResult = await ApiService.agregarEvidenciaPago(
          pedidoId: pedidoId,
          evidencia: nuevaEvidencia,
          paymentId: paymentId,
        );

        if (saveResult.isSuccess && saveResult.data != null) {
          // Usar el objeto retornado por la API (tiene `id` para poder eliminarlo)
          final evidenciaGuardada = saveResult.data!;
          setState(() {
            final url = evidenciaGuardada['url']?.toString() ?? '';
            if (url.isEmpty || !_evidencias.any((e) => e['url'] == url)) {
              _evidencias.add(evidenciaGuardada);
            }
          });
          widget.onActualizado();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('✅ Comprobante agregado correctamente'),
                backgroundColor: Colors.green,
              ),
            );
          }
        } else {
          _mostrarError('Error guardando: ${saveResult.error}');
        }
      } else {
        _mostrarError('Error subiendo imagen: ${result.error}');
      }
    } catch (e) {
      _mostrarError('Error: $e');
    } finally {
      if (mounted) setState(() => _subiendoEvidencia = false);
    }
  }

  void _mostrarError(String mensaje) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(mensaje),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _eliminarEvidencia(Map<String, dynamic> ev) async {
    final evidenciaId = ev['id']?.toString() ?? '';
    final url = ev['url']?.toString() ?? '';
    if (evidenciaId.isEmpty) {
      _mostrarError('No se puede eliminar: comprobante sin ID');
      return;
    }
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    final result = await ApiService.eliminarEvidenciaPago(
      pedidoId: pedidoId,
      evidenciaId: evidenciaId,
    );
    if (result.isSuccess) {
      // Intentar borrar el archivo de Storage (best-effort)
      if (url.contains('/storage/v1/object/public/farm-assets/')) {
        final storagePath = url.split('/storage/v1/object/public/farm-assets/').last;
        final businessId = ApiService.businessId;
        ApiService.eliminarArchivoStorage(businessId: businessId, storagePath: storagePath).catchError((_) {});
      }
      setState(() => _evidencias.removeWhere((e) => e['id']?.toString() == evidenciaId));
      widget.onActualizado();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('🗑️ Comprobante eliminado'), backgroundColor: Colors.orange),
        );
      }
    } else {
      _mostrarError('Error eliminando: ${result.error}');
    }
  }

  // ==================== CAMBIO DE ESTADO ====================

  void _mostrarConfirmacionCancelar() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('⚠️ Cancelar Pedido'),
        content: const Text(
          '¿Estás seguro de que deseas cancelar este pedido?\n\n'
          'Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('No, volver'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _cambiarEstado('CANCELADO');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Sí, cancelar'),
          ),
        ],
      ),
    );
  }

  // ==================== EDITAR PEDIDO ====================

  Future<void> _editarPedido() async {
    final ctrlDireccion = TextEditingController(text: widget.pedido['direccion']?.toString() ?? '');
    final ctrlObs = TextEditingController(text: widget.pedido['observaciones']?.toString() ?? '');

    final confirm = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Editar pedido', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              TextField(
                controller: ctrlDireccion,
                decoration: InputDecoration(
                  labelText: 'Dirección',
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrlObs,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Observaciones',
                  prefixIcon: const Icon(Icons.notes_outlined),
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Guardar cambios', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirm != true) return;

    final pedidoId = widget.pedido['id']?.toString() ?? '';
    final newDir = ctrlDireccion.text.trim();
    final newObs = ctrlObs.text.trim();

    setState(() => _actualizando = true);
    final result = await ApiService.actualizarPedido(
      pedidoId: pedidoId,
      direccion: newDir.isNotEmpty ? newDir : null,
      observaciones: newObs,
    );
    setState(() => _actualizando = false);

    if (result.isSuccess) {
      widget.onActualizado();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pedido actualizado'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: ${result.error}'), backgroundColor: Colors.red),
      );
    }
  }

  // ==================== MENÚ DE OPCIONES ====================

  void _mostrarMenuOpciones() {
    final estado = (widget.pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Título
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Text(
                'Acciones del Pedido',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade800,
                ),
              ),
            ),
            const Divider(),

            // Lista scrolleable de opciones
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Imprimir Ticket
                    _buildOpcionMenu(
                      icon: Icons.print,
                      titulo: 'Imprimir ticket',
                      subtitulo: 'Impresión térmica',
                      color: Colors.indigo,
                      onTap: () {
                        Navigator.pop(context);
                        _imprimirTicket();
                      },
                    ),

                    // Descargar PDF
                    _buildOpcionMenu(
                      icon: Icons.picture_as_pdf_outlined,
                      titulo: 'Descargar PDF',
                      subtitulo: 'Orden de pedido en PDF',
                      color: const Color(0xFF5C3317),
                      onTap: () {
                        Navigator.pop(context);
                        _descargarPdf();
                      },
                    ),

                    // Separador entre impresión y cambios de estado
                    if (!['ENTREGADO', 'COMPLETADO', 'CANCELADO'].contains(estado)) const Divider(),

                    // Editar pedido (solo PENDIENTE)
                    if (estado == 'PENDIENTE') ...[
                      _buildOpcionMenu(
                        icon: Icons.edit_outlined,
                        titulo: 'Editar pedido',
                        subtitulo: 'Modificar dirección u observaciones',
                        color: Colors.blueGrey,
                        onTap: () {
                          Navigator.pop(context);
                          _editarPedido();
                        },
                      ),
                      const Divider(),
                    ],

                    // Avance de estado — un paso a la vez
                    if (estado == 'PENDIENTE')
                      _buildOpcionMenu(
                        icon: Icons.check_circle_outline,
                        titulo: 'Confirmar pedido',
                        subtitulo: 'Pasar a estado Confirmado',
                        color: Colors.blue,
                        onTap: () {
                          Navigator.pop(context);
                          _cambiarEstado('CONFIRMADO');
                        },
                      ),
                    if (estado == 'CONFIRMADO')
                      _buildOpcionMenu(
                        icon: Icons.inventory_2_outlined,
                        titulo: 'Iniciar preparación',
                        subtitulo: 'Pasar a En Preparación',
                        color: Colors.orange,
                        onTap: () {
                          Navigator.pop(context);
                          _cambiarEstado('EN_PREPARACION');
                        },
                      ),
                    if (estado == 'EN_PREPARACION')
                      _buildOpcionMenu(
                        icon: Icons.local_shipping_outlined,
                        titulo: 'Marcar como Enviado',
                        subtitulo: 'Pedido en camino al cliente',
                        color: Colors.purple,
                        onTap: () {
                          Navigator.pop(context);
                          _cambiarEstado('ENVIADO');
                        },
                      ),
                    if (estado == 'ENVIADO')
                      _buildOpcionMenu(
                        icon: Icons.done_all,
                        titulo: 'Marcar como Entregado',
                        subtitulo: 'Cliente recibió el pedido',
                        color: Colors.green,
                        onTap: () {
                          Navigator.pop(context);
                          _cambiarEstado('ENTREGADO');
                        },
                      ),

                    // Cancelar pedido
                    if (!['ENTREGADO', 'COMPLETADO', 'CANCELADO'].contains(estado)) ...[
                      const Divider(),
                      _buildOpcionMenu(
                        icon: Icons.cancel_outlined,
                        titulo: 'Cancelar pedido',
                        subtitulo: 'Marcar como cancelado',
                        color: Colors.red,
                        onTap: () {
                          Navigator.pop(context);
                          _mostrarConfirmacionCancelar();
                        },
                      ),
                    ],

                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOpcionMenu({
    required IconData icon,
    required String titulo,
    required String subtitulo,
    required Color color,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: (enabled ? color : Colors.grey).withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: enabled ? color : Colors.grey,
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: enabled ? Colors.grey.shade800 : Colors.grey.shade400,
                      ),
                    ),
                    Text(
                      subtitulo,
                      style: TextStyle(
                        fontSize: 13,
                        color: enabled ? Colors.grey.shade600 : Colors.grey.shade400,
                      ),
                    ),
                  ],
                ),
              ),
              if (enabled)
                Icon(
                  Icons.arrow_forward_ios,
                  size: 16,
                  color: Colors.grey.shade400,
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== PDF ====================

  Future<void> _descargarPdf() async {
    final productos = _productosEnriquecidos ?? _parseBase();
    final pedidoId = widget.pedido['id']?.toString() ?? 'pedido';
    final pedido = widget.pedido;
    final bName = widget.businessName;

    if (!mounted) return;

    // Mostrar loader mientras se genera
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _PdfLoadingDialog(),
    );

    try {
      final bytes = await PedidoPdfService.generarBytes(
        pedido: pedido,
        productos: productos,
        businessName: bName,
      );
      if (!mounted) return;
      Navigator.of(context).pop(); // cerrar loader
      Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => _PdfPreviewPage(
            title: 'Pedido #$pedidoId',
            bytes: bytes,
            filename: 'pedido_$pedidoId.pdf',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop(); // cerrar loader
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error generando PDF: $e')),
      );
    }
  }

  // ==================== IMPRESIÓN ====================

  Future<void> _imprimirTicket() async {
    final printerProvider = Provider.of<PrinterProvider>(context, listen: false);

    // Verificar si hay impresora conectada
    if (!printerProvider.isConnected) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('⚠️ No hay impresora conectada'),
            action: SnackBarAction(
              label: 'Configurar',
              onPressed: () {
                // Navegar a configuración de impresora
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Ve a Configuración > Impresora para conectar'),
                  ),
                );
              },
            ),
          ),
        );
      }
      return;
    }

    // Preparar datos del pedido
    try {
      final pedidoId = widget.pedido['id']?.toString() ?? 'SIN-ID';

      // El pedido mapeado tiene 'fecha' y 'hora' ya formateados.
      // Como fallback usamos tracking.creadoEn (ISO UTC) o DateTime.now().
      String fecha = widget.pedido['fecha']?.toString() ?? '';
      String hora = widget.pedido['hora']?.toString() ?? '';
      if (fecha.isEmpty || hora.isEmpty) {
        final rawDate = (widget.pedido['tracking'] as Map<String, dynamic>?)?['creadoEn']?.toString() ??
            widget.pedido['fechaCreacion']?.toString();
        final dt = rawDate != null ? DateTime.tryParse(rawDate)?.toLocal() : null;
        if (dt != null) {
          fecha = DateFormat('dd/MM/yyyy').format(dt);
          hora = DateFormat('HH:mm').format(dt);
        } else {
          final now = DateTime.now();
          fecha = DateFormat('dd/MM/yyyy').format(now);
          hora = DateFormat('HH:mm').format(now);
        }
      }

      final cliente = widget.pedido['cliente']?.toString() ?? 'Sin nombre';
      final telefono = widget.pedido['whatsapp']?.toString() ?? 'Sin teléfono';
      final direccion = widget.pedido['direccion']?.toString() ?? '';
      final total = (widget.pedido['total'] ?? 0).toDouble();

      // Procesar productos — preferir productosDetalle (lista enriquecida)
      String productosStr;
      final detalle = widget.pedido['productosDetalle'];
      final productos = widget.pedido['productos'];
      if (detalle is List && detalle.isNotEmpty) {
        productosStr = jsonEncode(detalle);
      } else if (productos is List) {
        productosStr = jsonEncode(productos);
      } else if (productos is String) {
        productosStr = productos;
      } else {
        productosStr = '[]';
      }

      final pedidoPrint = PedidoPrint(
        id: pedidoId,
        fecha: fecha,
        hora: hora,
        cliente: cliente,
        telefono: telefono,
        direccion: direccion,
        productos: productosStr,
        total: total,
        departamento: widget.pedido['departamento']?.toString(),
        ciudad: widget.pedido['ciudad']?.toString(),
        businessWhatsapp: widget.businessName,
        businessId: ApiService.businessId,
      );

      // Mostrar indicador de carga
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                ),
                SizedBox(width: 12),
                Text('🖨️ Imprimiendo ticket...'),
              ],
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }

      // Imprimir
      final resultado = await printerProvider.printPedido(
        pedidoPrint,
        widget.businessName ?? 'Fincas',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              resultado ? '✅ Ticket impreso correctamente' : '❌ Error al imprimir ticket',
            ),
            backgroundColor: resultado ? Colors.green : Colors.red,
          ),
        );
      }
    } catch (e) {
      print('[IMPRESIÓN] Error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // ==================== WHATSAPP ====================

  String _generarMensajeSugerido() {
    final cliente = widget.pedido['cliente'] ?? 'cliente';
    final pedidoId = widget.pedido['id'] ?? '';
    final estado = (widget.pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    final total = (widget.pedido['total'] ?? 0).toDouble();

    // Mensajes según el estado del pedido y pago
    if (estado == 'COMPLETADO') {
      if (_estadoPago == EstadoPagoHelper.PENDIENTE_PAGO) {
        final diasSinPago = EstadoPagoHelper.calcularDiasSinPago(widget.pedido);
        if (diasSinPago > 7) {
          return 'Hola $cliente! \n\n'
              'Esperamos que hayas recibido tu pedido en buen estado. \n\n'
              'Te recordamos que aún tienes un *pago pendiente* de S/ ${total.toStringAsFixed(2)}.\n\n'
              'Gracias!';
        } else {
          return 'Hola $cliente! \n\n'
              'Tu pedido ya fue entregado. ¿Todo llegó bien? n\n'
              'Te recordamos que el pago pendiente es de S/ ${total.toStringAsFixed(2)}.\n\n'
              'Gracias!';
        }
      } else if (_estadoPago == EstadoPagoHelper.PARCIAL) {
        final pendiente = total - _montoPagado;
        return 'Hola $cliente! \n\n'
            'Sobre tu pedido *$pedidoId*:\n\n'
            'Total: S/ ${total.toStringAsFixed(2)}\n'
            'Pagado: S/ ${_montoPagado.toStringAsFixed(2)}\n'
            'Pendiente: S/ ${pendiente.toStringAsFixed(2)}\n\n'
            '¿Cuándo podrías completar el pago? \n\n'
            'Gracias!';
      } else {
        return 'Hola $cliente! \n\n'
            '¡Gracias por tu compra! \n\n'
            'Tu pedido ya fue entregado y el pago está completo. \n\n'
            '¿Todo llegó en perfectas condiciones? Cuéntanos tu experiencia!';
      }
    } else if (estado == 'PENDIENTE') {
      return 'Hola $cliente!\n\n'
          'Hemos recibido tu pedido por un total de S/ ${total.toStringAsFixed(2)}.\n\n'
          'Te avisaremos cuando esté listo. ¡Gracias por tu preferencia!';
    } else if (estado == 'CONFIRMADO') {
      return 'Hola $cliente!\n\n'
          '✅ Tu pedido *$pedidoId* ha sido confirmado.\n\n'
          'Total: S/ ${total.toStringAsFixed(2)}\n\n'
          'En breve comenzamos la preparación. ¡Gracias!';
    } else if (estado == 'EN_PREPARACION') {
      return 'Hola $cliente!\n\n'
          '📦 Tu pedido *$pedidoId* está en preparación.\n\n'
          'Te avisaremos cuando esté listo para envío. ¡Gracias!';
    } else if (estado == 'ENVIADO') {
      return 'Hola $cliente!\n\n'
          '🚚 ¡Tu pedido *$pedidoId* ya está en camino!\n\n'
          'Total: S/ ${total.toStringAsFixed(2)}\n\n'
          'Pronto llegará a su destino. Cualquier consulta, estamos aquí. 😊';
    } else if (estado == 'ENTREGADO') {
      return 'Hola $cliente!\n\n'
          '✅ Tu pedido *$pedidoId* ha sido entregado.\n\n'
          'Total a pagar: S/ ${total.toStringAsFixed(2)}\n\n'
          '¿Todo llegó en perfectas condiciones? ¡Gracias por tu compra!';
    } else if (estado == 'CANCELADO') {
      return 'Hola $cliente! \n\n'
          'Lamentamos informarte que tu pedido fue cancelado.\n\n'
          '¿Hay algo en lo que podamos ayudarte? Estamos para servirte.';
    } else {
      return 'Hola $cliente! \n\n'
          'Sobre tu pedido *$pedidoId*:\n\n'
          'Total: S/ ${total.toStringAsFixed(2)}\n\n'
          '¿En qué podemos ayudarte?';
    }
  }

  Future<void> _abrirWhatsApp({String? mensaje}) async {
    final whatsapp = (widget.pedido['whatsapp'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');

    if (whatsapp.isEmpty) {
      _mostrarError('No hay número de WhatsApp');
      return;
    }

    final mensajeFinal = mensaje ?? _generarMensajeSugerido();
    final url = 'https://wa.me/$whatsapp?text=${Uri.encodeComponent(mensajeFinal)}';
    final uri = Uri.parse(url);

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _mostrarError('No se pudo abrir WhatsApp');
    }
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final productos = _productosEnriquecidos ?? _parseBase();
    final estado = (widget.pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    final total = (widget.pedido['total'] ?? 0).toDouble();
    final whatsapp = (widget.pedido['whatsapp'] ?? '').toString();
    final tieneWhatsApp = whatsapp.isNotEmpty && whatsapp != '000000000';

    // Full screen: dark status bar icons on the light header; text buttons in the design's blue.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Theme(
        data: Theme.of(context).copyWith(
          textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: PedidoEstilo.azul)),
        ),
        child: Scaffold(
          backgroundColor: PedidoEstilo.fondo,
          resizeToAvoidBottomInset: true,
          body: Column(
            children: [
              // Header: nombre, estado, ⋮, X; WhatsApp, PDF, Imprimir; avance y "Ver historial"
              Container(
                color: PedidoEstilo.fondoEstado(estado),
                padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
                child: HeaderPedidoWidget(
                  pedido: widget.pedido,
                  estadoPago: _estadoPago,
                  onClose: () => Navigator.pop(context),
                  onMenuTap: _mostrarMenuOpciones,
                  onClienteTap: _abrirCliente,
                ),
              ),

              // Una sola pantalla: Productos, Entrega, Pago, Observaciones, Datos del pedido
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // WhatsApp, PDF, Imprimir and Ver historial: first in the content, they scroll away.
                      AccionesPedidoWidget(
                        pedido: widget.pedido,
                        onPdfTap: _descargarPdf,
                        onImprimirTap: _imprimirTicket,
                        onWhatsAppTap: tieneWhatsApp ? _abrirWhatsApp : null,
                        onHistorialTap: _abrirHistorial,
                      ),
                      const SizedBox(height: 4),
                      _seccionProductos(productos, estado),
                      if (estado != 'CANCELADO') ...[
                        const SizedBox(height: 12),
                        // Disponibilidad de stock: quitada del detalle (General Manager, 24 dic 2026: "remove disponibilidad de stock").
                        _buildTabEntrega(),
                      ],
                      const SizedBox(height: 12),
                      _seccionPago(total, estado, tieneWhatsApp),
                      const SizedBox(height: 12),
                      _seccionObservaciones(estado),
                      const SizedBox(height: 12),
                      _seccionDatos(),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // The bar is the Scaffold's bottom bar, so messages (floating) show above it and never cover
          // "Marcar como enviado" (GM, 24 Dec 2026).
          bottomNavigationBar: _barraInferior(estado, total, tieneWhatsApp),
        ),
      ),
    );
  }

  void _abrirCliente() {
    final clienteId = widget.pedido['clienteId'];
    final clienteData = clienteId != null
        ? {'id': clienteId.toString()}
        : {
            'id': 'guest',
            'nombreResponsable': widget.pedido['cliente'] ?? '',
            'whatsapp': widget.pedido['whatsapp'] ?? '',
            'telefono': widget.pedido['whatsapp'] ?? '',
            'email': widget.pedido['email'] ?? '',
            'direccionEnvio': widget.pedido['direccion'] ?? '',
            'distritoEnvio': widget.pedido['ciudad'] ?? '',
            'departamentoEnvio': widget.pedido['departamento'] ?? '',
            'referencia': widget.pedido['referencia'] ?? '',
            'tipoEnvio': widget.pedido['tipoEntrega'] ?? 'LOCAL',
            'totalPedidos': 1,
            'totalComprado': widget.pedido['total'] ?? 0,
            'ultimaCompra': widget.pedido['fecha'] ?? '',
            'estado': 'INVITADO',
            'notas': 'Cliente sin cuenta',
          };
    Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DetalleClienteScreen(cliente: clienteData),
        ));
  }

  /// "Historial de estados" (antes se abría dentro de la información del pedido).
  void _abrirHistorial() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(
                    child: Text('Historial de estados',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta))),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Cerrar'),
              ]),
              const SizedBox(height: 8),
              InfoBasicaWidget(pedido: widget.pedido, creadoPor: _creadoPor, soloHistorial: true),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _seccionProductos(List<Map<String, dynamic>> productos, String estado) {
    final unidades = productos.fold<num>(0, (a, p) => a + ((p['cantidad'] as num?) ?? 1));
    final editable = estado == 'PENDIENTE';
    return TarjetaPedido(
      icono: Icons.inventory_2_outlined,
      titulo: 'Productos',
      etiqueta: Text('${textoCantidad(unidades)} ${unidades == 1 ? 'unidad' : 'unidades'}',
          style: const TextStyle(fontSize: 14, color: PedidoEstilo.gris)),
      child: Column(children: [
        ListaProductosWidget(
          productos: productos,
          editable: editable,
          onEditTap: editable ? _editarProducto : null,
          conTitulo: false,
        ),
        // Agregar producto (design 2.7, General Manager 24 Dec 2026): only while the order is pending.
        if (editable) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _agregarProducto,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Agregar producto'),
              style: OutlinedButton.styleFrom(
                foregroundColor: PedidoEstilo.azul,
                minimumSize: const Size(0, 48),
                side: const BorderSide(color: PedidoEstilo.azul),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Future<void> _agregarProducto() async {
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    if (pedidoId.isEmpty) return;
    final agregado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => AgregarProductoScreen(pedidoId: pedidoId)),
    );
    if (agregado != true || !mounted) return;
    // The server has the new lines and totals: read the order again.
    final nuevo = await ApiService.getPedido(pedidoId);
    if (!mounted) return;
    if (nuevo != null) {
      setState(() {
        for (final k in ['productos', 'productosDetalle', 'total', 'subtotal', 'costoEnvio', 'descuento']) {
          if (nuevo.containsKey(k)) widget.pedido[k] = nuevo[k];
        }
        _productosEnriquecidos = null;
      });
      _enriquecerProductos();
    }
    widget.onActualizado();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Producto agregado'), duration: Duration(seconds: 2)),
    );
  }

  Widget _seccionPago(double total, String estado, bool tieneWhatsApp) {
    final etiqueta = switch (_estadoPago.toUpperCase()) {
      'PAGADO' => etiquetaPedido('PAGADO', PedidoEstilo.verde),
      'PARCIAL' => etiquetaPedido('PAGO PARCIAL', const Color(0xFFB86E00)),
      'NO_APLICA' => etiquetaPedido('NO APLICA', PedidoEstilo.gris),
      _ => etiquetaPedido('POR COBRAR', PedidoEstilo.rojo),
    };
    return TarjetaPedido(
      icono: Icons.credit_card_outlined,
      titulo: 'Pago',
      etiqueta: etiqueta,
      child: Column(children: [
        _buildResumenCostos(total),
        if (estado != 'CANCELADO') ...[
          const SizedBox(height: 16),
          SeccionPagoWidget(
            pedido: widget.pedido,
            estadoPago: _estadoPago,
            montoPagado: _montoPagado,
            pagos: _pagos,
            evidencias: _evidencias,
            actualizando: _actualizando,
            subiendoEvidencia: _subiendoEvidencia,
            onCambiarEstadoPago: _cambiarEstadoPago,
            onAgregarComprobante: _agregarEvidencia,
            onEliminarPago: _eliminarPago,
            onEliminarEvidencia: _eliminarEvidencia,
            onRegistrarPago: _registrarPagoConComprobante,
          ),
          // The WhatsApp message button is no longer repeated here: it is the WhatsApp button at the top
          // (General Manager, 24 Dec 2026), the same message.
        ],
      ]),
    );
  }

  Widget _seccionObservaciones(String estado) {
    final obs = (widget.pedido['observaciones'] ?? '').toString().trim();
    // Se editan con "Editar pedido", como antes (solo mientras está pendiente).
    final editable = estado == 'PENDIENTE';
    return TarjetaPedido(
      icono: Icons.notes_outlined,
      titulo: 'Observaciones',
      accion: editable
          ? TextButton.icon(
              onPressed: _editarPedido,
              icon: Icon(obs.isEmpty ? Icons.add : Icons.edit_outlined, size: 18),
              label: Text(obs.isEmpty ? 'Agregar' : 'Editar'),
            )
          : null,
      child: Text(obs.isEmpty ? 'Sin observaciones' : obs,
          style: TextStyle(fontSize: 15, color: obs.isEmpty ? PedidoEstilo.gris : PedidoEstilo.tinta)),
    );
  }

  Widget _seccionDatos() => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PedidoEstilo.borde),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _datosAbiertos = !_datosAbiertos),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(children: [
                const Icon(Icons.info_outline, size: 20, color: PedidoEstilo.azul),
                const SizedBox(width: 8),
                const Expanded(
                    child: Text('Datos del pedido',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta))),
                Icon(_datosAbiertos ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: PedidoEstilo.azul),
              ]),
            ),
          ),
          if (_datosAbiertos)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: InfoBasicaWidget(
                pedido: widget.pedido,
                creadoPor: _creadoPor,
                conObservaciones: false,
                conHistorial: false,
              ),
            ),
        ]),
      );

  /// Barra de abajo: lo que falta cobrar y el paso siguiente (los mismos pasos del menu ⋮).
  Widget _barraInferior(String estado, double total, bool tieneWhatsApp) {
    final falta = (total - _montoPagado).clamp(0, double.infinity).toDouble();
    final pagado = _estadoPago.toUpperCase() == 'PAGADO' || _estadoPago.toUpperCase() == 'NO_APLICA';
    final texto = estado == 'CANCELADO'
        ? 'Total'
        : pagado
            ? 'Total · Pagado'
            : _montoPagado > 0
                ? 'Falta S/ ${falta.toStringAsFixed(2)}'
                : 'Total por cobrar';
    final accion = PedidoEstilo.accion(estado);
    final siguiente = PedidoEstilo.siguiente(estado);
    final terminado = estado == 'ENTREGADO' || estado == 'COMPLETADO';

    Widget? boton;
    if (estado == 'CANCELADO') {
      boton = const Text('Pedido cancelado',
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600));
    } else if (accion != null && siguiente != null) {
      boton = _botonBarra(accion, _actualizando ? null : () => _confirmarAvance(estado, siguiente, falta, pagado));
    } else if (terminado && tieneWhatsApp) {
      boton = _botonBarra('Enviar mensaje', _abrirWhatsApp);
    }

    return Container(
      // 8 pt above the button and 20 pt below, the iPhone's safe area included (design 2.7, 24 Dec 2026).
      padding: const EdgeInsets.fromLTRB(20, 8, 16, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [PedidoEstilo.azul, PedidoEstilo.azulOscuro]),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(texto, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            Text('S/ ${total.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
        ),
        if (boton != null) boton,
      ]),
    );
  }

  Widget _botonBarra(String texto, VoidCallback? onTap) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: PedidoEstilo.azul,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: _actualizando
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(texto),
      );

  /// Confirma el paso siguiente antes de cambiar el estado (el mismo cambio que hace el menu ⋮).
  void _confirmarAvance(String estado, String siguiente, double falta, bool pagado) {
    final cliente = (widget.pedido['cliente'] ?? 'el cliente').toString();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(PedidoEstilo.accion(estado) ?? '',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta))),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close), tooltip: 'Cerrar'),
            ]),
            Text(
                'El pedido de $cliente pasa de ${PedidoEstilo.nombreEstado(estado)} a ${PedidoEstilo.nombreEstado(siguiente)}.',
                style: const TextStyle(fontSize: 15, color: PedidoEstilo.tinta)),
            if (!pagado && falta > 0) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(12)),
                child: Text('Todavía falta cobrar S/ ${falta.toStringAsFixed(2)}.',
                    style: const TextStyle(fontSize: 14, color: Color(0xFF8A5300))),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _cambiarEstado(siguiente);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: PedidoEstilo.azul,
                  minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                child: Text(PedidoEstilo.accion(estado) ?? ''),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _abrirEditarEntrega(String pedidoId) async {
    final r = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => EditarEntregaScreen(pedidoId: pedidoId)),
    );
    if (r == null || !mounted) return;
    final actual = Map<String, dynamic>.from(r['actual'] as Map? ?? {});
    final ag = actual['agencia'] is Map ? Map<String, dynamic>.from(actual['agencia'] as Map) : null;
    setState(() {
      final oldCosto = ((widget.pedido['costoEnvio'] ?? 0) as num).toDouble();
      final oldTotal = ((widget.pedido['total'] ?? 0) as num).toDouble();
      final nuevo = ((actual['costoEnvio'] ?? oldCosto) as num).toDouble();
      widget.pedido['tipoEnvio'] = actual['tipo'] ?? widget.pedido['tipoEnvio'];
      widget.pedido['tipoEntrega'] = widget.pedido['tipoEnvio'];
      widget.pedido['empresaEnvio'] = actual['courier'] ?? '';
      widget.pedido['agenciaEnvio'] = ag?['nombre'] ?? '';
      widget.pedido['agenciaDireccion'] = ag?['direccion'] ?? '';
      widget.pedido['agenciaCiudad'] =
          [ag?['distrito'], ag?['departamento']].where((e) => (e ?? '').toString().isNotEmpty).join(', ');
      widget.pedido['costoEnvio'] = nuevo;
      widget.pedido['total'] = oldTotal - oldCosto + nuevo;
      _delivery = null; // the order's own data is now the newest
    });
    widget.onActualizado();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Entrega guardada'), duration: Duration(seconds: 2)),
    );
  }

  Widget _buildTabEntrega() {
    // ── Preferir datos de la hoja Delivery, fallback al pedido ──────────────
    final d = _delivery; // puede ser null si aún no cargó o no tiene registro

    final tipoEnvio = (d?['tipoEnvio'] ?? widget.pedido['tipoEnvio'] ?? '').toString().toUpperCase();
    final empresaEnvio = (d?['empresaEnvio'] ?? widget.pedido['empresaEnvio'] ?? '').toString();
    // Agencia elegida en Editar entrega (24 Dec 2026)
    final agenciaEnvio = (widget.pedido['agenciaEnvio'] ?? '').toString();
    final agenciaDireccion = (widget.pedido['agenciaDireccion'] ?? '').toString();
    final agenciaCiudad = (widget.pedido['agenciaCiudad'] ?? '').toString();
    final estadoPedido = (widget.pedido['estado'] ?? '').toString().toUpperCase();
    final puedeEditar = !['COMPLETADO', 'CANCELADO', 'ENTREGADO'].contains(estadoPedido);
    final estadoDel = (d?['estadoDelivery'] ?? '').toString();

    // Origen
    final origenNombre = (d?['origenNombre'] ?? widget.businessName ?? ApiService.businessName).toString();
    final origenDireccion = (d?['origenDireccion'] ?? ApiService.businessDireccion).toString();
    final origenCiudad = (d?['origenCiudad'] ?? ApiService.businessCiudad).toString();

    // Destino — para recojo en tienda (pickup) usar pickupName/pickupAddress
    final destinoNombre = ([
              d?['destinoNombre'],
              widget.pedido['pickupName'],
              widget.pedido['cliente'],
            ].firstWhere((v) => v != null && v.toString().isNotEmpty, orElse: () => '') ??
            '')
        .toString();
    final destinoReferencia = (d?['referencia'] ?? widget.pedido['referencia'] ?? '').toString();
    // Use delivery record value only when non-empty, fallback to order's shipping address fields
    final destinoDireccion = ([
              d?['destinoDireccion'],
              widget.pedido['pickupAddress'],
              widget.pedido['direccion'],
            ].firstWhere((v) => v != null && v.toString().isNotEmpty, orElse: () => '') ??
            '')
        .toString();
    final destinoCiudad = ([
              d?['destinoCiudad'],
              widget.pedido['pickupCiudad'],
              [widget.pedido['ciudad'] ?? '', widget.pedido['departamento'] ?? '']
                  .where((e) => e.isNotEmpty)
                  .join(', '),
            ].firstWhere((v) => v != null && v.toString().isNotEmpty, orElse: () => '') ??
            '')
        .toString();

    final pedidoId = widget.pedido['id']?.toString() ?? '';
    final bizId =
        widget.pedido['businessId']?.toString() ?? widget.pedido['negocioId']?.toString() ?? ApiService.businessId;
    final trackUrl = 'https://apartalo-core-9d633cdb9e1a.herokuapp.com/track/$bizId/$pedidoId';
    final hasTrack = pedidoId.isNotEmpty && bizId.isNotEmpty;

    // Cargando delivery por primera vez
    if (_loadingDelivery) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Column(
      children: [
        // ── Información de entrega ──
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header con tipo de envío y estado delivery
              Row(children: [
                const Icon(Icons.local_shipping_outlined, size: 20, color: PedidoEstilo.azul),
                const SizedBox(width: 8),
                const Text('Entrega',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: PedidoEstilo.tinta)),
                if (tipoEnvio.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  etiquetaPedido(tipoEnvio, _colorTipoEnvio(tipoEnvio)),
                ],
                const Spacer(),
                if (puedeEditar && pedidoId.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _abrirEditarEntrega(pedidoId),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Editar'),
                  ),
              ]),

              // Estado delivery
              if (estadoDel.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _colorEstadoDelivery(estadoDel).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _colorEstadoDelivery(estadoDel).withOpacity(0.3)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_iconEstadoDelivery(estadoDel), size: 12, color: _colorEstadoDelivery(estadoDel)),
                    const SizedBox(width: 5),
                    Text(estadoDel.replaceAll('_', ' '),
                        style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700, color: _colorEstadoDelivery(estadoDel))),
                  ]),
                ),
              ],

              const SizedBox(height: 14),
              Divider(height: 1, color: Colors.grey.shade100),
              const SizedBox(height: 14),

              // ── ORIGEN (negocio) ──
              _routeBlock(
                icon: Icons.store_outlined,
                iconColor: Colors.blue.shade600,
                bgColor: Colors.blue.shade50,
                label: 'ORIGEN',
                name: origenNombre,
                addr: origenDireccion,
                city: origenCiudad,
              ),

              // Conector visual (solo para LOCAL y NACIONAL)
              if (tipoEnvio != 'SEDE') ...[
                Padding(
                  padding: const EdgeInsets.only(left: 19),
                  child: Container(width: 2, height: 20, color: Colors.grey.shade200),
                ),
              ],

              // ── DESTINO ──
              if (tipoEnvio == 'SEDE')
                _routeBlock(
                  icon: Icons.store_mall_directory_outlined,
                  iconColor: Colors.teal.shade600,
                  bgColor: Colors.teal.shade50,
                  label: 'PUNTO DE RECOJO',
                  name: destinoNombre.isNotEmpty
                      ? destinoNombre
                      : (destinoDireccion.isNotEmpty ? destinoDireccion : 'Sin dirección'),
                  addr: '',
                  city: destinoCiudad,
                )
              else if (tipoEnvio == 'NACIONAL')
                _routeBlock(
                  icon: Icons.local_shipping_outlined,
                  iconColor: Colors.purple.shade600,
                  bgColor: Colors.purple.shade50,
                  label: 'AGENCIA COURIER',
                  name: agenciaEnvio.isNotEmpty
                      ? '${empresaEnvio.isNotEmpty ? '$empresaEnvio · ' : ''}$agenciaEnvio'
                      : (empresaEnvio.isNotEmpty
                          ? empresaEnvio
                          : (destinoNombre.isNotEmpty ? destinoNombre : 'Courier')),
                  addr: agenciaEnvio.isNotEmpty ? agenciaDireccion : destinoDireccion,
                  city: agenciaEnvio.isNotEmpty ? agenciaCiudad : destinoCiudad,
                )
              else
                _routeBlock(
                  icon: Icons.pin_drop_outlined,
                  iconColor: Colors.green.shade600,
                  bgColor: Colors.green.shade50,
                  label: 'DESTINO',
                  name: destinoNombre.isNotEmpty
                      ? destinoNombre
                      : (destinoDireccion.isNotEmpty ? destinoDireccion : 'Sin dirección'),
                  addr: destinoNombre.isNotEmpty ? destinoDireccion : '',
                  city: destinoCiudad,
                ),

              // ── Referencia del destino ──
              if (destinoReferencia.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 14, color: Colors.grey.shade500),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          destinoReferencia,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // ── Seguimiento para el cliente (diseño 24 dic 2026: abre una hoja con el QR, el link y Abrir página) ──
              if (hasTrack) ...[
                const SizedBox(height: 12),
                Material(
                  color: PedidoEstilo.fondo,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _abrirSeguimiento(trackUrl),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: Row(children: [
                        Icon(Icons.qr_code_2_rounded, size: 20, color: PedidoEstilo.tinta),
                        SizedBox(width: 10),
                        Expanded(
                            child: Text('Seguimiento para el cliente',
                                style:
                                    TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: PedidoEstilo.tinta))),
                        Icon(Icons.chevron_right, color: PedidoEstilo.gris),
                      ]),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// La hoja "Seguimiento para el cliente": el mismo QR, link y botón Abrir página de antes.
  void _abrirSeguimiento(String trackUrl) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.qr_code_2_rounded, size: 18, color: Colors.grey.shade700),
                const SizedBox(width: 8),
                Text('Seguimiento del pedido',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Colors.grey.shade800)),
              ]),
              const SizedBox(height: 4),
              Text('El cliente puede escanear este QR para ver el estado en tiempo real.',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
              const SizedBox(height: 14),

              // QR + info lateral
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // QR code
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: QrImageView(
                      data: trackUrl,
                      version: QrVersions.auto,
                      size: 110,
                      padding: const EdgeInsets.all(8),
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 14),

                  // URL + botón abrir
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Link de seguimiento',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(trackUrl,
                            style: TextStyle(fontSize: 10, color: Colors.grey.shade600, height: 1.4),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: () async {
                            final uri = Uri.parse(trackUrl);
                            if (await canLaunchUrl(uri)) {
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade600,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.open_in_new, size: 14, color: Colors.white),
                                const SizedBox(width: 6),
                                const Text('Abrir página',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editarProducto(Map<String, dynamic> producto) async {
    final nombre = producto['nombre'] ?? '';
    double cantidad = (producto['cantidad'] as num?)?.toDouble() ?? 1;
    final porKilo = producto['porKilo'] == true || producto['unit'] == 'kg';
    final precio = (producto['precio'] as num?)?.toDouble() ?? 0.0;
    final grindActual = (producto['grind'] ?? '').toString();
    String? grindSeleccionado = grindActual.isNotEmpty ? grindActual : null;

    final moliendaRaw = producto['molienda'];
    final opcionesGrind =
        moliendaRaw is List ? moliendaRaw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList() : <String>[];

    String _grindLabel(String g) => switch (g) {
          'ground' => 'Molido',
          'whole' => 'Grano',
          'green' => 'Verde',
          _ => g,
        };

    bool _saving = false;

    final confirmar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Container(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(nombre,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
                Text('S/ ${precio.toStringAsFixed(2)} c/u',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500)),
                const SizedBox(height: 20),

                // Cantidad
                Text('Cantidad',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _stepBtn(
                      icon: Icons.remove,
                      onTap: cantidad > 1 ? () => setS(() => cantidad = redondearCantidad(cantidad - 1)) : null,
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () async {
                        final v =
                            await pedirCantidad(ctx, titulo: nombre.toString(), actual: cantidad, porKilo: porKilo);
                        if (v != null) setS(() => cantidad = v);
                      },
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 56),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(porKilo ? '${textoCantidad(cantidad)} kg' : textoCantidad(cantidad),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.blue.shade700)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _stepBtn(
                      icon: Icons.add,
                      onTap: () => setS(() => cantidad++),
                    ),
                    const Spacer(),
                    Text(
                      'S/ ${(precio * cantidad).toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green.shade700),
                    ),
                  ],
                ),

                // Grind (si hay opciones)
                if (opcionesGrind.length > 1) ...[
                  const SizedBox(height: 20),
                  Text('Tipo de proceso',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.grey.shade700)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: opcionesGrind.map((g) {
                      final sel = grindSeleccionado == g;
                      return GestureDetector(
                        onTap: () => setS(() => grindSeleccionado = g),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: sel ? Colors.brown.shade600 : Colors.brown.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: sel ? Colors.brown.shade600 : Colors.brown.shade200,
                            ),
                          ),
                          child: Text(_grindLabel(g),
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, color: sel ? Colors.white : Colors.brown.shade700)),
                        ),
                      );
                    }).toList(),
                  ),
                ],

                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving ? null : () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Guardar cambios', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmar != true) return;

    // Actualizar localmente y llamar API
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    final presentacionId = (producto['presentacionId'] ?? '').toString();
    final codigo = (producto['codigo'] ?? producto['id'] ?? '').toString();

    final res = await ApiService.actualizarItemPedido(
      pedidoId: pedidoId,
      presentacionId: presentacionId.isNotEmpty ? presentacionId : null,
      codigo: codigo,
      cantidad: cantidad,
      grind: grindSeleccionado,
    );

    if (!mounted) return;

    if (res.isSuccess) {
      // Actualizar localmente
      setState(() {
        final idx = _productosEnriquecidos?.indexWhere(
          (p) =>
              p == producto || (p['presentacionId'] == producto['presentacionId'] && p['codigo'] == producto['codigo']),
        );
        if (idx != null && idx >= 0 && _productosEnriquecidos != null) {
          final nuevoPrecio = precio;
          _productosEnriquecidos![idx] = {
            ..._productosEnriquecidos![idx],
            'cantidad': cantidad,
            'subtotal': nuevoPrecio * cantidad,
            if (grindSeleccionado != null) 'grind': grindSeleccionado,
          };
          // Recalcular total del pedido localmente
          final nuevoSubtotal =
              _productosEnriquecidos!.fold(0.0, (s, p) => s + ((p['subtotal'] as num?)?.toDouble() ?? 0));
          final costoEnvio = (widget.pedido['costoEnvio'] ?? 0).toDouble();
          // El descuento se mantiene (7 dic 2026), nunca más que los productos.
          final descuento = (widget.pedido['descuento'] as num? ?? 0).toDouble();
          widget.pedido['total'] = nuevoSubtotal + costoEnvio - (descuento < nuevoSubtotal ? descuento : nuevoSubtotal);
        }
      });
      widget.onActualizado();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.error ?? 'Error actualizando producto'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _stepBtn({required IconData icon, VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: onTap != null ? Colors.blue.shade50 : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: onTap != null ? Colors.blue.shade200 : Colors.grey.shade200),
          ),
          child: Icon(icon, size: 20, color: onTap != null ? Colors.blue.shade700 : Colors.grey.shade400),
        ),
      );

  Widget _buildResumenCostos(double total) {
    final costoEnvio = (widget.pedido['costoEnvio'] ?? 0).toDouble();
    // El descuento del pedido (General Manager, 7 dic 2026: "add the info about the discount"): total = subtotal +
    // delivery - descuento. Antes el subtotal se calculaba como total - delivery y el descuento no se veía.
    final descuento = (widget.pedido['descuento'] as num? ?? 0).toDouble();
    final cupon = '${widget.pedido['cupon'] ?? ''}'.trim();
    final subtotal = total - costoEnvio + descuento;
    return Column(
      children: [
        // Subtotal — línea discreta
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            Text('Subtotal', style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
            const Spacer(),
            Text('S/ ${subtotal.toStringAsFixed(2)}', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
          ]),
        ),
        // Descuento: información, una línea discreta como el subtotal (no es un botón).
        if (descuento > 0) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Icon(Icons.sell_outlined, size: 14, color: Colors.green.shade700),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  cupon.isNotEmpty
                      ? 'Descuento · cupón $cupon'
                      : subtotal > 0
                          ? 'Descuento · ${(100 * descuento / subtotal).toStringAsFixed((100 * descuento / subtotal) % 1 == 0 ? 0 : 1)}%'
                          : 'Descuento',
                  style: TextStyle(fontSize: 13, color: Colors.green.shade800),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('- S/ ${descuento.toStringAsFixed(2)}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.green.shade800)),
            ]),
          ),
        ],
        const SizedBox(height: 8),

        // Delivery: se toca para cambiar el costo (como antes); diseño 24 dic 2026: una línea con lápiz
        InkWell(
          onTap: _editarCostoDelivery,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(children: [
              Text('Delivery', style: TextStyle(fontSize: 13, color: Colors.grey.shade500)),
              const Spacer(),
              Text('S/ ${costoEnvio.toStringAsFixed(2)}', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
              const SizedBox(width: 8),
              const Icon(Icons.edit_outlined, size: 16, color: PedidoEstilo.azul),
            ]),
          ),
        ),
        const Divider(height: 16, color: PedidoEstilo.borde),

        // Total: información, una línea en negrita (no una caja que parezca botón)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            const Text('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta)),
            const Spacer(),
            Text('S/ ${total.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta)),
          ]),
        ),
      ],
    );
  }

  Widget _buildCostoDeliveryRow() {
    final costoEnvio = (widget.pedido['costoEnvio'] ?? 0).toDouble();
    return Row(
      children: [
        Icon(Icons.local_shipping_outlined, size: 16, color: Colors.grey.shade500),
        const SizedBox(width: 8),
        Text('Costo de delivery',
            style: TextStyle(fontSize: 13, color: Colors.grey.shade700, fontWeight: FontWeight.w500)),
        const Spacer(),
        Text(
          'S/ ${costoEnvio.toStringAsFixed(2)}',
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: costoEnvio > 0 ? Colors.blue.shade700 : Colors.grey.shade400),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _editarCostoDelivery,
          child: Icon(Icons.edit_outlined, size: 16, color: Colors.blue.shade400),
        ),
      ],
    );
  }

  Future<void> _editarCostoDelivery() async {
    final costoActual = (widget.pedido['costoEnvio'] ?? 0).toDouble();
    final ctrl = TextEditingController(text: costoActual > 0 ? costoActual.toStringAsFixed(2) : '');
    final resultado = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Icon(Icons.local_shipping_outlined, color: Colors.blue.shade600),
          const SizedBox(width: 8),
          const Text('Costo de delivery', style: TextStyle(fontSize: 15)),
        ]),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            prefixText: 'S/ ',
            hintText: '0.00',
            filled: true,
            fillColor: Colors.grey.shade100,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
          onSubmitted: (_) => Navigator.pop(ctx, double.tryParse(ctrl.text) ?? 0),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text) ?? 0),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade600, foregroundColor: Colors.white),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (resultado == null) return;
    final pedidoId = widget.pedido['id']?.toString() ?? '';
    final res = await ApiService.actualizarCostoEnvio(pedidoId: pedidoId, costoEnvio: resultado);
    if (!mounted) return;
    if (res.isSuccess) {
      setState(() {
        final oldCosto = (widget.pedido['costoEnvio'] ?? 0).toDouble();
        final oldTotal = (widget.pedido['total'] ?? 0).toDouble();
        widget.pedido['costoEnvio'] = resultado;
        widget.pedido['total'] = oldTotal - oldCosto + resultado;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Delivery actualizado: S/ ${resultado.toStringAsFixed(2)}'),
          backgroundColor: Colors.green.shade600,
          duration: const Duration(seconds: 2),
        ),
      );
      widget.onActualizado();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(res.error ?? 'Error'), backgroundColor: Colors.red));
    }
  }

  Color _colorEstadoDelivery(String estado) {
    switch (estado.toUpperCase()) {
      case 'INACTIVO':
        return Colors.grey.shade500;
      case 'DISPONIBLE':
        return Colors.orange.shade600;
      case 'ASIGNADO':
        return Colors.blue.shade600;
      case 'EN_CAMINO':
        return Colors.indigo.shade600;
      case 'ENTREGADO':
        return Colors.green.shade600;
      case 'CANCELADO':
        return Colors.red.shade600;
      default:
        return Colors.grey.shade500;
    }
  }

  IconData _iconEstadoDelivery(String estado) {
    switch (estado.toUpperCase()) {
      case 'INACTIVO':
        return Icons.pause_circle_outline;
      case 'DISPONIBLE':
        return Icons.check_circle_outline;
      case 'ASIGNADO':
        return Icons.person_pin_circle_outlined;
      case 'EN_CAMINO':
        return Icons.directions_bike_outlined;
      case 'ENTREGADO':
        return Icons.done_all;
      case 'CANCELADO':
        return Icons.cancel_outlined;
      default:
        return Icons.help_outline;
    }
  }

  Color _colorTipoEnvio(String tipo) {
    switch (tipo) {
      case 'LOCAL':
        return Colors.blue.shade600;
      case 'NACIONAL':
        return Colors.purple.shade600;
      case 'SEDE':
        return Colors.teal.shade600;
      default:
        return Colors.grey.shade600;
    }
  }

  IconData _iconTipoEnvio(String tipo) {
    switch (tipo) {
      case 'LOCAL':
        return Icons.home_outlined;
      case 'NACIONAL':
        return Icons.local_shipping_outlined;
      case 'SEDE':
        return Icons.store_mall_directory_outlined;
      default:
        return Icons.help_outline;
    }
  }

  Widget _routeBlock({
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String label,
    required String name,
    required String addr,
    required String city,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 9, fontWeight: FontWeight.w700, color: Colors.grey.shade500, letterSpacing: .8)),
              const SizedBox(height: 2),
              Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF111111))),
              if (addr.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(addr, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ],
              if (city.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(city, style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
              ],
              const SizedBox(height: 4),
            ],
          ),
        ),
      ],
    );
  }

  // NUEVO: Widget del botón de WhatsApp
  Widget _buildBotonWhatsApp() {
    final estado = (widget.pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    Color colorBoton = Colors.green;
    IconData iconoBoton = Icons.chat;
    String textoBoton = 'Enviar mensaje';

    // Personalizar según el estado
    if (estado == 'COMPLETADO' && _estadoPago != EstadoPagoHelper.PAGADO) {
      colorBoton = Colors.orange;
      iconoBoton = Icons.payment;
      textoBoton = 'Recordar pago';

      final diasSinPago = EstadoPagoHelper.calcularDiasSinPago(widget.pedido);
      if (diasSinPago > 7) {
        colorBoton = Colors.red;
        textoBoton = 'Recordar pago urgente';
      }
    } else if (estado == 'PENDIENTE') {
      colorBoton = Colors.blue;
      iconoBoton = Icons.check_circle;
      textoBoton = 'Confirmar pedido';
    } else if (estado == 'CONFIRMADO') {
      colorBoton = Colors.purple;
      iconoBoton = Icons.schedule;
      textoBoton = 'Actualizar estado';
    } else if (estado == 'ENVIADO') {
      colorBoton = Colors.teal;
      iconoBoton = Icons.local_shipping;
      textoBoton = 'Seguimiento envío';
    }

    return Material(
      color: colorBoton.withOpacity(0.1),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => _abrirWhatsApp(),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorBoton,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  iconoBoton,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      textoBoton,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorBoton.withOpacity(0.9),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'WhatsApp al cliente',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: colorBoton.withOpacity(0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Dialog de carga mientras se genera el PDF ─────────────────────────────────
class _PdfLoadingDialog extends StatelessWidget {
  const _PdfLoadingDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 20),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 48,
              height: 48,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF5C3317)),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Generando PDF...',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Esto solo tarda un momento',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Pantalla de previsualización del PDF ────────────────────────────────────
class _PdfPreviewPage extends StatefulWidget {
  final String title;
  final Uint8List bytes;
  final String filename;

  const _PdfPreviewPage({
    required this.title,
    required this.bytes,
    required this.filename,
  });

  @override
  State<_PdfPreviewPage> createState() => _PdfPreviewPageState();
}

class _PdfPreviewPageState extends State<_PdfPreviewPage> {
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await Printing.sharePdf(bytes: widget.bytes, filename: widget.filename);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: Text(widget.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF2D1A0E))),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Color(0xFF5C3317)),
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Colors.grey.shade200),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _sharing
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF5C3317)),
                      ),
                    ),
                  )
                : IconButton(
                    icon: const Icon(Icons.share_rounded, color: Color(0xFF5C3317)),
                    onPressed: _share,
                  ),
          ),
        ],
      ),
      body: PdfPreview(
        build: (_) => Future.value(widget.bytes),
        allowSharing: false,
        allowPrinting: false,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        initialPageFormat: PdfPageFormat.a4,
        pdfPreviewPageDecoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
      ),
    );
  }
}
