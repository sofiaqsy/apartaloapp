import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apartalo_app/screens/editar_presentacion_screen.dart';
import 'package:apartalo_app/services/api_service.dart';
import 'package:apartalo_app/theme/fincas_theme.dart';
import 'package:apartalo_app/widgets/presentacion_form.dart';

// Invented test data (design "Producto y presentaciones", 24 Dec 2026).
const _p = Presentacion(
  id: 'pr1',
  contenido: 15,
  unidad: 'maceta',
  precio: 40,
  stock: 10,
  pedidoMinimo: 1,
  orden: 0,
  predeterminada: true,
  visible: true,
  molienda: [],
);

class _H {
  int guardados = 0;
  int eliminados = 0;
  PresentacionDatos? datos;
  bool? resultado;
  bool cerrada = false;
}

Finder _campo(String etiqueta) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == etiqueta);

Future<_H> _abrir(WidgetTester t,
    {Presentacion? p, bool conEliminar = true}) async {
  final h = _H();
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: FincasTheme.light(),
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              h.resultado =
                  await Navigator.of(ctx).push<bool>(MaterialPageRoute(
                builder: (_) => EditarPresentacionScreen(
                  nombreProducto: 'Planta de prueba',
                  presentacion: p,
                  stockManual: true,
                  mostrarMolienda: false,
                  onGuardar: (d) async {
                    h.guardados++;
                    h.datos = d;
                    return null;
                  },
                  onEliminar: (p != null && conEliminar)
                      ? () async {
                          h.eliminados++;
                          return null;
                        }
                      : null,
                ),
              ));
              h.cerrada = true;
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('abrir'));
  await t.pumpAndSettle();
  return h;
}

void main() {
  testWidgets(
      'new: title, product name, what is missing, photos after creating, no Eliminar',
      (t) async {
    await _abrir(t);
    expect(find.text('Nueva presentación'), findsOneWidget);
    expect(find.text('Planta de prueba'), findsOneWidget);
    expect(find.text('Falta contenido y precio'), findsOneWidget);
    expect(find.text('Crea la presentación para poder agregarle fotos.'),
        findsOneWidget);
    expect(find.text('Eliminar presentación'), findsNothing);
  });

  testWidgets('existing: no save bar until something changes', (t) async {
    await _abrir(t, p: _p);
    expect(find.text('Maceta #15'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsNothing);
    await t.enterText(_campo('Precio público'), '45');
    await t.pump();
    expect(find.text('Guardar cambios'), findsOneWidget);
  });

  testWidgets('the default presentation cannot be switched off here',
      (t) async {
    await _abrir(t, p: _p);
    expect(
        find.text(
            'Es el precio base. Para cambiarla, marca otra presentación.'),
        findsOneWidget);
  });

  testWidgets('leaving without changes closes at once', (t) async {
    final h = await _abrir(t, p: _p);
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    expect(h.cerrada, true);
    expect(find.text('Tienes cambios sin guardar'), findsNothing);
  });

  testWidgets(
      'leaving with changes asks; Seguir editando stays, Salir sin guardar closes without saving',
      (t) async {
    final h = await _abrir(t, p: _p);
    await t.enterText(_campo('Precio público'), '45');
    await t.pump();
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    expect(find.text('Tienes cambios sin guardar'), findsOneWidget);
    expect(find.text('Si sales ahora, se perderán los cambios de Maceta #15.'),
        findsOneWidget);
    await t.tap(find.text('Seguir editando'));
    await t.pumpAndSettle();
    expect(h.cerrada, false);
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    await t.tap(find.text('Salir sin guardar'));
    await t.pumpAndSettle();
    expect(h.cerrada, true);
    expect(h.guardados, 0);
  });

  testWidgets('a new one with nothing typed closes without asking', (t) async {
    final h = await _abrir(t);
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    expect(h.cerrada, true);
  });

  testWidgets('saving sends the data and closes', (t) async {
    final h = await _abrir(t, p: _p);
    await t.enterText(_campo('Precio público'), '45');
    await t.pump();
    await t.tap(find.text('Guardar cambios'));
    await t.pumpAndSettle();
    expect(h.guardados, 1);
    expect(h.datos!.precio, 45);
    expect(h.resultado, true);
  });

  testWidgets(
      'Eliminar asks first; Volver keeps it, Sí, eliminar deletes and closes',
      (t) async {
    final h = await _abrir(t, p: _p);
    await t.scrollUntilVisible(find.text('Eliminar presentación'), 200,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await t.tap(find.text('Eliminar presentación'));
    await t.pumpAndSettle();
    expect(find.text('¿Eliminar Maceta #15?'), findsOneWidget);
    await t.tap(find.text('Volver'));
    await t.pumpAndSettle();
    expect(h.eliminados, 0);
    await t.tap(find.text('Eliminar presentación'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sí, eliminar'));
    await t.pumpAndSettle();
    expect(h.eliminados, 1);
    expect(h.resultado, true);
  });

  testWidgets(
      'without a delete action (the only presentation) there is no Eliminar',
      (t) async {
    await _abrir(t, p: _p, conEliminar: false);
    await t.scrollUntilVisible(find.text('Tienda'), 200,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    expect(find.text('Eliminar presentación'), findsNothing);
  });
}
