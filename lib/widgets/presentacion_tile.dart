import 'package:flutter/material.dart';
import '../services/api_service.dart';
import 'producto_estilo.dart';

/// One presentation in the product's list (design "Producto y presentaciones", 24 Dec 2026): photo, name,
/// price, stock and its labels, with an arrow. The whole row opens the presentation's edit screen.
/// The state (Predeterminada, Oculta en tienda) is said with text, not only with color.
class PresentacionFila extends StatelessWidget {
  const PresentacionFila({
    super.key,
    required this.presentacion,
    required this.onAbrir,
    this.simboloMoneda = 'S/',
    this.mostrarMolienda = true,
    this.ultima = false,
  });

  final Presentacion presentacion;
  final VoidCallback onAbrir;
  final String simboloMoneda;
  final bool mostrarMolienda;

  /// The last row has no line under it.
  final bool ultima;

  static const _molienda = {
    'ground': 'Molido',
    'whole': 'Grano',
    'green': 'Verde'
  };

  @override
  Widget build(BuildContext context) {
    final p = presentacion;
    final foto = (p.imageUrl != null && p.imageUrl!.isNotEmpty)
        ? p.imageUrl
        : (p.fotos.isNotEmpty ? p.fotos.first.url : null);
    final molienda = mostrarMolienda
        ? p.molienda.map((m) => _molienda[m] ?? m).join(', ')
        : '';
    final sinStock = p.stock <= 0;
    final grande = MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
    const estilo = TextStyle(
        fontSize: 16, fontWeight: FontWeight.w700, color: ProductoEstilo.tinta);
    final nombre = Text(p.etiqueta, style: estilo);
    final precio =
        Text('$simboloMoneda ${p.precio.toStringAsFixed(2)}', style: estilo);

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onAbrir,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
              border: ultima
                  ? null
                  : const Border(
                      bottom: BorderSide(color: ProductoEstilo.linea))),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: foto != null
                    ? Image.network(foto,
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const _SinFoto())
                    : const _SinFoto(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // With large text the price goes under the name so nothing is cut.
                    if (grande) ...[nombre, precio] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: nombre),
                          const SizedBox(width: 8),
                          precio
                        ],
                      ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          [
                            sinStock ? 'Sin stock' : '${p.stock} en stock',
                            if (molienda.isNotEmpty) molienda
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: sinStock
                                  ? ProductoEstilo.rojo
                                  : ProductoEstilo.gris),
                        ),
                        if (p.predeterminada)
                          const EtiquetaProducto('Predeterminada', verde: true),
                        if (!p.visible)
                          const EtiquetaProducto('Oculta en tienda'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded,
                  color: ProductoEstilo.gris),
            ],
          ),
        ),
      ),
    );
  }
}

class _SinFoto extends StatelessWidget {
  const _SinFoto();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 60,
      height: 60,
      color: ProductoEstilo.linea,
      child: const Icon(Icons.image_outlined, color: ProductoEstilo.gris),
    );
  }
}
