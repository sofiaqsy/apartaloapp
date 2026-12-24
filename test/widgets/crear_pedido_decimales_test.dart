import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apartalo_app/screens/crear_pedido_screen.dart';

// 67.5 kg in Nuevo pedido (General Manager, 17 Dec 2026): from the form to what the server receives. Invented data.
void main() {
  testWidgets('un pedido de 67.5 kg llega entero al servidor', (t) async {
    t.view.physicalSize = const Size(1740, 2700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? enviado;
    final pres = {'id': 'pr1', 'contenido': 1, 'unidad': 'kg', 'precio': 30, 'stock': 100, 'molienda': ['green']};

    Future<http.Response> responder(http.Request req) async {
      final p = req.url.path;
      Object body = {};
      if (req.method == 'POST' && p.contains('/pedidos/')) {
        enviado = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'pedido': {'id': 'ORD-1'}}), 201);
      }
      if (p.endsWith('/presentaciones')) {
        body = {'presentaciones': [pres], 'isGreenCoffee': true, 'greenKg': 100};
      } else if (p.contains('/productos/')) {
        body = {'productos': [{'codigo': 'p1', 'nombre': 'Café verde', 'precio': 30, 'presentaciones': [pres]}], 'total': 1};
      } else if (p.contains('/clientes/')) {
        body = {'clientes': []};
      }
      return http.Response(jsonEncode(body), 200);
    }

    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(
          home: CrearPedidoScreen(cliente: {'id': 'c1', 'nombreNegocio': 'Café Cirilo', 'whatsapp': '999888777'})));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.add_circle).first);
      await t.pumpAndSettle();
      await t.tap(find.text('1').first);
      await t.pumpAndSettle();
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '67.5');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.textContaining('67.5'), findsWidgets);
      await t.tap(find.textContaining('Crear Pedido').last);
      await t.pump(const Duration(seconds: 1));
    }, () => MockClient(responder));

    final productos = enviado!['productos'] as List;
    expect(productos, hasLength(1)); // not split: all of it is in stock
    expect(productos.single['cantidad'], 67.5);
    expect(productos.single['subtotal'], 2025);
  });

  testWidgets('Nacional pone Shalom y la agencia en el pedido (24 Dec 2026)', (t) async {
    t.view.physicalSize = const Size(1740, 2700);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? enviado;
    final pres = {'id': 'pr1', 'contenido': 1, 'unidad': 'kg', 'precio': 30, 'stock': 100, 'molienda': ['green']};

    Future<http.Response> responder(http.Request req) async {
      final p = req.url.path;
      Object body = {};
      if (req.method == 'POST' && p.contains('/pedidos/')) {
        enviado = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'pedido': {'id': 'ORD-1'}}), 201);
      }
      if (p.endsWith('/presentaciones')) {
        body = {'presentaciones': [pres], 'isGreenCoffee': true, 'greenKg': 100};
      } else if (p.contains('/productos/')) {
        body = {'productos': [{'codigo': 'p1', 'nombre': 'Café verde', 'precio': 30, 'presentaciones': [pres]}], 'total': 1};
      } else if (p.contains('/clientes/')) {
        body = {'clientes': []};
      }
      return http.Response(jsonEncode(body), 200);
    }

    await http.runWithClient(() async {
      await t.pumpWidget(const MaterialApp(
          home: CrearPedidoScreen(cliente: {'id': 'c1', 'nombreNegocio': 'Café Cirilo', 'whatsapp': '999888777'})));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.add_circle).first);
      await t.pumpAndSettle();
      await t.tap(find.text('1').first);
      await t.pumpAndSettle();
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '67.5');
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.textContaining('67.5'), findsWidgets);
      await t.tap(find.byIcon(Icons.shopping_cart));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('NACIONAL'));
      await t.tap(find.text('NACIONAL'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Courier'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Agencia de destino'), 'Agencia Inventada');
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Crear Pedido').last);
      await t.pump(const Duration(seconds: 1));
    }, () => MockClient(responder));

    expect(enviado!['tipoEnvio'], 'NACIONAL');
    expect(enviado!['empresaEnvio'], 'Shalom');
    expect(enviado!['agenciaEnvio'], 'Agencia Inventada');
  });
}
