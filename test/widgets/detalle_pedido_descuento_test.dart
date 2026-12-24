// The order detail shows the discount (General Manager, 7 Dec 2026): Brittany's web order is S/ 180 + S/ 12 delivery
// - S/ 36 discount = S/ 156. Before, the subtotal was worked out as total - delivery (S/ 144) and the discount was hidden.
import 'dart:convert';

import 'package:apartalo_app/screens/tabs/pedidos/widgets/detalle_pedido/detalle_pedido_sheet.dart';
import 'package:apartalo_app/screens/tabs/pedidos/widgets/detalle_pedido/seccion_pago_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> abrir(WidgetTester tester, Map<String, dynamic> pedido) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({'business_role': 'owner'});
    final antes = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.toString().contains('overflowed')) antes?.call(d);
    };
    addTearDown(() => FlutterError.onError = antes);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DetallePedidoSheet(pedido: pedido, onActualizado: () {}))));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => http.Response(jsonEncode({}), 200)));
  }

  Map<String, dynamic> pedido({double descuento = 36, String? cupon, String? metodo}) => {
        if (metodo != null) 'paymentMethod': metodo,
        'id': 'ORD-20261207-08e0e5a6', 'cliente': 'Cliente Ejemplo', 'estado': 'PENDIENTE', 'fecha': '07/12/2026',
        'productos': '3x Blend - S/180.00',
        'productosDetalle': [
          {'id': 'p1', 'nombre': 'Blend', 'cantidad': 3, 'precio': 60, 'subtotal': 180, 'unit': 'kg'},
        ],
        'costoEnvio': 12, 'descuento': descuento, 'cupon': cupon, 'total': 180 + 12 - descuento, 'pagos': [], 'evidencias': [],
      };

  Future<void> verResumen(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Subtotal'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  testWidgets('a discount shows its line with the percentage, and the subtotal is the products', (tester) async {
    await abrir(tester, pedido());
    await verResumen(tester);
    expect(find.text('S/ 180.00'), findsWidgets); // the subtotal, not S/ 144
    expect(find.text('Descuento · 20%'), findsOneWidget);
    expect(find.text('- S/ 36.00'), findsOneWidget);
    expect(find.text('S/ 156.00'), findsWidgets);
  });

  testWidgets('a coupon is named', (tester) async {
    await abrir(tester, pedido(cupon: 'NAVIDAD'));
    await verResumen(tester);
    expect(find.text('Descuento · cupón NAVIDAD'), findsOneWidget);
  });

  testWidgets('without a discount there is no discount line', (tester) async {
    await abrir(tester, pedido(descuento: 0));
    await verResumen(tester);
    expect(find.textContaining('Descuento'), findsNothing);
    expect(find.text('S/ 192.00'), findsWidgets);
  });

  // Pago (8 Dec 2026): what the customer chose at checkout on the web; before it said "Pagado con: cod".
  testWidgets('Pago shows Contra entrega, chosen on the web, and that it is charged on delivery', (tester) async {
    await abrir(tester, pedido(metodo: 'cod'));
    // Since 24 Dec 2026 the detail is one screen with no tabs: Pago is a section further down.
    await http.runWithClient(() async {
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => http.Response(jsonEncode({}), 200)));
    expect(find.textContaining('Eligió en la web: Contra entrega', findRichText: true), findsOneWidget);
    expect(find.text('Se cobra al entregar el pedido.'), findsOneWidget);
    expect(find.textContaining('Pagado con', findRichText: true), findsNothing);
    expect(find.text('cod'), findsNothing);
  });

  test('each web method has its name', () {
    expect(metodoElegido('cod')!.nombre, 'Contra entrega');
    expect(metodoElegido('izipay:1')!.nombre, 'Izipay (tarjeta en línea)');
    expect(metodoElegido('mercadopago:2')!.nombre, 'Mercado Pago (en línea)');
    expect(metodoElegido(''), isNull);
  });
}
