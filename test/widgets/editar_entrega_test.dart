import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apartalo_app/services/api_service.dart';
import 'package:apartalo_app/theme/fincas_theme.dart';
import 'package:apartalo_app/screens/tabs/pedidos/widgets/detalle_pedido/editar_entrega_screen.dart';

Map<String, dynamic> _datos({String tipo = 'LOCAL', double costo = 0, Map<String, dynamic>? precio, List<String> faltaPeso = const [], Map<String, dynamic>? agencia}) => {
      'actual': {'tipo': tipo, 'courier': '', 'agencia': agencia, 'costoEnvio': costo, 'paquete': null},
      'destino': {'distrito': 'Lima', 'ciudad': 'Lima', 'departamento': 'Lima'},
      'estimado': {'pesoKg': 3.6, 'faltaPeso': faltaPeso},
      'paquete': {'pesoKg': 3.6, 'caja': {'largo': 20, 'ancho': 20, 'alto': 120}},
      'sugeridas': [
        {'id': 'a1', 'nombre': 'Agencia Uno', 'distrito': 'Cercado Lima', 'departamento': 'Lima', 'direccion': 'Jr. Uno 1', 'distanciaKm': 0.4},
        {'id': 'a2', 'nombre': 'Agencia Dos', 'distrito': 'Breña', 'departamento': 'Lima', 'direccion': 'Av. Dos 2', 'distanciaKm': 1.2},
      ],
      'precio': precio ?? {'precio': 26, 'talla': 'Otra medida', 'dias': 3},
    };

class _H {
  Map<String, dynamic>? guardado;
  Object? resultado = 'no';
  int cotizaciones = 0;
}

Future<_H> _pump(WidgetTester t, Map<String, dynamic> datos, {String? errorGuardar, Map<String, dynamic>? cotizacion}) async {
  final h = _H();
  t.view.physicalSize = const Size(400 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: FincasTheme.light(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              h.resultado = await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => EditarEntregaScreen(
                  pedidoId: 'ORD-1',
                  cargar: (_) async => ApiResponse.success(datos),
                  cotizar: (_, p, {agenciaId}) async {
                    h.cotizaciones++;
                    return ApiResponse.success(cotizacion ?? {'precio': {'precio': 74, 'talla': 'Otra medida', 'dias': 3}});
                  },
                  guardar: ({required pedidoId, required tipo, agenciaId, required costoEnvio, paquete = const {}}) async {
                    h.guardado = {'tipo': tipo, 'agenciaId': agenciaId, 'costoEnvio': costoEnvio, ...paquete};
                    if (errorGuardar != null) return ApiResponse.error(errorGuardar);
                    return ApiResponse.success({'actual': {'tipo': tipo}});
                  },
                ),
              ));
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

Finder campo(String etiqueta) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == etiqueta);

