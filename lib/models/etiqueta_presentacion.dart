/// Etiqueta legible de una presentación: 250g, 1kg, 500ml, 1 unidad, Maceta #15.
/// The one rule for every screen (24 Dec 2026: the list showed "1unidad" while the detail showed "Maceta #15").
String etiquetaPresentacion(num contenido, String unidad) {
  final n = contenido % 1 == 0 ? '${contenido.toInt()}' : '$contenido';
  if (unidad == 'maceta') return 'Maceta #$n';
  if (unidad == 'g' && contenido >= 1000) {
    final kg = contenido.toDouble() / 1000;
    return '${kg % 1 == 0 ? kg.toInt() : kg}kg';
  }
  // A word unit gets a space ("1 unidad", "2 días"); g, kg and ml stay together ("250g").
  return unidad.length > 2 ? '$n $unidad' : '$n$unidad';
}
