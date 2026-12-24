import 'package:flutter/material.dart';

/// Colores y pasos del detalle del pedido, del diseño "Fincas · Pedidos" (General Manager, 24 dic 2026).
class PedidoEstilo {
  static const azul = Color(0xFF2B5FB0);
  static const azulOscuro = Color(0xFF1F3F7A);
  static const azulClaro = Color(0xFFE6F2FC);
  static const tinta = Color(0xFF1C1C1E);
  static const gris = Color(0xFF666A70);
  static const borde = Color(0xFFE3E7EC);
  static const fondo = Color(0xFFF4F5F7);
  static const verde = Color(0xFF3F8235);
  static const rojo = Color(0xFFB03024);

  /// Pendiente → Confirmado → En preparación → Enviado → Entregado.
  static const orden = ['PENDIENTE', 'CONFIRMADO', 'EN_PREPARACION', 'ENVIADO', 'ENTREGADO'];
  static int get pasos => orden.length;

  /// 1..5; 0 when cancelled. Completado counts as the last step.
  static int paso(String estado) {
    if (estado == 'COMPLETADO') return pasos;
    if (estado == 'LISTO') return 3;
    final i = orden.indexOf(estado);
    return i < 0 ? 0 : i + 1;
  }

  static String? siguiente(String estado) {
    final i = orden.indexOf(estado);
    return i >= 0 && i < orden.length - 1 ? orden[i + 1] : null;
  }

  /// The button that moves the order one step (the same steps as before in the ⋮ menu).
  static String? accion(String estado) => const {
        'PENDIENTE': 'Confirmar pedido',
        'CONFIRMADO': 'Iniciar preparación',
        'EN_PREPARACION': 'Marcar como enviado',
        'ENVIADO': 'Marcar como entregado',
      }[estado];

  static String nombreEstado(String estado) => const {
        'PENDIENTE': 'Pendiente',
        'CONFIRMADO': 'Confirmado',
        'EN_PREPARACION': 'En preparación',
        'LISTO': 'Listo',
        'ENVIADO': 'Enviado',
        'ENTREGADO': 'Entregado',
        'COMPLETADO': 'Completado',
        'CANCELADO': 'Cancelado',
      }[estado] ??
      estado;

  static Color colorEstado(String estado) {
    switch (estado) {
      case 'PENDIENTE':
        return const Color(0xFFD9822B);
      case 'CONFIRMADO':
        return azul;
      case 'EN_PREPARACION':
      case 'LISTO':
        return const Color(0xFFB86E00);
      case 'ENVIADO':
        return const Color(0xFF1E7A8A);
      case 'ENTREGADO':
      case 'COMPLETADO':
        return verde;
      case 'CANCELADO':
        return rojo;
      default:
        return gris;
    }
  }

  static Color fondoEstado(String estado) => Color.alphaBlend(colorEstado(estado).withOpacity(0.07), Colors.white);
}

/// A white card with a title row (icon, title, optional label and action), as in the design.
class TarjetaPedido extends StatelessWidget {
  const TarjetaPedido({super.key, required this.icono, required this.titulo, this.etiqueta, this.accion, required this.child});
  final IconData icono;
  final String titulo;
  final Widget? etiqueta;
  final Widget? accion;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PedidoEstilo.borde),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 44,
              child: Row(children: [
                Icon(icono, size: 20, color: PedidoEstilo.azul),
                const SizedBox(width: 8),
                Text(titulo, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: PedidoEstilo.tinta)),
                if (etiqueta != null) ...[const SizedBox(width: 8), etiqueta!],
                const Spacer(),
                if (accion != null) accion!,
              ]),
            ),
            child,
          ],
        ),
      );
}

/// A small label next to a card title (NACIONAL, POR COBRAR...). Information, not a button.
Widget etiquetaPedido(String texto, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(6)),
      child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
    );
