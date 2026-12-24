import 'package:flutter/material.dart';
import '../../helpers/estado_pago_helper.dart';
import 'pedido_estilo.dart';

/// Header del pedido (diseño "Fincas · Pedidos", 2 · Detalle según el estado, 24 dic 2026):
/// avatar, nombre (abre el cliente), estado y fecha, etiquetas (B2B, Pre-venta, Tienda, Web B2B, pago),
/// ⋮ y X; debajo WhatsApp, PDF e Imprimir; y el avance del pedido con "Ver historial".
class HeaderPedidoWidget extends StatelessWidget {
  final Map<String, dynamic> pedido;
  final String estadoPago;
  final VoidCallback onClose;
  final VoidCallback? onMenuTap;
  final VoidCallback? onPdfTap;
  final VoidCallback? onClienteTap;
  final VoidCallback? onWhatsAppTap;
  final VoidCallback? onImprimirTap;
  final VoidCallback? onHistorialTap;

  const HeaderPedidoWidget({
    super.key,
    required this.pedido,
    required this.estadoPago,
    required this.onClose,
    this.onMenuTap,
    this.onPdfTap,
    this.onClienteTap,
    this.onWhatsAppTap,
    this.onImprimirTap,
    this.onHistorialTap,
  });

  Widget _etiqueta(String texto, {IconData? icono, required Color color, required Color fondo, Color? borde}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: fondo,
          borderRadius: BorderRadius.circular(8),
          border: borde != null ? Border.all(color: borde) : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icono != null) ...[Icon(icono, size: 12, color: color), const SizedBox(width: 4)],
          Text(texto, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _accion(IconData icono, String texto, VoidCallback? onTap) => Expanded(
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icono, size: 18),
          label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(
            foregroundColor: PedidoEstilo.tinta,
            backgroundColor: Colors.white,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            side: const BorderSide(color: PedidoEstilo.borde),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cliente = (pedido['cliente'] ?? 'Sin nombre').toString();
    final estado = (pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    final origen = (pedido['origen'] ?? '').toString().toUpperCase();
    final esTipo = (pedido['tipo'] ?? '').toString().toUpperCase();
    final esB2B = esTipo == 'B2B';
    final esPreventa = esTipo == 'PREVENTA';
    final negocioSolicitante = (pedido['negocioSolicitante'] ?? '').toString();
    final color = PedidoEstilo.colorEstado(estado);
    final fecha = [pedido['fecha'], pedido['hora']].where((e) => (e ?? '').toString().isNotEmpty).join(', ');
    final paso = PedidoEstilo.paso(estado);
    final siguiente = PedidoEstilo.siguiente(estado);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      decoration: BoxDecoration(
        color: PedidoEstilo.fondoEstado(estado),
        border: const Border(bottom: BorderSide(color: PedidoEstilo.borde)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: onClienteTap,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: color.withOpacity(0.15), shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Text(cliente.isNotEmpty ? cliente[0].toUpperCase() : '?',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: onClienteTap,
                      child: Text(cliente,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: PedidoEstilo.tinta,
                            decoration: onClienteTap != null ? TextDecoration.underline : null,
                            decorationColor: PedidoEstilo.borde,
                          ),
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _etiqueta(PedidoEstilo.nombreEstado(estado), color: Colors.white, fondo: color),
                        if (fecha.isNotEmpty) Text(fecha, style: const TextStyle(fontSize: 13, color: PedidoEstilo.gris)),
                        if (esPreventa)
                          _etiqueta('PRE-VENTA', icono: Icons.coffee_rounded, color: const Color(0xFFE65100),
                              fondo: const Color(0xFFFFF3E0), borde: const Color(0xFFE65100)),
                        if (esB2B)
                          _etiqueta('B2B', icono: Icons.storefront, color: Colors.deepPurple.shade700, fondo: Colors.deepPurple.shade100),
                        if (origen == 'TIENDA')
                          _etiqueta('Tienda', icono: Icons.store, color: Colors.purple.shade700, fondo: Colors.purple.shade100),
                        if (origen == 'WEB_B2B')
                          _etiqueta('Web B2B', icono: Icons.language, color: Colors.teal.shade700,
                              fondo: Colors.teal.shade50, borde: Colors.teal.shade200),
                        if (estado == 'COMPLETADO')
                          Icon(EstadoPagoHelper.getIconoEstadoPago(estadoPago),
                              size: 16, color: EstadoPagoHelper.getColorEstadoPago(estadoPago)),
                      ],
                    ),
                    if (esB2B && negocioSolicitante.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(children: [
                        Icon(Icons.business, size: 13, color: Colors.deepPurple.shade400),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text('Solicitado por: $negocioSolicitante',
                              style: TextStyle(fontSize: 12, color: Colors.deepPurple.shade600, fontWeight: FontWeight.w500),
                              overflow: TextOverflow.ellipsis),
                        ),
                      ]),
                    ],
                  ],
                ),
              ),
              if (onMenuTap != null)
                IconButton(onPressed: onMenuTap, icon: const Icon(Icons.more_vert), tooltip: 'Más acciones'),
              IconButton(onPressed: onClose, icon: const Icon(Icons.close), tooltip: 'Cerrar'),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(children: [
              if (onWhatsAppTap != null) ...[_accion(Icons.chat_outlined, 'WhatsApp', onWhatsAppTap), const SizedBox(width: 8)],
              if (onPdfTap != null) _accion(Icons.picture_as_pdf_outlined, 'PDF', onPdfTap),
              if (onImprimirTap != null) ...[const SizedBox(width: 8), _accion(Icons.print_outlined, 'Imprimir', onImprimirTap)],
            ]),
          ),
          if (paso > 0) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(children: [
                for (var i = 1; i <= PedidoEstilo.pasos; i++) ...[
                  if (i > 1) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: i <= paso ? color : PedidoEstilo.borde,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ],
          Row(children: [
            Expanded(
              child: Text(
                paso > 0
                    ? 'Paso $paso de ${PedidoEstilo.pasos}${siguiente != null ? ' · Sigue: ${PedidoEstilo.nombreEstado(siguiente)}' : ''}'
                    : '',
                style: const TextStyle(fontSize: 13, color: PedidoEstilo.gris),
              ),
            ),
            if (onHistorialTap != null) TextButton(onPressed: onHistorialTap, child: const Text('Ver historial')),
          ]),
        ],
      ),
    );
  }
}
