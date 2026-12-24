import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apartalo_app/screens/detalle_cliente_screen.dart';

// Nuevo cliente (General Manager, 23 Dec 2026): WhatsApp asks only the 9 digits, the 51 goes by itself; no Teléfono.
void main() {
  test('51 delante, sin repetirlo', () {
    expect(whatsappCon51('999 888 777'), '51999888777');
    expect(whatsappCon51('51999888777'), '51999888777');
    expect(whatsappCon51('+51 999-888-777'), '51999888777');
    for (final malo in ['', '99988877', '123456789', '5199988877']) {
      expect(whatsappCon51(malo), isNull, reason: malo);
    }
    expect(whatsappSin51('51999888777'), '999888777');
    expect(whatsappSin51('999888777'), '999888777');
  });

  testWidgets('el formulario muestra +51, no tiene Teléfono y envía el número con 51', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? enviado;
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: DetalleClienteScreen()));
      await t.pumpAndSettle();
      expect(find.text('+51 '), findsOneWidget);
      expect(find.text('Teléfono'), findsNothing);
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '99988877');
      await t.enterText(campos.at(1), 'Café Cirilo');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await t.tap(find.byType(FloatingActionButton));
      await t.pumpAndSettle();
      expect(find.text('Escribe los 9 dígitos, empezando con 9.'), findsOneWidget);
      expect(enviado, isNull);
      await t.enterText(campos.at(0), '999 888 777');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await t.tap(find.byType(FloatingActionButton));
      await t.pump(const Duration(seconds: 1));
    }, () => MockClient((req) async {
      if (req.method == 'POST') enviado = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode({'success': true, 'cliente': {'id': 'c1'}}), 201);
    }));
    expect(enviado?['whatsapp'], '51999888777');
  });

  testWidgets('sin Cliente Interno ni Datos de Envío: el cliente guarda solo sus direcciones', (t) async {
    t.view.physicalSize = const Size(1170, 4000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: DetalleClienteScreen()));
      await t.pumpAndSettle();
    }, () => MockClient((req) async => http.Response('{}', 200)));
    expect(find.text('Cliente Interno'), findsNothing);
    expect(find.text('Datos de Envío'), findsNothing);
    expect(find.text('NACIONAL'), findsNothing);
  });

  testWidgets('Nuevo cliente guarda su dirección real como principal', (t) async {
    t.view.physicalSize = const Size(1170, 4000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? direccion;
    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(home: DetalleClienteScreen()));
      await t.pumpAndSettle();
      expect(find.text('Dirección'), findsWidgets);
      await t.enterText(find.widgetWithText(TextFormField, 'Av. Grau 123'), 'Jr. Inventado 456');
      await t.enterText(find.widgetWithText(TextFormField, 'Cercado'), 'Miraflores');
      final campos = find.byType(TextFormField);
      await t.enterText(campos.at(0), '999888777');
      await t.enterText(campos.at(1), 'Café Cirilo');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await t.tap(find.byType(FloatingActionButton));
      await t.pump(const Duration(seconds: 1));
    }, () => MockClient((req) async {
      if (req.url.path.endsWith('/addresses')) {
        direccion = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'address': {'id': 'a1'}}), 201);
      }
      return http.Response(jsonEncode({'success': true, 'cliente': {'id': 'c1'}}), 201);
    }));
    expect(direccion?['addressLine'], 'Jr. Inventado 456');
    expect(direccion?['district'], 'Miraflores');
    expect(direccion?['isPrimary'], true);
  });
}
