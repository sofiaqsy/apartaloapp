import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../../services/api_service.dart';
import '../../../../../widgets/cantidad_dialog.dart';
import 'pedido_estilo.dart';

/// "Agregar producto" (design 2.7 and 3.2, General Manager 24 Dec 2026): search the catalog, choose how many of each
/// presentation with − and +, then "Agregar N productos". Only for a pending order; the server sets each price.
/// Full screen with an X; closing never saves. Returns true when something was added.
class AgregarProductoScreen extends StatefulWidget {
  const AgregarProductoScreen({super.key, required this.pedidoId});
  final String pedidoId;

  @override
  State<AgregarProductoScreen> createState() => _AgregarProductoScreenState();
}

class _Linea {
  _Linea(this.producto, this.presentacion, this.grind);
  final Map<String, dynamic> producto;
  final Presentacion? presentacion;
  final String? grind;

  String get key => '${producto['codigo']}|${presentacion?.id ?? ''}|${grind ?? ''}';
  String get nombreProducto => (producto['nombre'] ?? '').toString();
  String get nombre => presentacion != null ? '$nombreProducto – ${presentacion!.etiqueta}' : nombreProducto;
  double get precio => presentacion?.precio ?? ((producto['precio'] ?? 0) as num).toDouble();
  bool get porKilo => seVendePorKilo(presentacion?.unidad, presentacion?.contenido);
}