void main() {
  testWidgets('Local: only the cost; Nacional shows package, agencies and the Shalom price', (t) async {
    await _pump(t, _datos());
    expect(find.text('Editar entrega'), findsOneWidget);
    expect(find.text('Agencia de Shalom'), findsNothing);
    await t.tap(find.text('Nacional'));
    await t.pumpAndSettle();
    expect(find.text('Agencia de Shalom'), findsOneWidget);
    expect(find.text('Agencia Uno'), findsOneWidget);
    expect(find.text('0.4 km'), findsOneWidget);
    expect(find.textContaining('Sugerido por Shalom: S/ 26.00'), findsOneWidget);
    // an empty cost takes the suggestion
    expect(t.widget<TextField>(campo('Costo de envío')).controller!.text, '26.00');
  });

  testWidgets('Nacional needs an agency; then it saves type, agency, cost and package', (t) async {
    final h = await _pump(t, _datos(tipo: 'NACIONAL'));
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(find.text('Elige la agencia de Shalom.'), findsOneWidget);
    expect(h.guardado, isNull);
    await t.tap(find.text('Agencia Dos'));
    await t.pump();
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(h.guardado, {'tipo': 'NACIONAL', 'agenciaId': 'a2', 'costoEnvio': 26.0, 'pesoKg': 3.6, 'cajaLargo': 20.0, 'cajaAncho': 20.0, 'cajaAlto': 120.0});
    expect(h.resultado, isA<Map>());
  });

  testWidgets('changing the package asks a new price; a typed cost is not replaced', (t) async {
    final h = await _pump(t, _datos(tipo: 'NACIONAL', costo: 30));
    expect(t.widget<TextField>(campo('Costo de envío')).controller!.text, '30.00');
    await t.enterText(campo('Alto'), '60');
    await t.pump(const Duration(milliseconds: 700));
    await t.pumpAndSettle();
    expect(h.cotizaciones, 1);
    expect(find.textContaining('S/ 74.00'), findsOneWidget);
    expect(t.widget<TextField>(campo('Costo de envío')).controller!.text, '30.00');
    await t.tap(find.text('Usar sugerido'));
    await t.pump();
    expect(t.widget<TextField>(campo('Costo de envío')).controller!.text, '74.00');
  });

  testWidgets('says which products have no weight, and a destination without price', (t) async {
    await _pump(t, _datos(tipo: 'NACIONAL', faltaPeso: ['Café – 250g'], precio: {'precio': null, 'motivo': 'Precio de Shalom a Cusco sin revisar'}));
    // a weight is already written, so no warning; clearing it shows which product has none
    expect(find.textContaining('Falta el peso de'), findsNothing);
    await t.enterText(campo('Peso (kg)'), '');
    await t.pump();
    expect(find.textContaining('Falta el peso de: Café – 250g'), findsOneWidget);
    expect(find.textContaining('Cusco sin revisar'), findsOneWidget);
  });

  testWidgets('X closes without saving', (t) async {
    final h = await _pump(t, _datos());
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    expect(h.guardado, isNull);
    expect(h.resultado, isNull);
  });

  testWidgets('a server error shows above the button and keeps the screen', (t) async {
    final h = await _pump(t, _datos(), errorGuardar: 'sin señal');
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(find.text('No se guardó: sin señal'), findsOneWidget);
    expect(h.resultado, 'no');
  });

  testWidgets('a saved agency shows alone; Cambiar agencia shows the others', (t) async {
    final h = await _pump(t, _datos(tipo: 'NACIONAL', costo: 20,
        agencia: {'id': 'a9', 'nombre': 'Agencia Guardada', 'distrito': 'Breña', 'departamento': 'Lima', 'direccion': 'Jr. Nueve 9'}));
    expect(find.text('Agencia Guardada'), findsOneWidget);
    expect(find.text('Agencia Uno'), findsNothing);
    expect(find.text('Ver más agencias'), findsNothing);
    await t.tap(find.text('Cambiar agencia'));
    await t.pumpAndSettle();
    expect(find.text('Agencia Uno'), findsOneWidget);
    expect(find.text('Agencia Guardada'), findsOneWidget);
    expect(find.text('Ver más agencias'), findsOneWidget);
    await t.tap(find.text('Agencia Uno'));
    await t.pumpAndSettle();
    expect(find.text('Agencia Dos'), findsNothing);
    expect(find.text('Cambiar agencia'), findsOneWidget);
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(h.guardado!['agenciaId'], 'a1');
  });

  testWidgets('a big box: the saved Micro agency warns, the list shows only agencies that receive it, saving waits', (t) async {
    final h = await _pump(
      t,
      _datos(tipo: 'NACIONAL', costo: 20, agencia: {
        'id': 'a9', 'nombre': 'Agencia Micro', 'distrito': 'Breña', 'departamento': 'Lima',
        'recibeHasta': 'hasta 25 kg / 0.12 m³', 'recibe': true,
      }),
      cotizacion: {
        'precio': {'precio': 169, 'talla': 'Otra medida', 'dias': 1},
        'agenciaRecibe': false,
        'sugeridas': [
          {'id': 'a5', 'nombre': 'Agencia Grande', 'distrito': 'Lima', 'departamento': 'Lima', 'recibeHasta': 'hasta 200 kg / 3 m³', 'recibe': true, 'distanciaKm': 2.1},
        ],
      },
    );
    expect(find.text('Recibe hasta 25 kg / 0.12 m³'), findsOneWidget);
    for (final c in ['Largo', 'Ancho', 'Alto']) {
      await t.enterText(campo(c), '90');
    }
    await t.pump(const Duration(milliseconds: 700));
    await t.pumpAndSettle();
    expect(find.textContaining('el paquete no entra'), findsOneWidget);
    expect(find.text('Agencia Grande'), findsOneWidget);
    expect(find.text('Agencia Uno'), findsNothing);
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(h.guardado, isNull);
    expect(find.textContaining('el paquete no entra'), findsNWidgets(2));
    await t.tap(find.text('Agencia Grande'));
    await t.pumpAndSettle();
    await t.tap(find.text('Guardar entrega'));
    await t.pumpAndSettle();
    expect(h.guardado!['agenciaId'], 'a5');
  });
}
