import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apartalo_app/screens/tabs/pedidos/helpers/producto_parser.dart';
import 'package:apartalo_app/screens/tabs/pedidos/widgets/detalle_pedido/lista_productos_widget.dart';
import 'package:apartalo_app/widgets/cantidad_dialog.dart';

void main() {
  test('lee punto y coma, y escribe sin ceros de más', () {
    expect(leerCantidad('67.5'), 67.5);
    expect(leerCantidad('67,5'), 67.5);
    expect(leerCantidad(' 12 '), 12);
    for (final t in ['', 'x', '0', '-2', '1.2.3']) {
      expect(leerCantidad(t), isNull, reason: t);
    }
    expect([67.5, 2.0, 100, 0.125, 10.10].map(textoCantidad), ['67.5', '2', '100', '0.125', '10.1']);
    expect(seVendePorKilo('kg', 1), isTrue);
    expect(seVendePorKilo('kg', 5), isFalse);
    expect(seVendePorKilo('g', 250), isFalse);
  });

  Future<double?> Function() abrir(WidgetTester t, {required bool porKilo}) {
    double? r;
    return () async {
      await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(
          onPressed: () async => r = await pedirCantidad(c, titulo: 'Café', actual: 1, porKilo: porKilo), child: const Text('abrir')))));
      await t.tap(find.text('abrir'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '67,5');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      return r;
    };
  }

  testWidgets('por kilo acepta 67,5', (t) async {
    expect(await abrir(t, porKilo: true)(), 67.5);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('una bolsa no acepta decimales y lo dice en la ventana', (t) async {
    expect(await abrir(t, porKilo: false)(), isNull);
    expect(find.text('Este producto se vende en unidades enteras.'), findsOneWidget);
  });

  test('el detalle no corta los decimales, también al juntar stock y pre-venta', () {
    final p = parseProductos([
      {'nombre': 'Café', 'cantidad': 60.25, 'precio': 10, 'subtotal': 602.5},
      {'nombre': 'Café', 'cantidad': 7.25, 'precio': 10, 'subtotal': 72.5},
    ]);
    expect(agruparProductos(p).single['cantidad'], 67.5);
    expect(parseProductos('67.5x Café - S/675.00, 2x Cacao - S/70.00').map((x) => x['cantidad']), [67.5, 2]);
  });

  testWidgets('el detalle muestra 67.5', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListaProductosWidget(productos: const [
      {'nombre': 'Café', 'cantidad': 67.5, 'precio': 10, 'subtotal': 675, 'unit': 'kg'},
    ]))));
    expect(find.text('67.5'), findsOneWidget);
  });

  testWidgets('maceta: el nombre sin la maceta y la maceta en la etiqueta (24 Dec 2026)', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListaProductosWidget(productos: const [
      {'nombre': 'anturio escencia – Maceta #15', 'cantidad': 3, 'precio': 40, 'subtotal': 120, 'unit': 'maceta'},
      {'nombre': 'Blend – 250g', 'cantidad': 1, 'precio': 25, 'subtotal': 25, 'unit': 'g'},
    ]))));
    expect(find.text('anturio escencia'), findsOneWidget);
    expect(find.text('Maceta #15'), findsOneWidget);
    expect(find.text('maceta'), findsNothing);
    expect(find.text('Blend – 250g'), findsOneWidget); // coffee stays as before
  });
}