class _AgregarProductoScreenState extends State<AgregarProductoScreen> {
  final _buscar = TextEditingController();
  final _scroll = ScrollController();
  final List<_Linea> _lineas = [];
  final Map<String, double> _cantidades = {};
  final Map<String, _Linea> _elegidas = {};
  Timer? _espera;
  int _pagina = 1;
  bool _cargando = false;
  bool _hayMas = true;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _cargar();
    });
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alBuscar(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), () {
      setState(() {
        _lineas.clear();
        _pagina = 1;
        _hayMas = true;
      });
      _cargar();
    });
  }

  Future<void> _cargar() async {
    if (_cargando || !_hayMas) return;
    setState(() => _cargando = true);
    final q = _buscar.text.trim();
    final r = await ApiService.getProductos(estado: 'ACTIVO', buscar: q.isEmpty ? null : q, pagina: _pagina, limite: 20);
    if (!mounted) return;
    if (q != _buscar.text.trim()) {
      setState(() => _cargando = false);
      return; // an older search
    }
    final productos = r.isSuccess ? r.data!.productos : <Map<String, dynamic>>[];
    final nuevas = <_Linea>[];
    for (final p in productos) {
      final pres = (p['presentaciones'] as List<dynamic>? ?? [])
          .map((pp) => Presentacion.fromMap(Map<String, dynamic>.from(pp as Map)))
          .where((x) => x.id.isNotEmpty)
          .toList();
      if (pres.isEmpty) {
        nuevas.add(_Linea(p, null, null));
      } else {
        for (final x in pres) {
          if (x.molienda.length > 1) {
            for (final g in x.molienda) {
              nuevas.add(_Linea(p, x, g));
            }
          } else {
            nuevas.add(_Linea(p, x, x.molienda.isNotEmpty ? x.molienda.first : null));
          }
        }
      }
    }
    setState(() {
      _lineas.addAll(nuevas);
      _pagina++;
      _hayMas = r.isSuccess && productos.length >= 20;
      _cargando = false;
    });
  }

  void _cambiar(_Linea l, double delta) {
    setState(() {
      final n = ((_cantidades[l.key] ?? 0) + delta).clamp(0, 99999).toDouble();
      _poner(l, n);
    });
  }

  void _poner(_Linea l, double n) {
    if (n <= 0) {
      _cantidades.remove(l.key);
      _elegidas.remove(l.key);
    } else {
      _cantidades[l.key] = n;
      _elegidas[l.key] = l;
    }
  }

  Future<void> _escribir(_Linea l) async {
    final n = await pedirCantidad(context, titulo: l.nombre, actual: _cantidades[l.key] ?? 1, porKilo: l.porKilo);
    if (n == null || !mounted) return;
    setState(() => _poner(l, n));
  }

  Future<void> _guardar() async {
    if (_elegidas.isEmpty) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    for (final l in _elegidas.values.toList()) {
      final cantidad = _cantidades[l.key] ?? 0;
      final r = await ApiService.agregarItemPedido(
              pedidoId: widget.pedidoId,
              productoId: (l.producto['codigo'] ?? '').toString(),
              presentacionId: l.presentacion?.id,
              cantidad: cantidad,
              grind: l.grind,
              nombre: l.nombre,
            );
      if (!mounted) return;
      if (!r.isSuccess) {
        setState(() {
          _guardando = false;
          _error = r.error ?? 'No se pudo agregar ${l.nombre}.';
        });
        return; // what was added stays added; the rest is still chosen
      }
      setState(() {
        _cantidades.remove(l.key);
        _elegidas.remove(l.key);
      });
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  String _grindTexto(String g) => switch (g) {
        'ground' => 'Molido',
        'whole' => 'Grano',
        'green' => 'Verde',
        _ => g,
      };

  Widget _fila(_Linea l) {
    final n = _cantidades[l.key] ?? 0;
    final img = [l.presentacion?.imageUrl, l.producto['imagenUrl'], l.producto['imageUrl']]
        .map((e) => (e ?? '').toString())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: PedidoEstilo.borde))),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 52,
            height: 52,
            child: img.isNotEmpty
                ? CachedNetworkImage(imageUrl: img, fit: BoxFit.cover, errorWidget: (_, __, ___) => _sinFoto())
                : _sinFoto(),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.nombreProducto,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: PedidoEstilo.tinta),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              [
                if (l.presentacion != null) l.presentacion!.etiqueta,
                if (l.grind != null) _grindTexto(l.grind!),
                'S/ ${l.precio.toStringAsFixed(2)}',
              ].join(' · '),
              style: const TextStyle(fontSize: 13, color: PedidoEstilo.gris),
            ),
          ]),
        ),
        if (n > 0) ...[
          IconButton(onPressed: () => _cambiar(l, -1), icon: const Icon(Icons.remove_circle_outline), tooltip: 'Quitar uno'),
          GestureDetector(
            onTap: () => _escribir(l),
            child: Text(textoCantidad(n), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ],
        IconButton(
          onPressed: () => _cambiar(l, 1),
          icon: const Icon(Icons.add_circle, color: PedidoEstilo.azul),
          tooltip: 'Agregar uno',
        ),
      ]),
    );
  }

  Widget _sinFoto() => Container(color: PedidoEstilo.fondo, child: const Icon(Icons.local_florist_outlined, color: PedidoEstilo.gris));

  @override
  Widget build(BuildContext context) {
    final total = _elegidas.length;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: PedidoEstilo.tinta,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('Agregar producto', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _buscar,
              onChanged: _alBuscar,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buscar producto',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (_) {
                FocusScope.of(context).unfocus();
                return false;
              },
              child: _lineas.isEmpty && !_cargando
                  ? const Center(child: Text('No hay productos con ese nombre.', style: TextStyle(color: PedidoEstilo.gris)))
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _lineas.length + (_cargando ? 1 : 0),
                      itemBuilder: (_, i) => i >= _lineas.length
                          ? const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : _fila(_lineas[i]),
                    ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_error != null) ...[
                  Text(_error!, style: const TextStyle(color: PedidoEstilo.rojo, fontSize: 14)),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: total == 0 || _guardando ? null : _guardar,
                    style: FilledButton.styleFrom(
                      backgroundColor: PedidoEstilo.azul,
                      minimumSize: const Size(0, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    child: _guardando
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(total == 0
                            ? 'Elige productos'
                            : 'Agregar $total ${total == 1 ? 'producto' : 'productos'}'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
