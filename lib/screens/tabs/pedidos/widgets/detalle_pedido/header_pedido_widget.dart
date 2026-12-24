import 'package:flutter/material.dart';
import '../../helpers/estado_pago_helper.dart';
import 'pedido_estilo.dart';

/// Compact header of the order detail (design 2.7, General Manager 24 Dec 2026: "reduce the fixed space"):
/// one 52 pt row with a 36 pt avatar, the 17 pt name, the status, "Paso 1 de 5", ⋮ and ✕, and a 4 pt progress strip.
/// WhatsApp, PDF, Imprimir and "Ver historial" live in [AccionesPedidoWidget], at the top of the content.
class HeaderPedidoWidget extends StatelessWidget {
  final Map<String, dynamic> pedido;
  final String estadoPago;
  final VoidCallback onClose;
  final VoidCallback? onMenuTap;
  final VoidCallback? onClienteTap;

  const HeaderPedidoWidget({
    super.key,
    required this.pedido,
    required this.estadoPago,
    required this.onClose,
    this.onMenuTap,
    this.onClienteTap,
  });

  @override
  Widget build(BuildContext context) {
    final cliente = (pedido['cliente'] ?? 'Sin nombre').toString();
    final estado = (pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    final color = PedidoEstilo.colorEstado(estado);
    final paso = PedidoEstilo.paso(estado);

    return Container(
      color: PedidoEstilo.fondoEstado(estado),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 52,
          child: Row(children: [
            const SizedBox(width: 12),
            GestureDetector(
              onTap: onClienteTap,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: color.withOpacity(0.15), shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(cliente.isNotEmpty ? cliente[0].toUpperCase() : '?',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: onClienteTap,
                    child: Text(cliente,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta)),
                  ),
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                      child: Text(PedidoEstilo.nombreEstado(estado),
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                    if (paso > 0) ...[
                      const SizedBox(width: 6),
                      Text('Paso $paso de ${PedidoEstilo.pasos}',
                          style: const TextStyle(fontSize: 12, color: PedidoEstilo.gris)),
                    ],
                    if (estado == 'COMPLETADO') ...[
                      const SizedBox(width: 6),
                      Icon(EstadoPagoHelper.getIconoEstadoPago(estadoPago),
                          size: 14, color: EstadoPagoHelper.getColorEstadoPago(estadoPago)),
                    ],
                  ]),
                ],
              ),
            ),
            if (onMenuTap != null)
              IconButton(onPressed: onMenuTap, icon: const Icon(Icons.more_vert), tooltip: 'Más acciones'),
            IconButton(onPressed: onClose, icon: const Icon(Icons.close), tooltip: 'Cerrar'),
            const SizedBox(width: 4),
          ]),
        ),
        // Progress strip, 4 pt
        SizedBox(
          height: 4,
          child: Row(children: [
            for (var i = 1; i <= PedidoEstilo.pasos; i++) ...[
              if (i > 1) const SizedBox(width: 2),
              Expanded(child: Container(color: paso > 0 && i <= paso ? color : PedidoEstilo.borde)),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// First item of the content (scrolls away): the order's labels (B2B, Pre-venta, Tienda, Web B2B, who asked for it),
/// then WhatsApp, PDF and Imprimir, and "Ver historial" with what comes next.
class AccionesPedidoWidget extends StatelessWidget {
  final Map<String, dynamic> pedido;
  final VoidCallback? onWhatsAppTap;
  final VoidCallback? onPdfTap;
  final VoidCallback? onImprimirTap;
  final VoidCallback? onHistorialTap;

  const AccionesPedidoWidget({
    super.key,
    required this.pedido,
    this.onWhatsAppTap,
    this.onPdfTap,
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
    final estado = (pedido['estado'] ?? 'PENDIENTE').toString().toUpperCase();
    final origen = (pedido['origen'] ?? '').toString().toUpperCase();
    final tipo = (pedido['tipo'] ?? '').toString().toUpperCase();
    final negocioSolicitante = (pedido['negocioSolicitante'] ?? '').toString();
    final siguiente = PedidoEstilo.siguiente(estado);
    final etiquetas = <Widget>[
      if (tipo == 'PREVENTA')
        _etiqueta('PRE-VENTA', icono: Icons.coffee_rounded, color: const Color(0xFFE65100),
            fondo: const Color(0xFFFFF3E0), borde: const Color(0xFFE65100)),
      if (tipo == 'B2B') _etiqueta('B2B', icono: Icons.storefront, color: Colors.deepPurple.shade700, fondo: Colors.deepPurple.shade100),
      if (origen == 'TIENDA') _etiqueta('Tienda', icono: Icons.store, color: Colors.purple.shade700, fondo: Colors.purple.shade100),
      if (origen == 'WEB_B2B')
        _etiqueta('Web B2B', icono: Icons.language, color: Colors.teal.shade700, fondo: Colors.teal.shade50, borde: Colors.teal.shade200),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (etiquetas.isNotEmpty) ...[
        Wrap(spacing: 6, runSpacing: 4, children: etiquetas),
        const SizedBox(height: 8),
      ],
      if (tipo == 'B2B' && negocioSolicitante.isNotEmpty) ...[
        Row(children: [
          Icon(Icons.business, size: 13, color: Colors.deepPurple.shade400),
          const SizedBox(width: 4),
          Expanded(
            child: Text('Solicitado por: $negocioSolicitante',
                style: TextStyle(fontSize: 12, color: Colors.deepPurple.shade600, fontWeight: FontWeight.w500),
                overflow: TextOverflow.ellipsis),
          ),
        ]),
        const SizedBox(height: 8),
      ],
      Row(children: [
        if (onWhatsAppTap != null) ...[_accion(Icons.chat_outlined, 'WhatsApp', onWhatsAppTap), const SizedBox(width: 8)],
        if (onPdfTap != null) _accion(Icons.picture_as_pdf_outlined, 'PDF', onPdfTap),
        if (onImprimirTap != null) ...[const SizedBox(width: 8), _accion(Icons.print_outlined, 'Imprimir', onImprimirTap)],
      ]),
      Row(children: [
        Expanded(
          child: Text(siguiente != null ? 'Sigue: ${PedidoEstilo.nombreEstado(siguiente)}' : '',
              style: const TextStyle(fontSize: 13, color: PedidoEstilo.gris)),
        ),
        if (onHistorialTap != null) TextButton(onPressed: onHistorialTap, child: const Text('Ver historial')),
      ]),
    ]);
  }
}
