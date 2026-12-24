import 'package:flutter/material.dart';

/// Colors and pieces of the "Producto y presentaciones · Fincas" design (24 Dec 2026).
class ProductoEstilo {
  static const fondo = Color(0xFFF5F4F0);
  static const cabecera = Color(0xFF221E15);
  static const tinta = Color(0xFF242118);
  static const gris = Color(0xFF645F53);
  static const grisClaro = Color(0xFFD9D4C8); // text on the dark header
  static const borde = Color(0xFFDCD8CB);
  static const linea = Color(0xFFEBE8E1);
  static const campo = Color(0xFF8E887A);
  static const acento = Color(0xFF553B37);
  static const rojo = Color(0xFF9A4132);
  static const verdeFondo = Color(0xFFE5ECDC);
  static const verde = Color(0xFF435A2E);
  static const apagado = Color(0xFFAAA598);

  static const titulo =
      TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: tinta);
  static const secundario = TextStyle(fontSize: 14, color: gris, height: 1.4);
}

/// A white section card with the design's border and corners.
class SeccionProducto extends StatelessWidget {
  const SeccionProducto(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ProductoEstilo.borde),
      ),
      child: child,
    );
  }
}

/// Small text label (Predeterminada, Oculta en tienda). Information, not a button.
class EtiquetaProducto extends StatelessWidget {
  const EtiquetaProducto(this.texto, {super.key, this.verde = false});
  final String texto;
  final bool verde;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: verde ? ProductoEstilo.verdeFondo : ProductoEstilo.linea,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        texto,
        style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: verde ? ProductoEstilo.verde : ProductoEstilo.gris),
      ),
    );
  }
}

/// Dark header of the product screens: back arrow, title, and an optional line or actions on the right.
class CabeceraProducto extends StatelessWidget implements PreferredSizeWidget {
  const CabeceraProducto(
      {super.key,
      required this.titulo,
      required this.onVolver,
      this.derecha,
      this.acciones = const [],
      this.abajo});
  final String titulo;
  final VoidCallback onVolver;
  final String? derecha;
  final List<Widget> acciones;
  final PreferredSizeWidget? abajo;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (abajo?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: ProductoEstilo.cabecera,
      foregroundColor: Colors.white,
      elevation: 0,
      titleSpacing: 0,
      leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          tooltip: 'Volver',
          onPressed: onVolver),
      title: Text(titulo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
      actions: [
        if (derecha != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 14, left: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(derecha!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, color: ProductoEstilo.grisClaro)),
              ),
            ),
          ),
        ...acciones,
      ],
      bottom: abajo,
    );
  }
}

/// A row with a title, a line under it and a switch on the right.
class InterruptorProducto extends StatelessWidget {
  const InterruptorProducto(
      {super.key,
      required this.titulo,
      required this.texto,
      required this.valor,
      this.onCambiar});
  final String titulo;
  final String texto;
  final bool valor;
  final ValueChanged<bool>? onCambiar;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: InkWell(
        onTap: onCambiar == null ? null : () => onCambiar!(!valor),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: ProductoEstilo.tinta)),
                    const SizedBox(height: 3),
                    Text(texto, style: ProductoEstilo.secundario),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Switch(
                value: valor,
                onChanged: onCambiar,
                activeThumbColor: Colors.white,
                activeTrackColor: ProductoEstilo.tinta,
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: ProductoEstilo.apagado,
                trackOutlineColor:
                    const WidgetStatePropertyAll(Colors.transparent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The design's bottom sheet: title with X, a text, and two buttons.
/// Returns true for the first button, false for the second, null when closed with the X or by tapping outside.
Future<bool?> hojaConfirmarProducto(
  BuildContext context, {
  required String titulo,
  required String texto,
  required String primero,
  required String segundo,
  bool primeroRojo = false,
  bool segundoRojo = false,
}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                    child: Text(titulo,
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: ProductoEstilo.tinta))),
                IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 6),
                  Text(texto,
                      style: const TextStyle(
                          fontSize: 16,
                          height: 1.5,
                          color: ProductoEstilo.gris)),
                  const SizedBox(height: 14),
                  BotonProducto(
                      texto: primero,
                      rojo: primeroRojo,
                      onPressed: () => Navigator.pop(ctx, true)),
                  const SizedBox(height: 14),
                  BotonProducto(
                      texto: segundo,
                      suave: true,
                      rojo: segundoRojo,
                      onPressed: () => Navigator.pop(ctx, false)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return r;
}

/// Full-width 48 pt button: dark (main), red (delete) or soft (secondary).
class BotonProducto extends StatelessWidget {
  const BotonProducto(
      {super.key,
      required this.texto,
      this.onPressed,
      this.rojo = false,
      this.suave = false,
      this.cargando = false});
  final String texto;
  final VoidCallback? onPressed;
  final bool rojo;
  final bool suave;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final fondo = suave
        ? ProductoEstilo.linea
        : (rojo ? ProductoEstilo.rojo : ProductoEstilo.tinta);
    final letra = suave
        ? (rojo ? ProductoEstilo.rojo : ProductoEstilo.tinta)
        : Colors.white;
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: cargando ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: fondo,
          foregroundColor: letra,
          disabledBackgroundColor: fondo.withValues(alpha: 0.45),
          disabledForegroundColor: letra,
          elevation: 0,
          minimumSize: const Size(0, 48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(
              fontSize: 16,
              fontWeight: suave ? FontWeight.w600 : FontWeight.w700),
        ),
        child: cargando
            ? SizedBox(
                width: 22,
                height: 22,
                child:
                    CircularProgressIndicator(strokeWidth: 2.5, color: letra))
            : Text(texto, textAlign: TextAlign.center),
      ),
    );
  }
}

/// Dashed outline used by "Agregar presentación" and the photo "Agregar" tile.
class BordePunteado extends CustomPainter {
  const BordePunteado({this.radio = 14});
  final double radio;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ProductoEstilo.campo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
          RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radio)));
    for (final m in path.computeMetrics()) {
      double d = 0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), p);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(covariant BordePunteado old) => old.radio != radio;
}
