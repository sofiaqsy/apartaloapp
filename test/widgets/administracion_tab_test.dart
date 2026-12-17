import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apartalo_app/screens/tabs/administracion_tab.dart';
import 'package:apartalo_app/screens/tabs/pedidos/widgets/detalle_pedido/detalle_pedido_sheet.dart';
import 'package:apartalo_app/screens/perfil_screen.dart';
import 'package:apartalo_app/services/administracion_service.dart';
import 'package:apartalo_app/services/proveedor_pdf_service.dart';
import 'package:apartalo_app/services/comprobante_service.dart';
import 'package:apartalo_app/services/ultimo_registro.dart';
import 'package:apartalo_app/services/api_service.dart';
import 'dart:io';

void main() {
  final pedidos = <http.Request>[];
  var sugerencia = <String, dynamic>{'area': 'fulfillment', 'cost_centre': 'coffee', 'source': 'to_review'};
  // Las áreas marcadas en Perfil deciden qué tarjetas muestra Registrar.
  var marcadas = ['farm', 'sourcing', 'production', 'commercial', 'fulfillment', 'finance'];
  var sinComercial = false;
  var comprasExtra = <Map<String, dynamic>>[];
  var gastosExtra = <Map<String, dynamic>>[]; // más gastos en Finanzas para una prueba // más compras pendientes en Finanzas para una prueba
  var esDuenoMock = true; // el servidor de prueba responde como la persona de cada prueba (dueño o equipo) // el servidor no manda Comercialización (no es área de la persona)

  http.Response responder(http.Request req) {
    pedidos.add(req);
    final p = req.url.path;
    if (p.endsWith('/pendientes')) {
      return http.Response(jsonEncode({
        'sinPrecio': [{'id': 'DL-0001', 'kg': 100, 'farmer_id': 'P-J', 'delivery_date': '2026-11-03'}],
        'porPagar': [{'id': 'PU-0001', 'still_owed': 300, 'farmer_id': 'P-J', 'purchase_date': '2026-11-04'}],
        'adelantos': [{'id': 'ADV-002', 'party_id': 'P-MIS', 'open_balance': 1500, 'advance_date': '2026-11-02'}],
        'banco': [],
        'adelantosPorAprobar': [{'id': 'SOL-0001', 'party': 'Misael Cusi', 'amount': 1500, 'reason': 'Compras', 'request_date': '2026-11-02', 'created_by': 'misael@x'}],
        'porRevisar': [{'id': 'EX-0007', 'category': 'Combustible', 'amount': 50, 'description': 'Gasolina', 'expense_date': '2026-11-20', 'created_by': 'misael@x', 'suggestion': {'area': 'sourcing', 'source': 'same_day'}}],
        'gastosPorPagar': [{'id': 'EX-0001', 'category': 'Gas', 'amount': 120, 'description': 'Gasolina', 'expense_date': '2026-11-01', 'created_by': 'staff@x'}],
      }), 200);
    }
    if (p.endsWith('/solicitudes')) {
      return http.Response(jsonEncode({'rol': 'staff', 'solicitudes': [
        {'kind': 'adelanto', 'id': 'SOL-0001', 'request_date': '2026-11-02', 'created_by': 'misael@x', 'description': 'Misael Cusi · Compras', 'amount': 1500, 'status': 'Entregado', 'detail': 'ADV-001 · 2026-11-04'},
        {'kind': 'entrega', 'id': 'DL-0001', 'request_date': '2026-11-03', 'created_by': 'misael@x', 'description': 'Tito · 100 kg parchment', 'amount': 1800, 'status': 'Por pagar', 'detail': 'Falta S/ 300.00'},
        {'kind': 'gasto', 'id': 'EX-0001', 'request_date': '2026-11-01', 'created_by': 'misael@x', 'description': 'Gas · Gasolina', 'amount': 120, 'status': 'Pendiente de pago', 'detail': null},
      ]}), 200);
    }
    if (p.endsWith('/personas')) return http.Response(jsonEncode([{'id': 'P-0001', 'nombre': 'Misael Cusi', 'agricultor': false, 'comprador': true, 'recogidoPor': null}]), 200);
    if (p.endsWith('/categorias')) {
      return http.Response(jsonEncode({
        'categorias': [
          {'category': 'Transporte', 'what_goes_here': 'Pasajes y movilidad de personas.', 'not_here': 'Gasolina (Combustible).', 'default_area': 'sourcing', 'default_cost_centre': 'coffee', 'main': true},
          {'category': 'Combustible', 'what_goes_here': 'Gasolina y petróleo.', 'default_area': 'fulfillment', 'default_cost_centre': 'coffee', 'main': true},
          {'category': 'Mano de obra', 'what_goes_here': 'Pago por día.', 'default_area': 'farm', 'default_cost_centre': 'farm', 'main': true},
          {'category': 'Personal', 'what_goes_here': 'Sueldo fijo.', 'default_area': 'people', 'default_cost_centre': 'coffee', 'main': true},
          {'category': 'Flete', 'what_goes_here': 'Envío al cliente.', 'default_area': 'fulfillment', 'default_cost_centre': 'coffee', 'main': false},
          {'category': 'Otro', 'what_goes_here': 'Solo si nada encaja.', 'default_area': 'shared', 'default_cost_centre': 'coffee', 'main': false, 'needs_description': true},
        ],
        'areas': [{'id': 'farm', 'name': 'Finca'}, {'id': 'fulfillment', 'name': 'Logística'}, {'id': 'shared', 'name': 'Compartido'}],
      }), 200);
    }
    if (p.endsWith('/personas/buscar')) {
      final q = (req.url.queryParameters['q'] ?? '').toLowerCase();
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      final todos = [
        {'id': 'P-0001', 'nombre': 'Pedro Ramírez Ñique', 'detalle': 'También: Chato', 'agricultor': true, 'vende': 'parchment', 'recogidoPor': null},
        if (req.url.queryParameters['area'] == 'commercial') {'id': 'P-0090', 'nombre': 'Entel', 'agricultor': false, 'comprador': false, 'servicio': true},
        for (var i = 0; i < 30; i++) {'id': 'P-F$i', 'nombre': 'Agricultor ${i.toString().padLeft(2, '0')}', 'agricultor': true, 'vende': 'cherry'},
      ].where((p) => q.isEmpty || '${p['nombre']} ${p['detalle'] ?? ''}'.toLowerCase().contains(q)).toList();
      final pagina = todos.skip(offset).take(20).toList();
      return http.Response(jsonEncode({'personas': pagina, 'total': todos.length, 'hayMas': offset + 20 < todos.length}), 200);
    }
    if (p.endsWith('/sugerir-area')) return http.Response(jsonEncode(sugerencia), 200);
    if (p.endsWith('/comercial/clientes')) {
      return http.Response(jsonEncode({
        'clientes': [{'clave': 'c1', 'nombre': 'Cafe Uno', 'pedidos': 2, 'ultimo': '2026-11-02', 'primero': '2026-10-01', 'total': 150, 'telefono': '999111'}],
        'total': 1, 'hay_mas': false,
      }), 200);
    }
    if (p.endsWith('/comercial/pagos')) {
      return http.Response(jsonEncode({
        'pagos': [
          {'id': 'pg1', 'fecha': '2026-11-03T15:00:00Z', 'pedido_id': 'o500', 'numero': 'ORD-500', 'cliente': 'Cafe Pago', 'monto': 80, 'comprobantes': 1, 'verificado': true,
            'pedido': {'id': 'ORD-500', 'supabaseId': 'o500', 'cliente': 'Cafe Pago', 'estado': 'ENTREGADO', 'fecha': '3/11/2026', 'productos': [], 'total': 80, 'estadoPago': 'PAGADO', 'evidencias': [], 'pagos': []}},
          {'id': 'pg2', 'fecha': '2026-11-02T15:00:00Z', 'pedido_id': 'o501', 'numero': 'ORD-501', 'cliente': 'Cafe Sin', 'monto': 40, 'comprobantes': 0, 'verificado': false},
        ],
        'total': 2, 'hay_mas': false,
      }), 200);
    }
    if (p.endsWith('/comercial/productos')) {
      return http.Response(jsonEncode({
        'desde': '2026-01-01',
        'productos': [{'producto': 'Blend', 'presentacion': '1 kg', 'unidades': 3, 'pedidos': 2, 'total': 100}],
        'total': 1, 'hay_mas': false,
      }), 200);
    }
    if (p.contains('/api/pedidos/') && req.url.queryParameters['vista'] == null && req.url.queryParameters['limite'] == '20') {
      Map<String, dynamic> pedido(String id, String cliente) =>
          {'id': id, 'cliente': cliente, 'estado': 'ENTREGADO', 'fecha': '2/11/2026', 'productos': [], 'total': 50, 'estadoPago': 'PAGADO', 'evidencias': [], 'pagos': []};
      final todos = req.url.queryParameters['cliente'] == 'Cafe Uno' ? [pedido('ORD-301', 'Cafe Uno')] : [pedido('ORD-300', 'Cafe Venta')];
      return http.Response(jsonEncode({'pedidos': todos, 'total': todos.length, 'pagina': 1, 'totalPaginas': 1, 'hayMas': false}), 200);
    }
    if (p.endsWith('/comercial/reporte')) return http.Response(jsonEncode({'error': 'Sin señal'}), 503);
    if (p.endsWith('/gastos-area')) {
      // The Gastos tab of a process, 20 at a time (4 Nov 2026).
      final area = req.url.queryParameters['area'];
      final todos = [
        {'id': 'EX-0001', 'area': 'fulfillment', 'category': 'Flete', 'amount': 120, 'description': 'Envío a Lima', 'expense_date': '2026-11-01', 'created_by': 'staff@x', 'status': 'Pendiente de pago'},
        {'id': 'EX-0002', 'area': 'sourcing', 'category': 'Transporte', 'amount': 30, 'description': 'Lobato', 'expense_date': '2026-11-01', 'created_by': 'staff@x', 'status': 'Pendiente de pago'},
        {'id': 'EX-0003', 'area': 'farm', 'category': 'Mano de obra', 'amount': 120, 'description': 'Jornal deshierbo', 'expense_date': '2026-11-02', 'created_by': 'staff@x', 'status': 'Pagado', 'operacion': '6053814'},
        // A crédito (19 Nov 2026): paid when someone taps Solicitar pago.
        {'id': 'EX-0004', 'area': 'farm', 'category': 'Insumos', 'amount': 900, 'description': 'Abono a crédito', 'expense_date': '2026-10-01', 'created_by': 'staff@x', 'status': 'Pendiente de pago', 'credito': true, 'pago_solicitado': null},
      ].where((g) => g['area'] == area).toList();
      return http.Response(jsonEncode({'gastos': todos, 'hayMas': false}), 200);
    }
    if (p.endsWith('/finca/reporte') || p.endsWith('/finanzas/reporte')) return http.Response(jsonEncode({'error': 'Sin señal'}), 503);
    if (p.endsWith('/mi-area')) {
      final pedido = req.url.queryParameters['area'] ?? 'fulfillment';
      final elegidas = pedido == 'todas' ? ['fulfillment', 'sourcing'] : pedido.split(',');
      return http.Response(jsonEncode({
        'elegidas': elegidas,
        'areas': [
          {'area': 'fulfillment', 'name': 'Logística', 'role': 'lead', 'principal': true},
          {'area': 'sourcing', 'name': 'Compras', 'role': 'member', 'principal': false},
          if (!p.endsWith('/mi-area') || req.url.queryParameters['area'] == null) ...[
            {'area': 'farm', 'name': 'Finca', 'role': 'member', 'principal': false},
            {'area': 'production', 'name': 'Producción', 'role': 'member', 'principal': false},
            {'area': 'commercial', 'name': 'Comercial', 'role': 'member', 'principal': false},
            {'area': 'finance', 'name': 'Finanzas', 'role': 'member', 'principal': false},
            {'area': 'people', 'name': 'Personal', 'role': 'member', 'principal': false},
          ],
        ],
        'area': 'fulfillment',
        'meses': [{'month': '2026-11-01', 'cost_centre': 'coffee', 'total': 120, 'paid': 0, 'to_pay': 120}],
        'gastos': [
          if (elegidas.contains('fulfillment')) {'id': 'EX-0001', 'area': 'fulfillment', 'category': 'Flete', 'amount': 120, 'description': 'Envío a Lima', 'expense_date': '2026-11-01', 'created_by': 'staff@x', 'status': 'Por pagar'},
          if (elegidas.contains('sourcing')) {'id': 'EX-0002', 'area': 'sourcing', 'category': 'Transporte', 'amount': 30, 'description': 'Lobato', 'expense_date': '2026-11-01', 'created_by': 'staff@x', 'status': 'Por pagar'},
        ],
      }), 200);
    }
    if (p.endsWith('/equipo')) {
      return http.Response(jsonEncode({'equipo': [
        {'profile_id': '11111111-2222-3333-4444-555555555555', 'name': 'Persona Uno', 'email': 'uno@x', 'role': 'staff', 'areas': []},
        {'profile_id': '66666666-2222-3333-4444-555555555555', 'name': 'Persona Dos', 'email': 'dos@x', 'role': 'owner',
          'areas': [{'area': 'finance', 'name': 'Finanzas', 'principal': true}]},
      ]}), 200);
    }
    if (p.endsWith('/sugerencia')) {
      return http.Response(jsonEncode({'sugeridas': [{'area': 'sourcing', 'name': 'Compras', 'records': 4}, {'area': 'farm', 'name': 'Finca', 'records': 2}]}), 200);
    }
    if (p.endsWith('/api/productos/BIZ-002')) {
      return http.Response(jsonEncode({'productos': [
        {'codigo': 'prod-pack', 'nombre': 'Pack x3: Blend, Obata y Geisha', 'estado': 'ACTIVO'},
        {'codigo': 'prod-geisha', 'nombre': 'Geisha', 'categoria': 'Café', 'estado': 'ACTIVO'},
        {'codigo': 'prod-blend', 'nombre': 'Blend de Caturra, Pache, typica', 'categoria': 'Café', 'estado': 'ACTIVO'},
      ], 'total': 3}), 200);
    }
    // The report is checked up to the request; building the PDF needs the fonts from the internet (tested apart).
    if (p.endsWith('/compras/reporte') || p.endsWith('/produccion/reporte')) return http.Response(jsonEncode({'error': 'Sin señal'}), 503);
    if (p.contains('/api/pedidos/') && ['PENDIENTES', 'HISTORIAL'].contains(req.url.queryParameters['vista']) && req.url.queryParameters['limite'] == '20') {
      // The store orders, 20 a page, as the Pedidos tab gets them (Logística, 4 Nov 2026).
      final vista = req.url.queryParameters['vista'];
      final pagina = int.tryParse(req.url.queryParameters['pagina'] ?? '1') ?? 1;
      Map<String, dynamic> pedido(String id, String cliente, String estado, String fecha) =>
          {'id': id, 'cliente': cliente, 'estado': estado, 'fecha': fecha, 'productos': [], 'total': 50, 'estadoPago': 'PAGADO', 'evidencias': [], 'pagos': []};
      final todos = vista == 'PENDIENTES'
          ? [pedido('ORD-101', 'Cafe Uno', 'PENDIENTE', '1/11/2026'), pedido('ORD-102', 'Cafe Dos', 'ENVIADO', '2/11/2026')]
          : [for (var i = 0; i < 22; i++) pedido('ORD-${200 + i}', 'Cliente $i', i == 0 ? 'CANCELADO' : 'ENTREGADO', '${20 - i % 20}/10/2026')];
      final pagina20 = todos.skip((pagina - 1) * 20).take(20).toList();
      return http.Response(jsonEncode({'pedidos': pagina20, 'total': todos.length, 'pagina': pagina, 'totalPaginas': (todos.length / 20).ceil(), 'hayMas': pagina * 20 < todos.length}), 200);
    }
    if (p.endsWith('/logistica/reporte')) return http.Response(jsonEncode({'error': 'Sin señal'}), 503);
    if (p.endsWith('/lotes-verdes/g7/cuenta')) {
      // The lot as an account statement, newest first, 20 lines a page (4 Nov 2026): 5 recent lines, 19 older roasts and
      // the Entrada inicial, 25 in all.
      final todas = <Map<String, dynamic>>[
        {'fecha': '2026-11-04', 'tipo': 'compra', 'titulo': 'Compra DL-0008 · José Luis Gamboa Villano', 'detalle': '72 kg de pergamino al 80%', 'kg': 57.6, 'saldo': 484.96},
        {'fecha': '2026-11-04', 'tipo': 'compra', 'titulo': 'Compra DL-0009 · Jhonatan', 'detalle': '16.7 kg de pergamino al 80%', 'kg': 13.36, 'saldo': 427.36},
        {'fecha': '2026-11-03', 'tipo': 'venta', 'titulo': 'Venta de café verde · pedido ORD-1', 'kg': -72, 'saldo': 414},
        {'fecha': '2026-11-02', 'tipo': 'tueste', 'titulo': 'Tueste · Blend de Caturra', 'detalle': '80 kg tostado', 'kg': -100, 'saldo': 486},
        for (var i = 0; i < 20; i++) {'fecha': '2026-10-01', 'tipo': 'tueste', 'titulo': 'Tueste antiguo $i', 'kg': -1, 'saldo': 586 + i},
        {'fecha': '2026-09-17', 'tipo': 'inicio', 'titulo': 'Entrada inicial', 'kg': 1000, 'saldo': 1000},
      ];
      final desde = int.tryParse(req.url.queryParameters['offset'] ?? '0') ?? 0;
      final pagina = todas.skip(desde).take(20).toList();
      return http.Response(jsonEncode({
        'cuenta': {'lineas': pagina, 'total': todas.length, 'hay_mas': desde + pagina.length < todas.length, 'saldo': 484.96, 'entradas': 1070.96, 'salidas': 586}
      }), 200);
    }
    if (p.endsWith('/lotes-verdes/g7')) {
      return http.Response(jsonEncode({
        'lote': {
          'id': 'g7', 'codigo': 'L-7', 'estado': 'available', 'kg_ahora': 414, 'kg_inicial': 1000, 'variedad': 'Blend', 'cosecha': 2026,
          'origen': 'Finca Rosal', 'llego': '2026-09-17', 'producto': 'Blend de Caturra', 'crece': true,
          'estimado_kg': 70.96,
          'compras': [
            {'id': 'DL-0009', 'fecha': '2026-11-04', 'agricultor': 'Jhonatan', 'pergamino': 16.7, 'verde': 13.36, 'factor_pct': 80},
            {'id': 'DL-0008', 'fecha': '2026-11-04', 'agricultor': 'José Luis Gamboa Villano', 'pergamino': 72, 'verde': 57.6, 'factor_pct': 80},
          ],
          'movimientos': [
            {'fecha': '2026-11-03', 'tipo': 'Agregado', 'kg': 240, 'pergamino': 300, 'rendimiento_pct': 80, 'compras': [{'id': 'DL-0901', 'agricultor': 'Tito Lobato'}]}
          ],
          'tuestes': [{'id': 'e9', 'fecha': '2026-11-02T15:00:00Z', 'estado': 'completed', 'kg_verde': 100, 'kg_tostado': 80, 'producto': 'Blend de Caturra'}],
          'tuestes_total': 2,

        }
      }), 200);
    }
    if (p.endsWith('/lotes-verdes/g1')) {
      return http.Response(jsonEncode({
        'lote': {'id': 'g1', 'codigo': 'L-1', 'estado': 'available', 'kg_ahora': 760, 'kg_inicial': 1000, 'variedad': 'Catimor', 'cosecha': 2026, 'movimientos': [], 'tuestes': [], 'tuestes_total': 0}
      }), 200);
    }
    if (p.endsWith('/lotes-verdes/g8')) {
      return http.Response(jsonEncode({
        'lote': {'id': 'g8', 'codigo': 'L-8', 'estado': 'available', 'kg_ahora': 140, 'kg_inicial': 1000, 'producto': 'Essential', 'movimientos': [], 'tuestes': [], 'tuestes_total': 0}
      }), 200);
    }
    if (p.endsWith('/lotes-verdes/g7/compras')) {
      return http.Response(jsonEncode({
        'compras': [
          {'id': 'DL-0902', 'fecha': '2026-11-02', 'agricultor': 'Tito Lobato', 'estado': 'parchment', 'kg': 200},
          {'id': 'DL-0901', 'fecha': '2026-11-01', 'agricultor': 'Pedro Ramírez Ñique', 'estado': 'parchment', 'kg': 300},
        ]
      }), 200);
    }
    if (p.endsWith('/lotes-verdes/g7/agregar')) {
      return http.Response(jsonEncode({'ok': true, 'resultado': {'lote': 'L-7', 'kg_antes': 414, 'kg_despues': 654, 'rendimiento_pct': 80}}), 200);
    }
    if (p.endsWith('/lotes-verdes/g1/cerrar')) {
      return http.Response(jsonEncode({'ok': true, 'resultado': {'lote': 'L-1', 'kg_que_mostraba': 760}}), 200);
    }
    if (p.endsWith('/produccion/tostados/r8/cuenta') && req.url.queryParameters['producto'] == 'p3') {
      return http.Response(jsonEncode({
        'cuenta': {
          'lineas': [
            {'fecha': '2026-10-25', 'tipo': 'venta', 'titulo': 'Venta · pedido ORD-9', 'detalle': '2 × 20 kg', 'kg': -40, 'saldo': 340},
            {'fecha': '2026-10-20', 'tipo': 'tueste', 'titulo': 'Tueste · Essential', 'detalle': '80 kg tostados en total', 'kg': 380, 'saldo': 380},
          ],
          'total': 2, 'hay_mas': false, 'saldo': 340, 'entradas': 380, 'salidas': 40,
        }
      }), 200);
    }
    if (p.endsWith('/produccion/tostados/r8')) {
      return http.Response(jsonEncode({
        'tostado': {
          'id': 'r8', 'lote': 'T-261020-1', 'tostado_el': '2026-10-20T15:00:00Z', 'terminado_el': '2026-10-20T15:14:00Z', 'kg_verde': 100, 'kg_tostado': 80,
          'merma_pct': 20, 'tostadora': 'Tostadora Villa Rica', 'tiempo_s': 780, 'notas': 'Buen desarrollo',
          'verde': {'lote': 'L-8', 'variedad': 'Geisha', 'cosecha': 2026, 'origen': 'Finca Rosal'},
          'productos': [{'nombre': 'Essential', 'asignado': 380, 'vendido': 40, 'disponible': 340}],
        }
      }), 200);
    }
    if (p.endsWith('/compras')) {
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      final todas = [
        {'id': 'DL-0001', 'fecha': '2026-11-03', 'agricultor': 'Pedro Ramírez Ñique', 'estado': 'parchment', 'kg': 100, 'producto': 'Blend de Caturra, Pache, typica', 'situacion': 'Sin precio'},
        {'id': 'DL-0002', 'fecha': '2026-11-02', 'agricultor': 'Agricultor Parte', 'estado': 'parchment', 'kg': 50, 'situacion': 'Pagado en parte', 'descuento': true, 'debe': 500},
        {'id': 'DL-0003', 'fecha': '2026-11-02', 'agricultor': 'Agricultor Rechazo', 'estado': 'cherry', 'kg': 20, 'situacion': 'Rechazado'},
        for (var i = 0; i < 24; i++) {'id': 'DL-1$i', 'fecha': '2026-10-01', 'agricultor': 'Agricultor ${i.toString().padLeft(2, '0')}', 'estado': 'cherry', 'kg': 10, 'situacion': 'Pagado', 'precio': 5},
      ];
      final pagina = todas.skip(offset).take(20).toList();
      return http.Response(jsonEncode({'compras': pagina, 'total': todas.length, 'hayMas': offset + 20 < todas.length}), 200);
    }
    if (p.contains('/proveedores/')) {
      return http.Response(jsonEncode({'proveedor': {
        'id': 'P-0001', 'nombre': 'Pedro Ramírez Ñique', 'tipo': 'person', 'comunidad': 'Sector Ejemplo', 'agricultor': true, 'vende': 'parchment',
        'comprador': false, 'procesos': [], 'documento': esDuenoMock ? '00000000' : null, 'telefono': esDuenoMock ? '999000000' : null,
        'cuentas': esDuenoMock ? [{'id': 5, 'tipo': 'bank_account', 'banco': 'BCP', 'numero': '000-0000000-0-00', 'titular': 'Pedro Ramírez Ñique'}] : null,
        'puede_editar': esDuenoMock,
        'adelantos_lista': esDuenoMock
            ? [{'id': 'ADV-007', 'fecha': '2026-11-01', 'monto': 500, 'usado': 300, 'devuelto': 0, 'saldo': 200, 'estado': 'partly_used'}]
            : null,
        'compras': {'n': 2, 'kg': 130, 'ultima': '2026-11-03'},
        'dinero': esDuenoMock ? {'comprado': 1800, 'debe': 300} : null, 'adelantos': esDuenoMock ? {'n': 1, 'saldo': 200} : null,
        'recientes': [{'id': 'DL-0001', 'fecha': '2026-11-03', 'estado': 'parchment', 'kg': 100}],
      }}), 200);
    }
    if (p.endsWith('/finanzas/pagos/PY-0008/operacion')) {
      return http.Response(jsonEncode({'ok': true, 'resultado': {'pago': 'PY-0008', 'operacion': '6003252', 'conciliado': true, 'movimiento': 9}}), 200);
    }
    if (p.endsWith('/finanzas/pagos/PY-0008')) {
      return http.Response(jsonEncode({'pago': {
        'id': 'PY-0008', 'fecha': '2026-11-04', 'monto': -308.95, 'tipo': 'Compra', 'quien': 'Jhonatan', 'metodo': 'yape', 'cuenta': 'BCP Corriente Soles',
        'estado': 'No está en el banco', 'puede_operacion': true, 'por': 'owner@x', 'evidencia': {'tipo': 'purchase', 'id': 'DL-0009', 'n': 0},
      }}), 200);
    }
    if (p.contains('/finanzas/movimientos/') && p.endsWith('/conciliar')) {
      return http.Response(jsonEncode({'ok': true, 'resultado': {'movimiento': 12, 'estado': 'Conciliado', 'pago': 'PY-0010'}}), 200);
    }
    if (p.endsWith('/finanzas/movimientos/12')) {
      // The S/ 350 bank line: a gasto of the same amount waits to be paid.
      return http.Response(jsonEncode({'movimiento': {
        'id': 12, 'fecha': '2026-11-05', 'banco': 'TRAN.CTAS.TERC.HK', 'operacion': '6011866', 'monto': -350, 'cuenta': 'BCP Corriente Soles',
        'estado': 'Falta en la app',
        'sugerencias': [{'tipo': 'gasto', 'ref': 'EX-0003', 'titulo': 'Gasto · Personal', 'detalle': 'EX-0003 · Ayudante', 'fecha': '2026-11-04', 'monto': 350,
          'por': 'misael@x', 'evidencia': {'tipo': 'expense', 'id': 'EX-0003', 'n': 1}},
          {'tipo': 'pedido', 'ref': 'ord-uuid', 'titulo': 'Cirilo Peña Carbajal', 'detalle': 'ORD-20260817-52cd9d7a', 'fecha': '2026-11-03', 'monto': 350,
           // The order as the Pedidos tab has it: its Pago part is shown with the order detail's own design.
           'pedido_app': {'supabaseId': 'ord-uuid', 'id': 'ORD-20260817-52cd9d7a', 'total': 700, 'montoPagado': 700, 'estadoPago': 'PAGADO',
             'pagos': [{'id': 'pg1', 'monto': 350, 'fecha': '2026-10-13T01:40:00Z'}, {'id': 'pg2', 'monto': 350, 'fecha': '2026-11-04T03:32:00Z'}],
             'evidencias': [{'id': 'e2', 'url': 'https://example.test/voucher.jpg', 'tipo': 'BCP', 'fecha': '2026-11-04T03:40:00Z', 'paymentId': 'pg2',
               'verificacion': {'estado': 'VERIFICADO'}}]},
           'pago_pedido': {'total': 4800, 'pagado': 4800, 'debe': 0, 'pagos': [
             {'monto': 350, 'fecha': '2026-10-12', 'coincide': true, 'comprobantes': []},
             {'monto': 350, 'fecha': '2026-11-03', 'coincide': true, 'comprobantes': [
               {'url': 'https://example.test/voucher.jpg', 'verificado': true, 'subido': '2026-11-03', 'monto_verificado': 350, 'operacion': '7396343'}]},
           ]}}],
      }}), 200);
    }
    if (p.endsWith('/finanzas/movimientos/11/candidatos')) {
      final q = req.url.queryParameters['q'];
      return http.Response(jsonEncode({'hayMas': false, 'candidatos': q == 'nadie' ? [] : [
        {'tipo': 'compra', 'ref': 'PU-0042', 'titulo': 'Compra · Jhonatan', 'detalle': 'PU-0042', 'fecha': '2026-11-03', 'total': 163, 'debe': 163,
          'en_parte': false, 'banco': 150, 'diferencia': 13, 'cierres': ['pagado', 'pendiente']},
        {'tipo': 'gasto', 'ref': 'EX-0050', 'titulo': 'Gasto · Transporte', 'detalle': 'EX-0050', 'fecha': '2026-11-03', 'total': 120, 'debe': 120,
          'en_parte': false, 'banco': 150, 'diferencia': -30, 'cierres': ['pagado']},
      ]}), 200);
    }
    if (p.endsWith('/finanzas/movimientos/11/conciliar-manual')) {
      final b = jsonDecode(req.body) as Map;
      if (b['ref'] == 'EX-0050') return http.Response(jsonEncode({'error': 'Ese gasto ya no está por pagar.'}), 400);
      return http.Response(jsonEncode({'ok': true, 'resultado': {'pendiente': b['cierre'] == 'pendiente' ? 13 : 0}}), 200);
    }
    if (p.endsWith('/finanzas/movimientos/11')) {
      return http.Response(jsonEncode({'movimiento': {
        'id': 11, 'fecha': '2026-11-04', 'banco': 'TRAN.CTAS.TERC.HK', 'operacion': '6053814', 'monto': -150, 'estado': 'Sin conciliar',
        'sin_coincidencias': true, 'sugerencias': [], 'manual': true,
      }}), 200);
    }
    if (p.endsWith('/finanzas/movimientos')) {
      final caja = req.url.queryParameters['cuenta'] == 'AC-02';
      return http.Response(jsonEncode({
        'cuenta': caja ? {'id': 'AC-02', 'nombre': 'Caja (efectivo)'} : {'id': 'AC-01', 'nombre': 'BCP Corriente Soles'},
        'resumen': {'saldo': caja ? 0 : 3204.37, 'mes': '2026-11-01', 'ingresos': 0, 'gastos': caja ? 0 : 500.10},
        'cuentas': [{'id': 'AC-01', 'nombre': 'BCP Corriente Soles'}, {'id': 'AC-02', 'nombre': 'Caja (efectivo)'}],
        'filas': caja
            ? []
            : [
                {'id': 'b12', 'movimiento': 12, 'fecha': '2026-11-05', 'banco': 'TRAN.CTAS.TERC.HK', 'operacion': '6011866', 'estado': 'Falta en la app', 'monto': -350, 'saldo': 3204.37},
                {'id': 'b14', 'movimiento': 14, 'fecha': '2026-11-04', 'banco': 'IMPUESTO ITF', 'estado': 'Impuesto ITF', 'monto': -0.10, 'saldo': 3554.37},
                {'id': 'PY-0009', 'movimiento': 11, 'fecha': '2026-11-04', 'tipo': 'Gasto', 'categoria': 'Combustible', 'metodo': 'transfer', 'estado': 'Conciliado', 'monto': -150, 'saldo': 3554.47},
                {'id': 'PY-0008', 'fecha': '2026-11-04', 'tipo': 'Compra', 'quien': 'Jhonatan', 'metodo': 'yape', 'estado': 'No está en el banco', 'monto': -308.95, 'saldo': 3704.37},
              ],
        'hayMas': false,
        'inicial': {'fecha': '2026-11-01', 'saldo': caja ? 0 : 4013.32},
      }), 200);
    }
    if (p.endsWith('/finanzas/destino')) {
      // Fake data only: the farmer of PU-0001, with an account and a Yape number.
      return http.Response(jsonEncode({'destino': {'persona': 'P-0001', 'nombre': 'Pedro Ramírez Ñique', 'telefono': '999000111',
        'cuentas': [{'tipo': 'bank_account', 'numero': '191-0000000-0-00', 'banco': 'BCP'}, {'tipo': 'phone_wallet', 'numero': '955000000', 'titular': 'Ana Ejemplo'}]}}), 200);
    }
    if (p.endsWith('/finanzas/lista')) {
      final filas = {
        'compras': [
          {'id': 'PU-0001', 'entrega': 'DL-0001', 'fecha': '2026-11-04', 'agricultor': 'Pedro Ramírez Ñique', 'kg': 100, 'total': 1800, 'pagado': 1500, 'debe': 300,
           'monto': 300, 'metodo': 'transfer', 'solicitud': 8, 'evidencias': 1, 'estado': 'Pendiente', 'espera': 0},
          {'id': 'PU-0002', 'entrega': 'DL-0002', 'fecha': '2026-11-02', 'agricultor': 'Agricultor Parte', 'kg': 50, 'total': 1000, 'pagado': 500, 'debe': 500,
           'monto': 200, 'metodo': 'advance', 'adelanto': 'ADV-007', 'solicitud': 9, 'estado': 'Urgente', 'espera': 9},
          {'id': 'PU-0003', 'entrega': 'DL-0003', 'fecha': '2026-10-20', 'agricultor': 'Agricultor Pagado', 'kg': 20, 'total': 400, 'pagado': 400, 'debe': 0, 'estado': 'Pagado'},
          // Paid only with advances: no money left the bank, so it is not shown in Finanzas (18 Nov 2026).
          {'id': 'PU-0004', 'entrega': 'DL-0004', 'fecha': '2026-10-21', 'agricultor': 'Agricultor Con Adelantos', 'kg': 10, 'total': 200, 'pagado': 200,
           'de_adelantos': 200, 'debe': 0, 'estado': 'Pagado'},
          ...comprasExtra,
        ],
        'gastos': [
          {'id': 'EX-0001', 'fecha': '2026-11-01', 'categoria': 'Gas', 'descripcion': 'Gasolina', 'area': 'fulfillment', 'monto': 120, 'por': 'staff@x', 'estado': 'Pendiente', 'espera': 2, 'revisar': true},
          {'id': 'EX-0002', 'fecha': '2026-10-25', 'categoria': 'Mano de obra', 'descripcion': 'Jornal', 'area': 'farm', 'monto': 80, 'por': 'staff@x',
           'estado': 'Pagado', 'pagado_el': '2026-10-26', 'metodo': 'transfer', 'pagado_por': 'owner@x'},
          ...gastosExtra,
        ],
        'adelantos': [
          {'id': 'SOL-0001', 'fecha': '2026-11-02', 'para': 'Misael Cusi', 'monto': 1500, 'motivo': 'Compras', 'por': 'misael@x', 'estado': 'Pendiente', 'espera': 1},
          {'id': 'SOL-0002', 'fecha': '2026-10-28', 'para': 'Tito Ejemplo', 'monto': 300, 'motivo': 'Abono', 'por': 'misael@x', 'estado': 'Rechazado',
           'decidido_el': '2026-10-29T10:00:00Z', 'motivo_rechazo': 'No ahora'},
        ],
      }[req.url.queryParameters['tipo']]!;
      return http.Response(jsonEncode({'filas': filas, 'total': filas.length, 'hayMas': false}), 200);
    }
    if (p.endsWith('/evidencias') && req.method == 'GET') {
      return http.Response(jsonEncode({'evidencias': [
        {'id': 3, 'tipo': 'image/jpeg', 'nota': 'Voucher', 'fecha': '2026-11-03T15:00:00Z', 'por': 'owner@x', 'url': null},
      ]}), 200);
    }
    if (p.endsWith('/evidencias') && req.method == 'POST') return http.Response(jsonEncode({'ok': true, 'evidencia': {'evidence_id': 4}}), 200);
    if (p.endsWith('/adelantos/ADV-007')) {
      return http.Response(jsonEncode({
        'adelanto': {
          'id': 'ADV-007', 'fecha': '2026-11-01', 'nombre': 'Pedro Ramírez Ñique', 'monto': 500, 'usado': 300, 'devuelto': 0, 'saldo': 200,
          'estado': 'partly_used', 'devuelve': 'coffee', 'cafe': 'parchment', 'nota': 'Adelanto campaña', 'operacion': '6011697',
          'partes': [{'fecha': '2026-11-01', 'monto': 200, 'operacion': '5896'}, {'fecha': '2026-11-01', 'monto': 300}],
          'compras': [{'compra': 'PU-0008', 'fecha': '2026-11-04', 'kg': 72, 'monto': 300}],
        },
      }), 200);
    }
    if (p.endsWith('/adelantos')) {
      return http.Response(jsonEncode({
        'porAprobar': [{'id': 'SOL-0001', 'request_date': '2026-11-02', 'party': 'Misael Cusi', 'amount': 1500, 'reason': 'Compras', 'created_by': 'misael@x'}],
        'adelantos': [
          {'id': 'ADV-007', 'party_id': 'P-0001', 'nombre': 'Pedro Ramírez Ñique', 'advance_date': '2026-11-01', 'amount': 500, 'used_in_coffee': 300, 'returned_in_money': 0, 'open_balance': 200, 'status': 'partly_used'},
          {'id': 'ADV-003', 'party_id': 'P-0002', 'nombre': 'Agricultor Dos', 'advance_date': '2026-10-01', 'amount': 400, 'used_in_coffee': 400, 'returned_in_money': 0, 'open_balance': 0, 'status': 'settled', 'operacion': '6011697'},
        ],
        'hayMas': false,
      }), 200);
    }
    if (p.endsWith('/compras/DL-0002')) {
      return http.Response(jsonEncode({'compra': {
        'id': 'DL-0002', 'fecha': '2026-11-02', 'agricultor': 'Agricultor Parte', 'estado': 'parchment', 'kg': 50,
        'situacion': 'Pagado en parte', 'compra_id': 'PU-0002', 'debe': 500, 'solicitado': null,
        'adelantos': [{'id': 'ADV-007', 'saldo': 200, 'fecha': '2026-11-01'}], 'compra': null, 'pagos': [],
      }}), 200);
    }
    if (p.contains('/compras/')) {
      return http.Response(jsonEncode({'compra': {
        'id': 'DL-0001', 'fecha': '2026-11-03', 'agricultor': 'Pedro Ramírez Ñique', 'estado': 'parchment', 'kg': 100,
        'producto': 'Blend de Caturra, Pache, typica', 'situacion': 'Sin precio', 'lote': {'id': 'L-0001', 'calidad': 'pending'},
        'revision': {'humedad': 12.5, 'rendimiento': null}, 'registrado_por': 'misael@x', 'compra': null, 'pagos': [],
      }}), 200);
    }
    // Registrar personal (1 Dec 2026): the team members who are not in Personal yet.
    if (p.endsWith('/personal/candidatos')) {
      return http.Response(jsonEncode({'equipo': [{'id': 'u-carla', 'nombre': 'Carla Ejemplo'}, {'id': 'u-dario', 'nombre': 'Dario Ejemplo'}]}), 200);
    }
    // Personal (1 Dec 2026): the list, 20 at a time, only for owners.
    if (p.endsWith('/personal')) {
      return http.Response(jsonEncode({
        'personal': [
          {'id': 'P-0050', 'nombre': 'Ana Ejemplo', 'dia': 5, 'sueldo': 1200, 'cuenta_tipo': 'bank_account', 'cuenta': '191-0000000-0-12'},
          {'id': 'P-0051', 'nombre': 'Beto Ejemplo', 'dia': 15, 'sueldo': 900},
        ],
        'total': 2, 'hayMas': false,
      }), 200);
    }
    if (p.endsWith('/procesos')) {
      final dueno = esDuenoMock;
      return http.Response(jsonEncode({
        if (dueno) 'personal': {'total': 2, 'mensual': 2100, 'sin_cuenta': 1, 'proximo_dia': 5, 'personal': []},
        'compras': {
          'mes': {'recibidos': 2, 'kg': 130}, 'ultimo': '2026-11-03', 'sin_precio': {'n': 1, 'kg': 100},
          'por_pagar': dueno ? {'n': 1, 'total': 300} : null, 'adelantos': {'n': 1, 'saldo': 1500},
          'almacen': [{'estado': 'parchment', 'lotes': 2, 'kg': 130}],
          'recientes': [{'id': 'DL-0001', 'fecha': '2026-11-03', 'agricultor': 'Pedro Ramírez Ñique', 'estado': 'parchment', 'kg': 100, 'precio': null}],
        },
        'produccion': {
          // The Blend lot first (it grows), then the others; each with the product that uses it (4 Nov 2026).
          'lotes_verdes': [
            {'id': 'g7', 'codigo': 'L-7', 'kg_ahora': 414, 'kg_inicial': 1000, 'cosecha': 2026, 'variedad': 'Blend', 'producto': 'Blend de Caturra', 'crece': true, 'compras_n': 2, 'estimado_kg': 70.96},
            {'id': 'g1', 'codigo': 'L-1', 'kg_ahora': 760, 'kg_inicial': 1000, 'cosecha': 2026, 'variedad': 'Catimor'},
            {'id': 'g8', 'codigo': 'L-8', 'kg_ahora': 140, 'kg_inicial': 1000, 'cosecha': 2026, 'variedad': 'Blend', 'producto': 'Essential'},
          ],
          'verde_kg': 760,
          'tuestes': [
            {'id': 'e1', 'estado': 'in_progress', 'fecha': '2026-11-03T15:00:00Z', 'kg_verde': 20, 'lote': 'L-1', 'producto': 'Omagua 250 g'},
            {'id': 'e2', 'estado': 'planned', 'fecha': '2026-11-04T15:00:00Z', 'kg_verde': 30, 'lote': 'L-1', 'producto': 'Omagua 1 kg'},
          ],
          'mes': {'tuestes': 5, 'kg_verde': 820, 'kg_tostado': 683, 'merma_pct': 16.7},
          'tostado_kg': 385, 'por_procesar': [{'estado': 'parchment', 'calidad': 'pending', 'lotes': 2, 'kg': 88.7}],
          // By product, as the product screen counts it (production_summary_v2, 4 Nov 2026).
          'productos': [
            {'id': 'p3', 'nombre': 'Essential', 'kg_tostado': 340, 'lotes': [{'id': 'r8', 'lote': 'T-261020-1', 'verde': 'L-8', 'fecha': '2026-10-20', 'kg': 340}], 'tuestes': []},
            {'id': 'p1', 'nombre': 'Omagua 250 g', 'kg_tostado': 45, 'lotes': [{'lote': 'L-7', 'fecha': '2026-11-02', 'kg': 45}],
              'tuestes': [{'id': 'e1', 'estado': 'in_progress', 'fecha': '2026-11-03T15:00:00Z', 'kg_verde': 20, 'lote': 'L-1'}]},
            {'id': 'p2', 'nombre': 'Omagua 1 kg', 'kg_tostado': 0, 'lotes': [],
              'tuestes': [{'id': 'e2', 'estado': 'planned', 'fecha': '2026-11-04T15:00:00Z', 'kg_verde': 30, 'lote': 'L-1'}]},
          ],
        },
        'finca': {
          'gastos_mes': {'n': 2, 'total': dueno ? 180 : null}, 'gastos_anio': {'n': 5, 'total': 900},
          'por_pagar': {'total': 120}, 'parcelas': {'n': 3, 'hectareas': 6.5}, 'actividades_mes': 4,
          'cosecha': {'anio': 2026, 'kg': 0},
          'recientes': [{'id': 'EX-0009', 'fecha': '2026-11-02', 'categoria': 'Mano de obra', 'descripcion': 'Jornal deshierbo', 'estado': 'Pendiente de pago', 'monto': 120}],
        },
        'finanzas': dueno
            ? {
                'compras': {'n': 1, 'total': 300}, 'gastos': {'n': 1, 'total': 120}, 'adelantos': {'n': 1, 'total': 1500},
                'compras_por_pagar': [
                  {'id': 'PU-0001', 'entrega': 'DL-0001', 'fecha': '2026-11-04', 'agricultor': 'Pedro Ramírez Ñique', 'kg': 100, 'total': 1800, 'pagado': 1500, 'debe': 300,
                   'monto': 300, 'metodo': 'transfer', 'solicitud': 8, 'evidencias': 1},
                  {'id': 'PU-0002', 'entrega': 'DL-0002', 'fecha': '2026-11-02', 'agricultor': 'Agricultor Parte', 'kg': 50, 'total': 1000, 'pagado': 500, 'debe': 500,
                   'monto': 200, 'metodo': 'advance', 'adelanto': 'ADV-007', 'solicitud': 9},
                ],
                'gastos_por_pagar': [{'id': 'EX-0001', 'fecha': '2026-11-01', 'categoria': 'Gas', 'descripcion': 'Gasolina', 'area': 'fulfillment', 'monto': 120, 'por': 'staff@x'}],
                'adelantos_por_aprobar': [{'id': 'SOL-0001', 'fecha': '2026-11-02', 'para': 'Misael Cusi', 'monto': 1500, 'motivo': 'Compras', 'por': 'misael@x'}],
              }
            : {'solo_duenos': true},
        'logistica': {
          'por_despachar': 2, 'en_camino': 1, 'entregados_mes': 5, 'gastos_mes': {'n': 1, 'total': dueno ? 40 : null},
          'por_pagar': {'total': 40}, 'abiertos': 3,
          'pedidos': [
            {'numero': 'P-101', 'cliente': 'Cafe Uno', 'estado': 'pending', 'fecha': '2026-11-01T10:00:00Z'},
            {'numero': 'P-102', 'cliente': 'Cafe Dos', 'estado': 'shipped', 'fecha': '2026-11-02T10:00:00Z'},
          ],
        },
        if (!sinComercial) 'comercial': {'meses': [
          {'month': '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-01', 'orders': 3, 'total': 3000, 'unpaid': 3000},
        ]},
      }), 200);
    }
    if (p.endsWith('/produccion/lote-del-producto')) {
      return http.Response(jsonEncode({'lote': {'id': 'gl-9', 'codigo': 'L-9', 'kg': 24, 'de': 'compra'}}), 200);
    }
    if (p.endsWith('/tostador/green-lots')) {
      return http.Response(jsonEncode([
        {'id': 'gl-7', 'lot_code': 'L-7', 'current_kg': 588, 'harvest_year': 2026, 'variety': {'name': 'Blend'}},
        {'id': 'gl-9', 'lot_code': 'L-9', 'current_kg': 24, 'harvest_year': 2026, 'variety': {'name': 'Geisha'}},
      ]), 200);
    }
    if (p.endsWith('/tostador/events/create')) return http.Response(jsonEncode({'ok': true, 'eventId': 'ev-1'}), 201);
    if (p.contains('/tostador/events/')) return http.Response(jsonEncode({'ok': true}), 200);
    if (p.endsWith('/resumen')) return http.Response(jsonEncode({'rol': 'owner', 'meses': []}), 200);
    if (p.endsWith('/comercial/vendedores')) {
      return http.Response(jsonEncode({
        'puede_editar': true,
        'equipo': [
          {'perfil': 'v-1', 'nombre': 'Vendedora Ejemplo', 'rol': 'staff', 'vendedor': true, 'porcentaje': 5, 'clientes': 3, 'comision_mes': 30},
          {'perfil': 'n-1', 'nombre': 'Nuevo Ejemplo', 'rol': 'staff', 'vendedor': false, 'clientes': 0},
        ],
      }), 200);
    }
    if (p.endsWith('/comercial/por-identificar')) {
      final desde = int.parse(req.url.queryParameters['offset'] ?? '0');
      return http.Response(jsonEncode({
        'hayMas': desde == 0,
        'filas': desde > 0
            ? [{'movimiento': 80, 'fecha': '2026-09-02', 'banco': 'EL ULTIMO', 'monto': 10, 'dias': 64}]
            : [
                {'movimiento': 12, 'fecha': '2026-11-05', 'banco': 'TRAN.CTAS.TERC.HK', 'operacion': '6011866', 'monto': 350, 'dias': 1},
                for (var i = 0; i < 19; i++) {'movimiento': 20 + i, 'fecha': '2026-11-01', 'banco': 'YAPE $i', 'monto': 90.5, 'dias': 5},
              ],
      }), 200);
    }
    if (p.endsWith('/sugerir-categoria')) return http.Response(jsonEncode({'categoria': 'Transporte', 'por': 'ultimo_gasto'}), 200);
    if (p.endsWith('/finca/aportantes')) {
      return http.Response(jsonEncode({'aportantes': ['Jared Ejemplo Uno', 'Misael Ejemplo', 'Misael Ejemplo Dos']}), 200);
    }
    if (p.endsWith('/finca/inversiones')) {
      return http.Response(jsonEncode({
        'filas': [
          {'id': 'CAP-0001', 'fecha': '2026-11-13', 'monto': 3500, 'quien': 'Jared Ejemplo', 'para': 'Equipo', 'descripcion': 'Secadora solar',
           'como': 'Transferencia al BCP', 'estado': 'Conciliado', 'operacion': '7900001'},
        ],
        'total': 1, 'hayMas': false,
      }), 200);
    }
    if (p.contains('/registrar/')) return http.Response(jsonEncode({'ok': true, 'result': {'expense_id': 'EX-0001'}}), 200);
    return http.Response(jsonEncode({'pedidos': [], 'total': 0}), 200);
  }

  setUp(() {
    pedidos.clear();
    AdministracionService.olvidarMemoria(); // each test starts with an empty memory
    sugerencia = {'area': 'fulfillment', 'cost_centre': 'coffee', 'source': 'to_review'};
    marcadas = ['farm', 'sourcing', 'production', 'commercial', 'fulfillment', 'finance'];
    sinComercial = false;
    comprasExtra = [];
    gastosExtra = [];
    dotenv.testLoad(fileInput: 'API_BASE_URL=https://api.test\nBUSINESS_ID=BIZ-002');
  });

  // Registrar gasto sin área fija ya no tiene botón (cada proceso tiene el suyo); el formulario se abre directo.
  Future<void> abrirGasto(WidgetTester tester) async {
    abrirFormularioParaPruebas(tester.element(find.byType(AdministracionTab)), 'gasto');
    await tester.pumpAndSettle();
  }

  Future<void> entrarFinanzas(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
  }

  Future<void> abrir(WidgetTester tester, {required String rol}) async {
    // An iPhone-sized screen (390 x 844 points).
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    esDuenoMock = rol == 'owner';
    SharedPreferences.setMockInitialValues({'business_role': rol, 'mi_area_elegidas': marcadas});
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AdministracionTab())));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
  }

  testWidgets('only the processes (no title or tabs since 5 Nov 2026); staff ask, only the owner sees money buttons', (tester) async {
    await abrir(tester, rol: 'staff');
    expect(find.text('Administración'), findsNothing); // the top bar of the app says it (5 Nov 2026)
    for (final t in ['Procesos', 'Resumen']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Pendientes'), findsNothing);
    expect(find.text('Solicitudes'), findsNothing);
    // Registrar: one card per process, with its summary, and Registrar gasto below.
    // Each card shows its 2 most important data; the other 2 are inside.
    for (final t in ['Comercialización', 'Producción', 'Compras', 'Café verde', 'Café tostado', '760 kg', 'Comprado', 'Sin precio']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    for (final t in ['Lotes de tostado este mes', 'Merma', 'En almacén', 'Última compra']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    // Registrar gasto and the cash withdrawal live inside the processes (3 Nov 2026).
    expect(find.text('Registrar gasto'), findsNothing);
    // Always 4 data per process; staff never see money.
    expect(find.text('Por pagar'), findsNothing);
    expect(find.text('Adelantos abiertos'), findsNothing);
    expect(find.text('Registrar retiro de efectivo'), findsNothing);
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Registrar compra', 'Solicitar adelanto', 'Registrar proveedor', 'Registrar gasto', 'Adelantos', 'Pedro Ramírez Ñique']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('Pagar compras'), findsNothing);
    expect(find.text('Ingreso de dinero'), findsNothing);
  });

  testWidgets('Compras requests the payment; Finanzas pays and has the cash withdrawal', (tester) async {
    await abrir(tester, rol: 'owner');
    for (final t in ['Comprado', 'S/ 300']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('Adelantos abiertos'), findsNothing); // inside Compras, not on the card
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Pagar compras'), findsNothing);
    expect(find.text('Registrar retiro de efectivo'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await entrarFinanzas(tester);
    for (final t in ['Registrar retiro de efectivo', 'Registrar proveedor', 'Pendientes', 'Movimientos', 'Pedro Ramírez Ñique']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Compras, Gastos and Adelantos are one list now (18 Nov 2026).
    for (final t in ['Compras', 'Gastos', 'Adelantos']) {
      expect(find.text(t), findsNothing, reason: t);
    }
  });

  testWidgets('an advance is a request: no payment fields', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solicitar adelanto'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Para'), findsOneWidget);
    expect(find.textContaining('Cómo se'), findsNothing);
    expect(find.textContaining('Número de operación'), findsNothing);
  });

  testWidgets('two requested compras of the same provider are paid together with one payment (21 Nov 2026)', (tester) async {
    comprasExtra = [
      {'id': 'PU-0005', 'entrega': 'DL-0005', 'fecha': '2026-11-05', 'agricultor': 'Pedro Ramírez Ñique', 'kg': 40, 'total': 700, 'pagado': 0, 'debe': 700,
       'monto': 700, 'metodo': 'transfer', 'solicitud': 10, 'estado': 'Pendiente', 'espera': 0},
    ];
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Pedro Ramírez Ñique').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique').first);
      await tester.pumpAndSettle();
      expect(find.text('Pagar compra'), findsOneWidget); // one at a time still works
      await tester.tap(find.textContaining('Pagar las 2 compras juntas'));
      await tester.pumpAndSettle();
      expect(find.text('Pagar compras juntas'), findsOneWidget);
      expect(find.textContaining('PU-0001'), findsWidgets);
      expect(find.textContaining('PU-0005'), findsWidgets);
      expect(find.textContaining('Número de operación'), findsNothing); // never asked
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      if (find.text('Después').evaluate().isNotEmpty) {
        await tester.tap(find.text('Después'));
        await tester.pumpAndSettle();
      }
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pagoVarias'));
    expect(jsonDecode(r.body)['compraIds'], ['PU-0001', 'PU-0005']);
    expect(jsonDecode(r.body)['metodo'], 'transfer');
  });

  testWidgets('the rest of a gasto paid in part waits in its area until Solicitar pago del resto (21 Nov 2026)', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final g = {'id': 'EX-0022', 'category': 'Insumos', 'amount': 730, 'expense_date': '2026-11-19', 'status': 'Pendiente de pago',
      'pagado': 700, 'falta': 30, 'resto_solicitado': false};
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => abrirDetalleGastoParaPruebas(context, g), child: const Text('abrir')))),
      )));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Falta pagar'), findsOneWidget);
      expect(find.textContaining('lo que falta queda aquí'), findsOneWidget);
      expect(find.byTooltip('Más opciones'), findsNothing); // paid in part: no Editar or Anular
      await tester.tap(find.text('Solicitar pago del resto'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/solicitarRestoGasto'));
    expect(jsonDecode(r.body)['gastoId'], 'EX-0022');
    expect(find.text('Solicitar pago del resto'), findsNothing);
  });

  testWidgets('two gastos of the same provider are paid together; a gasto paid in part shows what is left (21 Nov 2026)', (tester) async {
    gastosExtra = [
      {'id': 'EX-0024', 'fecha': '2026-11-19', 'categoria': 'Insumos', 'monto': 2960, 'estado': 'Pendiente', 'espera': 1,
       'proveedor_id': 'P-0039', 'proveedor': 'Agro Ejemplo'},
      {'id': 'EX-0022', 'fecha': '2026-11-19', 'categoria': 'Abono', 'monto': 30, 'total': 730, 'pagado': 700, 'en_parte': true,
       'estado': 'Pendiente', 'espera': 1, 'proveedor_id': 'P-0039', 'proveedor': 'Agro Ejemplo'},
    ];
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Abono'), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abono'));
      await tester.pumpAndSettle();
      expect(find.text('Falta pagar'), findsOneWidget);
      expect(find.text('Ya pagado'), findsOneWidget);
      expect(find.text('Editar gasto'), findsNothing); // paid in part: it cannot be changed
      await tester.tap(find.textContaining('Pagar los 2 gastos juntos'));
      await tester.pumpAndSettle();
      expect(find.text('Pagar gastos juntos'), findsOneWidget);
      expect(find.textContaining('Número de operación'), findsNothing);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      if (find.text('Después').evaluate().isNotEmpty) {
        await tester.tap(find.text('Después'));
        await tester.pumpAndSettle();
      }
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pagoGastos'));
    expect(jsonDecode(r.body)['gastos'], [{'id': 'EX-0024'}, {'id': 'EX-0022'}]);
  });

  testWidgets('Pagar gasto asks the amount (empty = what is left)', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar gasto'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Monto (S/)'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '100');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      if (find.text('Después').evaluate().isNotEmpty) {
        await tester.tap(find.text('Después'));
        await tester.pumpAndSettle();
      }
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pagoGasto'));
    expect(jsonDecode(r.body)['gastoId'], 'EX-0001');
    expect(jsonDecode(r.body)['monto'], 100);
  });

  testWidgets('Pagar gasto opens with the total of the gasto already filled in', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar gasto'));
      await tester.pumpAndSettle();
      // Sin escribir nada: se guarda con el total del gasto.
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      if (find.text('Después').evaluate().isNotEmpty) {
        await tester.tap(find.text('Después'));
        await tester.pumpAndSettle();
      }
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pagoGasto'));
    expect(num.parse('${jsonDecode(r.body)['monto']}'), 120);
  });

  testWidgets('a single requested compra has no "pay together" option', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('compras juntas'), findsNothing);
  });

  testWidgets('the owner approves an advance in Finanzas, choosing how it is paid', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Misael Cusi')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      await tester.tap(find.text('Misael Cusi'));
      await tester.pumpAndSettle();
      expect(find.text('Rechazar'), findsOneWidget); // two actions: a small menu
      await tester.tap(find.text('Aprobar y entregar'));
      await tester.pumpAndSettle();
      expect(find.text('Aprobar adelanto'), findsOneWidget);
      await tester.tap(find.text('Efectivo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/aprobarAdelanto'));
    expect(jsonDecode(r.body)['solicitudId'], 'SOL-0001');
  });

  testWidgets('a comprobante shared with the Finanzas area opens what is por pagar, marks the matching amount, and becomes the evidence of the payment', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    esDuenoMock = true;
    SharedPreferences.setMockInitialValues({'business_role': 'owner', 'mi_area_elegidas': marcadas});
    ComprobanteService.leerTextoParaPruebas = (_) async => 'Transferencia exitosa\nMonto S/ 300.00\nNúmero de operación: 556677';
    addTearDown(() => ComprobanteService.leerTextoParaPruebas = null);
    final carpeta = Directory.systemTemp.createTempSync('comprobante');
    addTearDown(() => carpeta.existsSync() ? carpeta.deleteSync(recursive: true) : null);
    final f = File('${carpeta.path}/compartido_1.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => pagarConComprobante(context, f.path), child: const Text('abrir')))),
      )));
      await tester.tap(find.text('abrir'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué se pagó?'), findsOneWidget);
      expect(find.textContaining('Comprobante de S/ 300'), findsOneWidget);
      expect(find.textContaining('Nº de operación 556677'), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsNothing); // no report while choosing
      expect(find.textContaining('Coincide el monto · S/ 300 · PU-0001'), findsOneWidget);
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar compra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('¿Subir la evidencia?'), findsNothing); // the shared comprobante is the evidence
    final ev = pedidos.lastWhere((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST');
    expect(jsonDecode(ev.body)['tipo'], 'purchase');
    expect(jsonDecode(ev.body)['id'], 'PU-0001');
    expect(find.text('¿Qué se pagó?'), findsNothing); // paid: back where it was
    expect(f.existsSync(), isFalse); // and the temporary copy is gone
  });

  testWidgets('Finanzas remembers the last record opened, and a shared comprobante can go straight to it (18 Nov 2026)', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    esDuenoMock = true;
    SharedPreferences.setMockInitialValues({'business_role': 'owner', 'mi_area_elegidas': marcadas});
    ComprobanteService.leerTextoParaPruebas = (_) async => 'Monto S/ 300.00';
    addTearDown(() => ComprobanteService.leerTextoParaPruebas = null);
    final carpeta = Directory.systemTemp.createTempSync('comprobante');
    addTearDown(() => carpeta.existsSync() ? carpeta.deleteSync(recursive: true) : null);
    // Opening a compra in Finanzas saves it as the last record.
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => abrirFinanzas(context), child: const Text('abrir')))),
      )));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final ultimo = (await tester.runAsync(() => UltimoRegistro.leer(ApiService.businessId)))!;
    expect(ultimo.clase, 'finanzas');
    expect(ultimo.tipo, 'purchase');
    expect(ultimo.titulo, 'Compra · Pedro Ramírez Ñique');
    // A comprobante shared for it: Finanzas opens that compra at once.
    final f = File('${carpeta.path}/compartido_9.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(key: const ValueKey('compartir'), home: Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(
            onPressed: () => pagarConComprobante(context, f.path, tipo: ultimo.tipo, fila: ultimo.fila), child: const Text('compartir')))),
      )));
      await tester.tap(find.text('compartir'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Pagar compra'), findsOneWidget);
    expect(find.text('Compra · Pedro Ramírez Ñique'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a comprobante shared for something already paid is uploaded as its evidence, without the gallery', (tester) async {
    // General Manager, 9 Nov 2026: in "¿Qué se pagó?" the selected image could not be uploaded to a payment already made.
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    esDuenoMock = true;
    SharedPreferences.setMockInitialValues({'business_role': 'owner', 'mi_area_elegidas': marcadas});
    ComprobanteService.leerTextoParaPruebas = (_) async => 'Monto S/ 400.00';
    addTearDown(() => ComprobanteService.leerTextoParaPruebas = null);
    final carpeta = Directory.systemTemp.createTempSync('comprobante');
    addTearDown(() => carpeta.existsSync() ? carpeta.deleteSync(recursive: true) : null);
    final f = File('${carpeta.path}/compartido_2.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => pagarConComprobante(context, f.path), child: const Text('abrir')))),
      )));
      await tester.tap(find.text('abrir'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Agricultor Pagado'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Agricultor Pagado'));
      await tester.pumpAndSettle();
      expect(find.text('Subir evidencia'), findsNothing);
      await tester.tap(find.text('Subir este comprobante'));
      await tester.pumpAndSettle();
      expect(find.text('Tomar foto'), findsNothing); // no camera or gallery: the shared image is the one
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final ev = pedidos.lastWhere((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST');
    expect(jsonDecode(ev.body)['tipo'], 'purchase');
    expect(jsonDecode(ev.body)['id'], 'PU-0003');
    expect(base64Decode(jsonDecode(ev.body)['archivoBase64'] as String), [0xFF, 0xD8, 0xFF, 0xD9]);
    expect(find.text('¿Qué se pagó?'), findsNothing); // done: back where it was
    expect(f.existsSync(), isFalse);
  });

  testWidgets('Finanzas pays a compra by transfer without asking for the operation number (the bank fills it in)', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      expect(find.text('Subir evidencia'), findsOneWidget); // the row opens what can be done with it
      await tester.tap(find.text('Pagar compra'));
      await tester.pumpAndSettle();
      expect(find.text('Pagar compra'), findsOneWidget);
      expect(find.text('Transferencia'), findsOneWidget);
      expect(find.textContaining('Número de operación'), findsNothing);
      // Where the money goes (General Manager, 5 Nov 2026): Transferencia shows the account, Yape the wallet number.
      expect(find.text('Para pagar a Pedro Ramírez Ñique'), findsOneWidget);
      expect(find.text('191-0000000-0-00'), findsOneWidget);
      expect(find.text('955000000'), findsNothing);
      await tester.tap(find.text('Yape'));
      await tester.pumpAndSettle();
      expect(find.text('955000000'), findsOneWidget);
      expect(find.textContaining('a nombre de Ana Ejemplo'), findsOneWidget);
      expect(find.text('191-0000000-0-00'), findsNothing);
      await tester.tap(find.byTooltip('Copiar'));
      await tester.pump();
      expect(find.text('Copiado: 955000000'), findsOneWidget);
      await tester.tap(find.text('Efectivo'));
      await tester.pumpAndSettle();
      expect(find.text('Para pagar a Pedro Ramírez Ñique'), findsNothing); // cash: nothing to show
      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      // After paying, the evidence is offered at once (the row then leaves Finanzas).
      expect(find.text('¿Subir la evidencia?'), findsOneWidget);
      await tester.tap(find.text('Después'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pago'));
    final body = jsonDecode(r.body) as Map;
    expect(body['compraId'], 'PU-0001');
    expect(body['metodo'], 'transfer');
    expect(body.containsKey('operacion'), isFalse);
  });

  testWidgets('Proveedor asks what a farmer sells only for a farmer', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Vende'), findsNothing);
      await tester.tap(find.text('Agricultor'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Vende'), findsOneWidget);
    expect(find.text('Lo recoge (comprador) (opcional)'), findsOneWidget);
  });

  testWidgets('the expense form asks for what is missing before sending anything', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsOneWidget);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Falta: Monto (S/)'), findsOneWidget); // Combustible is already chosen
    expect(pedidos.where((r) => r.url.path.contains('/registrar/')), isEmpty);
  });

  testWidgets('the expense form is a request: category, amount, description; no payment fields', (tester) async {
    await abrir(tester, rol: 'staff');
    await abrirGasto(tester);
    await tester.pumpAndSettle();
    // 16 categories as chips: the description may sit below the first screen.
    await tester.drag(find.text('Monto (S/)'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final yCategoria = tester.getTopLeft(find.text('Categoría')).dy;
    final yMonto = tester.getTopLeft(find.text('Monto (S/)')).dy;
    final yDescripcion = tester.getTopLeft(find.text('Descripción (opcional)')).dy;
    expect(yCategoria < yMonto && yMonto < yDescripcion, isTrue);
    expect(find.text('Cómo se pagó'), findsNothing);
    expect(find.textContaining('Número de operación'), findsNothing);
    expect(find.text('Más opciones'), findsOneWidget);
    expect(find.textContaining('Fecha: hoy'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsWidgets);
    expect(find.text('Registrar gasto'), findsOneWidget); // the form title repeats the button name
  });

  testWidgets('choosing a category fills the area from the database', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Combustible'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Área: Logística'), findsOneWidget);
  });

  testWidgets('Personal is under Ver más categorías even if the database marks it main', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Personal'), findsNothing);
    await tester.tap(find.text('Ver más categorías'));
    await tester.pumpAndSettle();
    expect(find.text('Personal'), findsOneWidget);
  });

  testWidgets('Registrar gasto opens with Combustible first and already chosen', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).toList();
    expect((chips.first.label as Text).data, 'Combustible');
    expect(chips.first.selected, isTrue);
    expect(find.textContaining('Gasolina y petróleo'), findsOneWidget);
  });

  testWidgets('main categories first, the rest behind "Ver más", and what goes in the chosen one', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Transporte'), findsOneWidget);
    expect(find.text('Flete'), findsNothing);
    expect(find.text('Operativo'), findsNothing);
    await tester.tap(find.text('Transporte'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pasajes y movilidad'), findsOneWidget);
    expect(find.textContaining('No va aquí: Gasolina'), findsOneWidget);
    await tester.tap(find.text('Ver más categorías'));
    await tester.pumpAndSettle();
    expect(find.text('Flete'), findsOneWidget);
    expect(find.text('Ver más categorías'), findsNothing);
  });

  testWidgets('fuel: no "Para qué" question; the area is left to the database', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Para qué fue'), findsNothing);
      expect(find.textContaining('(automático)'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '50');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    final body = jsonDecode(r.body) as Map;
    expect(body['categoria'], 'Combustible');
    expect(body.containsKey('paraQue'), isFalse);
    expect(body.containsKey('area'), isFalse);
  });

  testWidgets('fuel: a purchase that day sets the area with no question', (tester) async {
    sugerencia = {'area': 'sourcing', 'cost_centre': 'coffee', 'source': 'same_day', 'delivery_id': 'DL-0009'};
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Combustible'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Para qué fue'), findsNothing);
    expect(find.textContaining('Área: Compras (automático)'), findsOneWidget);
  });

  testWidgets('the owner says what fuel nobody could place was for, from its detail in Finanzas', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Gas')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      expect(find.textContaining('Logística por revisar'), findsOneWidget);
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir para qué fue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compra de café'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/corregirArea'));
    expect(jsonDecode(r.body), containsPair('area', 'sourcing'));
    expect(jsonDecode(r.body), containsPair('gastoId', 'EX-0001'));
  });

  testWidgets('a gasto whose area is known has no Elegir para qué fue', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Mano de obra')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mano de obra'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Elegir para qué fue'), findsNothing);
  });

  testWidgets('choosing a farmer: a search screen in pages, closed with the X, nothing chosen', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor'));
      await tester.pumpAndSettle();
      expect(find.text('Buscar por nombre o apodo'), findsOneWidget);
      expect(find.text('Agricultor 00'), findsOneWidget);
      expect(find.text('Agricultor 25'), findsNothing); // only the first page
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Guardar'), findsOneWidget); // back in the form
    expect(find.text('Pedro Ramírez Ñique'), findsNothing);
  });

  testWidgets('scrolling down loads the next page of people', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Agricultor 25'), 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Agricultor 25'), findsOneWidget);
    expect(pedidos.where((r) => r.url.path.endsWith('/personas/buscar')).map((r) => r.url.queryParameters['offset']).toSet(), containsAll(['0', '20']));
  });

  testWidgets('the coffee button says it records coffee we received', (tester) async {
    await abrir(tester, rol: 'staff');
    expect(find.text('Registrar entrega'), findsNothing);
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Registrar compra'), findsOneWidget); // the form title repeats the button
  });

  testWidgets('Registrar compra does not ask who collected it', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Recogido por'), findsNothing);
    expect(find.text('Agricultor'), findsOneWidget);
  });

  testWidgets('choosing a farmer by nickname fills the field', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'chato');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Agricultor 00'), findsNothing);
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Guardar'), findsOneWidget);
    expect(find.text('Pedro Ramírez Ñique'), findsOneWidget);
    final pedidosBuscar = pedidos.where((r) => r.url.path.endsWith('/personas/buscar'));
    expect(pedidosBuscar.every((r) => r.url.queryParameters['rol'] == 'agricultor'), isTrue);
  });

  testWidgets('Otro asks what it was before sending', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await abrirGasto(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver más categorías'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Otro'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '30');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Escribe en Descripción qué fue'), findsOneWidget);
    expect(pedidos.where((r) => r.url.path.contains('/registrar/')), isEmpty);
  });

  Future<void> abrirPantalla(WidgetTester tester, Widget pantalla) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: pantalla));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
  }

  testWidgets('Mi área shows the area costs by month and the latest expenses, principal marked', (tester) async {
    await abrirPantalla(tester, const MiAreaScreen());
    expect(find.text('Logística · principal'), findsOneWidget);
    expect(find.text('2026-11 · S/ 120.00'), findsOneWidget);
    expect(find.textContaining('por pagar S/ 120.00'), findsOneWidget);
    expect(find.text('Flete · S/ 120.00'), findsOneWidget);
  });

  testWidgets('Mi área: several areas at once, and Todas', (tester) async {
    await abrirPantalla(tester, const MiAreaScreen());
    expect(find.text('Lobato'), findsNothing);
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.queryParameters['area'], 'fulfillment,sourcing');
    expect(find.textContaining('Compras · Lobato'), findsOneWidget); // the area shows on each expense
    expect(find.textContaining('Logística · Envío a Lima'), findsOneWidget);
    await http.runWithClient(() async {
      await tester.tap(find.text('Logística · principal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle(); // the last one stays chosen
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.queryParameters['area'], 'sourcing');
    await http.runWithClient(() async {
      await tester.tap(find.text('Todas'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.queryParameters['area'], 'todas');
  });

  testWidgets('Perfil: staff see their areas and Mi área, not Equipo', (tester) async {
    await abrirPantalla(tester, const PerfilScreen(businessId: 'BIZ-002', businessName: 'Finca Rosal', esDueno: false));
    expect(find.text('Logística · principal'), findsOneWidget);
    expect(find.text('Compras'), findsOneWidget);
    expect(find.text('Mi área'), findsOneWidget);
    expect(find.text('Equipo'), findsNothing);
  });

  testWidgets('Perfil: tapping an area ticks it (no new screen); Mi área opens with the ticked ones', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await abrirPantalla(tester, const PerfilScreen(businessId: 'BIZ-002', businessName: 'Finca Rosal', esDueno: true));
    expect(find.textContaining('ves todas'), findsNothing);
    expect(find.text('Logística'), findsOneWidget); // the principal is ticked at the start, in the Mi área line
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.byType(MiAreaScreen), findsNothing); // stays in Perfil
    expect(find.text('Logística + Compras'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getStringList('mi_area_elegidas'), containsAll(['fulfillment', 'sourcing']));
    await http.runWithClient(() async {
      await tester.tap(find.text('Mi área'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.byType(MiAreaScreen), findsOneWidget);
    expect(pedidos.last.url.queryParameters['area']!.split(',').toSet(), {'fulfillment', 'sourcing'});
  });

  testWidgets('Perfil: owners open Equipo and see each person with role and areas', (tester) async {
    await abrirPantalla(tester, const PerfilScreen(businessId: 'BIZ-002', businessName: 'Finca Rosal', esDueno: true));
    await http.runWithClient(() async {
      await tester.tap(find.text('Equipo'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Persona Uno'), findsOneWidget);
    expect(find.text('Dueño · Finanzas (principal)'), findsOneWidget);
    expect(find.text('Invitar y solicitudes'), findsOneWidget);
  });

  testWidgets('Áreas de una persona: suggested areas ticked, three areas with one principal, saved', (tester) async {
    await abrirPantalla(tester, const AreasPersonaScreen(persona: {'profile_id': '11111111-2222-3333-4444-555555555555', 'name': 'Persona Uno', 'areas': []}));
    expect(find.text('Sugerida · 4 registros'), findsOneWidget);
    expect(find.text('Principal'), findsOneWidget); // Compras, the most used
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Estrategia'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Estrategia'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Confirmar'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/areasPersona'));
    final body = jsonDecode(r.body) as Map;
    expect((body['areas'] as List).toSet(), {'sourcing', 'farm', 'strategy'});
    expect(body['principal'], 'sourcing');
  });

  testWidgets('Áreas de una persona: the X closes without saving', (tester) async {
    await abrirPantalla(tester, const AreasPersonaScreen(persona: {'profile_id': '11111111-2222-3333-4444-555555555555', 'name': 'Persona Uno', 'areas': []}));
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.where((r) => r.url.path.contains('/registrar/')), isEmpty);
  });

  testWidgets('tapping outside a field hides the keyboard', (tester) async {
    await abrir(tester, rol: 'owner');
    await abrirGasto(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EditableText).first); // the amount field
    await tester.pumpAndSettle();
    bool tecladoAbierto() => tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus;
    expect(tecladoAbierto(), isTrue);
    await tester.tapAt(const Offset(4, 600)); // the empty margin beside the fields
    await tester.pumpAndSettle();
    expect(tecladoAbierto(), isFalse);
  });

  testWidgets('the X closes the form without saving', (tester) async {
    await abrir(tester, rol: 'owner');
    await abrirGasto(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Guardar'), findsNothing);
    expect(find.text('Comercialización'), findsOneWidget); // back on the process cards
    expect(pedidos.where((r) => r.url.path.contains('/registrar/')), isEmpty);
  });

  test('each send has its own retry key, long enough for the database', () {
    final a = AdministracionService.nuevaClave('gasto');
    final b = AdministracionService.nuevaClave('gasto');
    expect(a, isNot(b));
    expect(a.length, inInclusiveRange(8, 80));
  });

  test('a form sends to the business route with the retry key', () async {
    await http.runWithClient(() async {
      final r = await AdministracionService.registrar('gasto', {'monto': 80}, clave: 'gasto-123-abcdefgh');
      expect(r.isSuccess, isTrue);
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.single;
    expect(req.url.toString(), 'https://api.test/api/administracion/BIZ-002/registrar/gasto');
    expect(jsonDecode(req.body), {'monto': 80, 'clientRef': 'gasto-123-abcdefgh'});
  });

  // General Manager, 5 Nov 2026: Tostar café opens the form to start roasting, with the product's lot chosen; the event is
  // created inside and started in the same step.
  testWidgets('Tostar café: the product\'s lot is chosen, no date, and Iniciar tueste creates and starts the roast', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tostado').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tostar café'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Geisha'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.path, endsWith('/tostador/green-lots'));
    expect(pedidos.any((r) => r.url.path.endsWith('/produccion/lote-del-producto') && r.url.queryParameters['producto'] == 'prod-geisha'), isTrue);
    expect(find.text('Tostar café · Geisha'), findsOneWidget);
    expect(find.textContaining('L-9 · Geisha · 2026 · 24 kg · lote del producto'), findsOneWidget);
    for (final t in ['Fecha / hora', 'Estimado de salida (opcional)', 'Crear evento']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    await http.runWithClient(() async {
      await tester.enterText(find.byType(TextField).first, '10');
      await tester.pump();
      await tester.tap(find.text('Iniciar tueste'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final crear = pedidos.lastWhere((r) => r.url.path.endsWith('/tostador/events/create'));
    expect(jsonDecode(crear.body), containsPair('green_lot_id', 'gl-9'));
    expect(jsonDecode(crear.body), containsPair('green_in_kg', 10));
    final iCrear = pedidos.indexOf(crear);
    final iIniciar = pedidos.indexWhere((r) => r.url.path.endsWith('/tostador/events/ev-1/start-admin'));
    expect(iIniciar > iCrear, isTrue, reason: 'started right after it was created');
    expect(find.text('Tueste iniciado ✓ 10 kg de L-9'), findsOneWidget);
  });

  testWidgets('Producción shows the green lots and the roasts, with Iniciar and Finalizar', (tester) async {
    await abrir(tester, rol: 'staff');
    // A tall iPhone-wide screen: with the sacks and bags drawn (6 Nov 2026) every card is taller.
    tester.view.physicalSize = const Size(1170, 6000);
    await tester.pumpAndSettle();
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Opens on Café verde, the first tab, then Tostado, Proveedores and Gastos (4 Nov 2026).
    // "Tuestes" is now "Lotes de tostado" and "Lotes" is "Café verde" (4 Nov 2026).
    expect(find.text('Tuestes'), findsNothing);
    expect(find.text('Lotes'), findsNothing);
    for (final t in ['L-1', 'Catimor · Cosecha 2026']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Sacks of 69 kg (6 Nov 2026): full sacks + loose kg, never rounded up; the kg stay; no bar or % any more.
    expect(find.text('11 sacos + 1 kg · 760 kg de 1,000 kg'), findsOneWidget); // 760 = 11 × 69 + 1
    final semantica = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp(r'^L-1.*11 sacos \+ 1 kg', dotAll: true)), findsOneWidget); // the drawn sacks say what they show
    semantica.dispose();
    expect(find.text('6 sacos + 0 kg · 414 kg de 1,000 kg'), findsNothing);
    expect(find.text('6 sacos · 414 kg de 1,000 kg'), findsOneWidget); // L-7: exactly 6 sacks
    await tester.scrollUntilVisible(find.text('2 sacos + 2 kg · 140 kg de 1,000 kg'), 200, scrollable: find.byType(Scrollable).last); // L-8
    expect(find.text('2 sacos + 2 kg · 140 kg de 1,000 kg'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Tostar café'), -200, scrollable: find.byType(Scrollable).last); // back to the top
    expect(find.text('1 saco = 69 kg de café verde · según la app, sin contar'), findsOneWidget);
    expect(find.text('76%'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    // A roast in progress shows under Tostar café and Registrar gasto on every tab, with its counter (5 Nov 2026).
    expect(find.text('Tostando · Omagua 250 g'), findsOneWidget);
    expect(find.textContaining('L-1 · 20 kg verde · desde'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+:\d{2}(:\d{2})?$')), findsOneWidget); // the running counter
    expect(find.text('Finalizar'), findsOneWidget);
    await tester.tap(find.text('Tostado').last);
    await tester.pump();
    // Roasted coffee by product, the same as the product screen (4 Nov 2026): each product with its kilos, its lots
    // and its roasts in progress or planned.
    for (final t in ['Tostar café', 'Registrar gasto', 'Essential', 'Omagua 250 g', 'Omagua 1 kg',
        'Martes 20 de octubre', 'Lunes 2 de noviembre', 'T-261020-1', 'Café verde L-8 · 28 bolsas + 4 kg · 340 kg', 'L-7',
        'Tostando', 'Programado']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Each roasted lot has its own code, and its green lot under the date (7 Nov 2026).
    expect(find.text('L-8'), findsNothing);
    // One card per product, like a green lot in Café verde, with its roasted lots inside (7 Nov 2026).
    expect(find.text('1 lote tostado'), findsNWidgets(2));
    final ficha = tester.getRect(find.ancestor(of: find.text('Essential'), matching: find.byType(Container)).first);
    for (final t in ['28 bolsas + 4 kg · 340 kg', 'T-261020-1', 'Martes 20 de octubre']) {
      expect(ficha.contains(tester.getCenter(find.text(t))), isTrue, reason: t);
    }
    // Only the date on each lot: everything here is roasted, so "Tostado" is not repeated (4 Nov 2026).
    expect(find.textContaining('Tostado el'), findsNothing);
    // No title or total on top, and the kilos only once: on the lot (4 Nov 2026).
    expect(find.text('Café tostado por producto'), findsNothing);
    expect(find.text('385 kg'), findsNothing);
    // Bags of 12 kg drawn on each roasted lot (6 Nov 2026): full bags + loose kg, then the kilos once.
    expect(find.text('28 bolsas + 4 kg · 340 kg'), findsOneWidget); // 340 = 28 × 12 + 4
    expect(find.text('+16'), findsNothing); // every bag is drawn, never summarized (6 Nov 2026)
    expect(find.text('340 kg'), findsNothing);
    expect(find.text('1 bolsa = 12 kg de café tostado · según la app, sin contar'), findsOneWidget);
    // In the order the database sends: the order of the Productos tab.
    final orden = ['Essential', 'Omagua 250 g', 'Omagua 1 kg'].map((t) => tester.getTopLeft(find.text(t)).dy).toList();
    expect(orden[0] < orden[1] && orden[1] < orden[2], isTrue);
    // A roasted lot opens its detail.
    await http.runWithClient(() async {
      await tester.tap(find.text('Martes 20 de octubre'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Lote de tostado', 'Café verde que entró', '100 kg', '80 kg', '20%', 'Asignado', '380 kg', 'Vendido', '40 kg', 'Disponible',
        'Tostadora Villa Rica', '13:00 min', 'T-261020-1']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    // What is available, drawn in 12 kg bags (6 Nov 2026).
    await tester.scrollUntilVisible(find.text('28 bolsas + 4 kg · 340 kg'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('28 bolsas + 4 kg · 340 kg'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Buen desarrollo'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Finca Rosal'), findsWidgets);
    expect(find.text('Temperatura de carga'), findsNothing); // not recorded, so not shown
    // Estado de lote, like the green lots (4 Nov 2026): the roast adds, each sale takes out, with the balance.
    await tester.scrollUntilVisible(find.text('Venta · pedido ORD-9'), 200, scrollable: find.byType(Scrollable).last);
    for (final t in ['Estado de lote', 'Tueste · Essential', '+380 kg', '−40 kg', 'Saldo 340 kg']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Each line in 12 kg bags too (6 Nov 2026): 380 = 31 × 12 + 8; 40 = 3 × 12 + 4.
    for (final t in ['31 bolsas + 8 kg', '3 bolsas + 4 kg']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/tostados/r8/cuenta')).url.queryParameters['offset'], '0');
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // No data on top, like Compras (4 Nov 2026): the Procesos card already shows it.
    for (final t in ['16.7%', '820 kg → 683 kg', '1 tostando ahora']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.text('Finalizar'), findsNWidgets(2)); // the roast in progress: on its counter and on its row (5 Nov 2026)
    expect(find.text('Iniciar'), findsOneWidget); // the planned one
  });

  testWidgets('Compras: each compra draws its coffee in 69 kg sacks, pergamino or cereza (6 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('1 saco + 31 kg'), findsOneWidget); // DL-0001: 100 kg of pergamino
    expect(find.text('50 kg'), findsOneWidget); // DL-0002: under one sack, a part-full sack and its kilos
    expect(tester.takeException(), isNull);
  });

  testWidgets('Café verde: each lot opens its detail; the Blend lot lists its compras with the estimate; Cerrar lote after the count', (tester) async {
    await abrir(tester, rol: 'owner');
    Future<void> tocar(Finder f) => http.runWithClient(() async {
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
        }, () => MockClient((req) async => responder(req)));
    await tocar(find.text('Producción'));
    expect(find.textContaining('Blend de Caturra · lote del Blend'), findsOneWidget);
    // The cards are taller with the sacks (6 Nov 2026): L-8 is further down.
    await tester.scrollUntilVisible(find.text('Essential'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Essential'), findsOneWidget);
    // Each Blend compra adds 80% of its parchment as estimated green to the lot by itself (4 Nov 2026).
    expect(find.text('2 compras · 71.0 kg de verde estimado'), findsOneWidget);
    // The actions are inside each lot's detail, not on the list (4 Nov 2026).
    expect(find.text('Agregar café al lote'), findsNothing);
    expect(find.text('Cerrar lote'), findsNothing);

    // L-8 is Essential's coffee: its detail has no action.
    await tocar(find.text('L-8'));
    expect(find.text('Lote L-8'), findsOneWidget);
    expect(find.text('Agregar café al lote'), findsNothing);
    expect(find.text('Cerrar lote'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // L-1: Cerrar lote, only after a count of 0 kg. The two fields are apart, never touching.
    await tocar(find.text('L-1'));
    expect(find.text('Agregar café al lote'), findsNothing);
    await tocar(find.text('Cerrar lote'));
    expect(find.text('¿Cerrar el lote L-1?'), findsOneWidget);
    final kg = tester.getRect(find.widgetWithText(TextField, 'Kilos que encontró el conteo'));
    final motivo = tester.getRect(find.widgetWithText(TextField, 'Motivo'));
    expect(motivo.top - kg.bottom, greaterThanOrEqualTo(12));
    await tester.enterText(find.widgetWithText(TextField, 'Kilos que encontró el conteo'), '120');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Cerrar lote'));
    await tester.pump();
    expect(find.textContaining('El conteo encontró café'), findsOneWidget);
    expect(pedidos.any((r) => r.url.path.endsWith('/cerrar')), isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Kilos que encontró el conteo'), '0');
    await tester.enterText(find.widgetWithText(TextField, 'Motivo'), 'Conteo del 5 nov: sin sacos');
    await tocar(find.widgetWithText(ElevatedButton, 'Cerrar lote'));
    final cierre = pedidos.lastWhere((r) => r.url.path.endsWith('/lotes-verdes/g1/cerrar'));
    expect(jsonDecode(cierre.body)['kgContados'], 0);
    expect(jsonDecode(cierre.body)['motivo'], 'Conteo del 5 nov: sin sacos');
    expect(find.text('Lote L-1'), findsNothing); // a closed lot goes back to the list

    // L-7, the Blend lot: its data and its account statement.
    await tocar(find.text('L-7'));
    for (final t in ['Lote L-7', 'Lote del Blend: crece con café pilado']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // One list, like an account statement: compras +, roasts and green sales −, with the balance after each line.
    for (final t in ['Saldo', 'Entradas', '+1,071.0 kg', 'Salidas', '−586 kg']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // The balance drawn in 69 kg sacks on top (6 Nov 2026): 484.96 kg = 7 × 69 + 2.
    expect(find.text('7 sacos + 2 kg'), findsOneWidget);
    final lista = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Compra DL-0008 · José Luis Gamboa Villano'), 200, scrollable: lista);
    for (final t in ['Estado de lote', '+57.6 kg', 'Saldo 485.0 kg']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('25'), findsOneWidget); // the count on the title is all the lines, not the page
    // What comes in is green and what goes out is orange (4 Nov 2026).
    expect(tester.widget<Text>(find.text('+57.6 kg')).style?.color, Colors.green.shade800);
    await tester.scrollUntilVisible(find.text('−100 kg'), 200, scrollable: lista);
    expect(tester.widget<Text>(find.text('−100 kg')).style?.color, Colors.orange.shade800);
    for (final t in ['Tueste · Blend de Caturra', 'Venta de café verde · pedido ORD-1', '−72 kg']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    // Each line in sacks too (6 Nov 2026): 72 kg = 1 saco + 3 kg; under one sack, only the kilos.
    expect(find.text('1 saco + 3 kg'), findsOneWidget);
    expect(find.text('1 saco + 31 kg'), findsOneWidget); // the roast of 100 kg
    // 20 lines a page: the second page is asked to the server only near the end of the list.
    final cuentas = () => pedidos.where((r) => r.url.path.endsWith('/lotes-verdes/g7/cuenta')).toList();
    expect(cuentas().map((r) => r.url.queryParameters['offset']), ['0']);
    expect(find.text('Entrada inicial'), findsNothing);
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Entrada inicial'), 300, scrollable: lista);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(cuentas().map((r) => r.url.queryParameters['offset']), ['0', '20']);
    for (final t in ['Tueste antiguo 19', '+1,000 kg', 'Saldo 1,000 kg']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('en total'), findsNothing); // no text at the end of a list
    expect(find.text('Compras del lote'), findsNothing);
    expect(find.text('Tuestes con este lote'), findsNothing);
    // No Agregar café al lote any more: the estimate is added by itself (4 Nov 2026).
    expect(find.text('Agregar café al lote'), findsNothing);
    expect(find.text('Cerrar lote'), findsNothing); // the Blend lot stays open
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff open a green lot and see its data, but not Cerrar lote', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      // Three buttons since Registrar proveedor (1 Dec 2026): the list starts lower.
      await tester.scrollUntilVisible(find.text('L-1'), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('L-1'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Lote L-1'), findsOneWidget);
    expect(find.text('Agregar café al lote'), findsNothing);
    expect(find.text('Cerrar lote'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Café comprado por procesar'), findsNothing); // removed from Café verde (4 Nov 2026)
  });

  testWidgets('Producción copies Compras: a Gastos tab after Proveedores, and the PDF button with its own report', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      final tabs = ['Café verde', 'Tostado', 'Proveedores', 'Gastos'].map((t) => tester.getCenter(find.text(t).last).dx).toList();
      for (var i = 1; i < tabs.length; i++) {
        expect(tabs[i], greaterThan(tabs[i - 1]));
      }
      // The long name gets the widest tab, so it is not shrunk on the iPhone (4 Nov 2026).
      double ancho(String t) => tester.getSize(find.ancestor(of: find.text(t).last, matching: find.byType(InkWell)).first).width;
      expect(ancho('Café verde'), greaterThan(ancho('Gastos')));
      expect(find.text('Lotes de tostado'), findsNothing); // the tab is "Tostado" now (4 Nov 2026)
      await tester.tap(find.text('Gastos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/gastos-area') && r.url.queryParameters['area'] == 'production'), isTrue);
    await http.runWithClient(() async {
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Generar reporte'), findsWidgets);
      await tester.tap(find.text('Generar PDF'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final hoy = DateTime.now();
    final mes = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}';
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/produccion/reporte'));
    expect(r.url.queryParameters, {'desde': mes, 'hasta': mes});
    expect(pedidos.any((r) => r.url.path.endsWith('/compras/reporte')), isFalse);
  });

  testWidgets('Finalizar asks the roasted kilos and never more than the green coffee', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tostado').last); // Café verde is the first tab now (4 Nov 2026)
      await tester.pump();
      await tester.tap(find.text('Finalizar').first); // the counter's, under the two buttons (5 Nov 2026)
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Kilos de café tostado'), '25');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalizar tueste'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No puede salir más que el café verde'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Kilos de café tostado'), '16,8');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Finalizar tueste'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.contains('/complete-admin'));
    expect(jsonDecode(req.body)['outKg'], 16.8);
  });

  testWidgets('a gasto from Producción always goes to the Producción area', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '45');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto'));
    expect(jsonDecode(req.body)['area'], 'production');
  });

  testWidgets('Registrar gasto: the optional Proveedor is chosen from the search and sent (6 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '120');
      final proveedor = find.text('Proveedor (opcional)');
      await tester.ensureVisible(proveedor);
      await tester.tap(proveedor);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      expect(find.text('Pedro Ramírez Ñique'), findsOneWidget); // shown in the field
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto'));
    expect(jsonDecode(req.body)['proveedorId'], 'P-0001');
    // The provider chose the category by itself (16 Nov 2026): its last gasto was Transporte.
    expect(jsonDecode(req.body)['categoria'], 'Transporte');
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/sugerir-categoria')).url.queryParameters['proveedor'], 'P-0001');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Registrar gasto: Proveedor goes first, above Categoría (16 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(tester.getTopLeft(find.text('Proveedor (opcional)')).dy, lessThan(tester.getTopLeft(find.text('Categoría')).dy));
  });

  testWidgets('a gasto without a provider sends none', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '45');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect((jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto')).body) as Map).containsKey('proveedorId'), isFalse);
  });

  testWidgets('cards in the GM\'s order (Comercialización, Producción, Compras, Finca), three in sight on an iPhone', (tester) async {
    await abrir(tester, rol: 'owner');
    final arriba = [for (final t in ['Comercialización', 'Producción', 'Compras']) tester.getTopLeft(find.text(t)).dy];
    expect(arriba, orderedEquals([...arriba]..sort()));
    // On the phone the app bar and the bottom tabs take about 190 points of the 844.
    final abajo = tester.getBottomLeft(find.text('S/ 300')).dy;
    expect(abajo, lessThan(844 - 190), reason: 'bottom of the Compras card at $abajo');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    expect(tester.getTopLeft(find.text('Finca')).dy, greaterThan(tester.getTopLeft(find.text('Compras')).dy));
  });

  testWidgets('Finca: owners Registrar inversión and see Inversiones with the bank state (14 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inversiones'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Registrar inversión', 'Jared Ejemplo', 'Conciliado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('S/ 3,500 · Equipo · Secadora solar · Transferencia al BCP · Nº de operación 7900001'), findsOneWidget);
    // The form: who are the owners (each once, name and first surname), what for, how it came.
    await http.runWithClient(() async {
      await tester.tap(find.text('Registrar inversión'));
      await tester.pumpAndSettle();
      for (final t in ['Quién aporta', 'Jared Ejemplo', 'Misael Ejemplo', 'Para qué', 'Equipo', 'Cómo llegó', 'Transferencia al BCP']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.text('Misael Ejemplo'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '3500');
      await tester.tap(find.text('Jared Ejemplo').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/inversion'));
    final body = jsonDecode(req.body);
    expect(body['monto'], 3500);
    expect(body['quien'], 'Jared Ejemplo');
    expect(body['para'], 'equipment');
    expect(body['como'], 'transfer');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finca: Registrar proveedor starts on Proveedor de servicios with its Nº de servicio, in the Finca area (16 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Área: Finca'), findsOneWidget);
      expect(find.text('Código de pago (Nº de servicio)'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'Luz Ejemplo');
      await tester.enterText(find.widgetWithText(TextField, 'Código de pago (Nº de servicio)'), '1234567');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/proveedor')).body);
    expect(body['rol'], 'service');
    expect(body['area'], 'farm');
    expect(body['codigo'], '1234567');
    expect(body['nombre'], 'Luz Ejemplo');
  });

  testWidgets('Finanzas: Registrar proveedor is a service provider with the account to transfer to; no Agricultor or Comprador (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Proveedor de servicios · Finanzas'), findsOneWidget);
      for (final t in ['Agricultor', 'Comprador', 'Proveedor de insumos', 'Vende']) {
        expect(find.text(t), findsNothing, reason: t);
      }
      for (final t in ['Cuenta', 'CCI', 'Yape o Plin', 'Banco (opcional)']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'Contadora Ejemplo');
      await tester.enterText(find.widgetWithText(TextField, 'Banco (opcional)'), 'BCP');
      await tester.enterText(find.widgetWithText(TextField, 'Número de cuenta'), '191-0000000-0-00');
      // Her monthly payment: the day and the fixed fee (18 Nov 2026).
      await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Monto fijo cada mes (S/) (opcional)'), 120,
          scrollable: find.ancestor(of: find.widgetWithText(TextField, 'Nombre'), matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Día de pago cada mes (1 a 28) (opcional)'), '5');
      await tester.enterText(find.widgetWithText(TextField, 'Monto fijo cada mes (S/) (opcional)'), '450');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/proveedorFinanzas')).body);
    expect(body['nombre'], 'Contadora Ejemplo');
    expect(body['tipoCuenta'], 'bank_account');
    expect(body['banco'], 'BCP');
    expect(body['numero'], '191-0000000-0-00');
    expect('${body['dia']}', '5');
    expect('${body['monto']}', '450');
    expect(body.containsKey('rol'), isFalse);
  });

  testWidgets('Personal (1 Dec 2026): owners see the card, the staff with sueldo and day, and Registrar personal', (tester) async {
    marcadas = ['finance', 'people'];
    addTearDown(() => marcadas = ['farm', 'sourcing', 'production', 'commercial', 'fulfillment', 'finance']);
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Personal'), 200, scrollable: find.byType(Scrollable).last);
    for (final t in ['Personal', 'Sueldos al mes', 'S/ 2,100']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    await http.runWithClient(() async {
      await tester.tap(find.text('Personal').first);
      await tester.pumpAndSettle();
      // The list: name, day and account (only its last digits), and the sueldo at the right edge.
      for (final t in ['Ana Ejemplo', 'Día 5 · Cuenta ··0-12', 'S/ 1,200', 'Beto Ejemplo', 'Día 15 · sin cuenta', 'S/ 900']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tester.tap(find.text('Registrar personal'));
      await tester.pumpAndSettle();
      expect(find.text('Sueldo de cada mes · lo paga Finanzas'), findsOneWidget);
      // The person is chosen from the team (their app account); the name is never typed.
      expect(find.widgetWithText(TextField, 'Nombre'), findsNothing);
      expect(find.text('Dario Ejemplo'), findsOneWidget);
      await tester.tap(find.text('Carla Ejemplo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Sueldo cada mes (S/)'), '1300');
      await tester.enterText(find.widgetWithText(TextField, 'Día de pago cada mes (1 a 28)'), '10');
      await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Número de cuenta (opcional)'), 120,
          scrollable: find.ancestor(of: find.widgetWithText(TextField, 'Sueldo cada mes (S/)'), matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Número de cuenta (opcional)'), '191-1111111-0-00');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/personal')).body);
    expect(body['perfilId'], 'u-carla');
    expect(body.containsKey('nombre'), isFalse);
    expect('${body['monto']}', '1300');
    expect('${body['dia']}', '10');
    expect(body['tipoCuenta'], 'bank_account');
    expect(body['numero'], '191-1111111-0-00');
  });

  testWidgets('Finca: a gasto a crédito is registered, shows A crédito, and Solicitar pago sends it to Finanzas (19 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      expect(find.text('A crédito'), findsOneWidget); // the row's label
      await tester.tap(find.text('Insumos'));
      await tester.pumpAndSettle();
      expect(find.text('A crédito: Finanzas lo paga cuando se solicite el pago.'), findsOneWidget);
      expect(find.text('Agregar foto'), findsOneWidget);
      await tester.tap(find.text('Solicitar pago'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/solicitarPagoGasto')).body)['gastoId'], 'EX-0004');
    expect(find.text('Solicitar pago'), findsNothing); // asked: it now waits in Finanzas
    expect(find.text('Pendiente'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Registering a gasto a crédito marks it right after it is saved.
    await http.runWithClient(() async {
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '900');
      await tester.tap(find.text('A crédito (se paga después)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final gasto = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto')).body) as Map;
    expect(gasto.containsKey('pago'), isFalse);
    expect(jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gastoCredito')).body)['gastoId'], 'EX-0001');
    expect(find.textContaining('Gasto registrado a crédito ✓'), findsOneWidget);
  });

  testWidgets('an unpaid gasto can be edited or cancelled from its detail; a paid one cannot (19 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      // Paid: no Editar or Anular.
      await tester.tap(find.text('Mano de obra'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Más opciones'), findsNothing); // paid: no Editar or Anular
      await tester.pageBack();
      await tester.pumpAndSettle();
      // A crédito, unpaid: Editar with today's data.
      await tester.tap(find.text('Insumos'));
      await tester.pumpAndSettle();
      // Editar and Anular live in the ••• menu (19 Nov 2026).
      expect(find.text('Editar gasto'), findsNothing);
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '6600');
      // It starts on A crédito; choosing Finanzas lo paga sends it to Finanzas (19 Nov 2026).
      final form = find.ancestor(of: find.widgetWithText(TextField, 'Monto (S/)'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Finanzas lo paga'), 120, scrollable: form);
      await tester.tap(find.text('Finanzas lo paga'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/solicitarPagoGasto')).body)['gastoId'], 'EX-0004');
    expect(find.text('Gasto actualizado ✓ Finanzas lo pagará'), findsOneWidget);
    final editado = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/editarGasto')).body) as Map;
    expect(editado['gastoId'], 'EX-0004');
    expect(editado.containsKey('pago'), isFalse);
    expect('${editado['monto']}', '6600');
    expect(editado['descripcion'], 'Abono a crédito'); // the form opened with today's data
    expect(editado['categoria'], 'Insumos');
    // Anular, with a reason.
    await http.runWithClient(() async {
      await tester.tap(find.text('Insumos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anular gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Motivo (opcional)'), 'registrado dos veces');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Anular gasto'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final anulado = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/anularGasto')).body) as Map;
    expect(anulado['gastoId'], 'EX-0004');
    expect(anulado['motivo'], 'registrado dos veces');
    expect(find.text('Gasto anulado ✓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finca: staff have no Registrar inversión and no Inversiones tab', (tester) async {
    await abrir(tester, rol: 'staff');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Registrar inversión'), findsNothing);
    expect(find.text('Inversiones'), findsNothing);
  });

  testWidgets('a gasto detail shows its evidence image to owners, without a Ver evidencia button (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mano de obra'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Jornal deshierbo'), findsOneWidget);
    expect(find.textContaining('Ver evidencia'), findsNothing);
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/evidencias'));
    expect(r.url.queryParameters, {'tipo': 'expense', 'id': 'EX-0003'});
    expect(find.text('Evidencia').evaluate().isNotEmpty || find.text('Sin evidencia').evaluate().isNotEmpty, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finca redesigned with Farm (4 Nov 2026): no data on top, Gastos 20 a page that open their detail, Proveedores, PDF', (tester) async {
    await abrir(tester, rol: 'staff');
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Cosecha'), findsOneWidget); // the Procesos card keeps its indicators
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Cosecha'), findsNothing); // no data on top of the screen
    for (final t in ['Registrar gasto', 'Gastos', 'Proveedores', 'Mano de obra', 'Pagado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    final g = pedidos.lastWhere((r) => r.url.path.endsWith('/gastos-area'));
    expect(g.url.queryParameters['area'], 'farm');
    expect(g.url.queryParameters['limit'], '20');
    // A gasto opens its detail; staff do not see the evidence.
    await tester.tap(find.text('Mano de obra'));
    await tester.pumpAndSettle();
    for (final t in ['Gasto', 'Jornal deshierbo', 'EX-0003', 'Nº de operación', '6053814']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('Ver evidencia'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Registrar gasto keeps the Finca area.
    await http.runWithClient(() async {
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '60');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto'));
    expect(jsonDecode(req.body)['area'], 'farm');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finanzas redesigned with Finance (4 Nov 2026): no data on top, tabs without numbers, Movimientos and the PDF', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Compras ('), findsNothing);
    expect(find.text('Adelantos por aprobar'), findsNothing); // the indicators stay on the Procesos card
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    expect(find.text('Proveedores'), findsNothing); // Movimientos in its place (5 Nov 2026)
    await http.runWithClient(() async {
      await tester.tap(find.text('Movimientos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // The bank app's design (General Manager, 5 Nov 2026): the balance on top with the month's money in and out, the
    // lines by day, what leaves in orange with the balance after it, and the opening balance at the end. No Caja.
    for (final t in ['Saldo disponible', 'S/ 3,204.37', 'Cuenta BCP Corriente Soles', 'En noviembre', '− S/ 500.10',
        'Gasto · Combustible', 'Compra · Jhonatan', '− S/ 150.00', '− S/ 308.95', 'Saldo: S/ 3,554.47',
        'TRAN.CTAS.TERC.HK', 'Falta en la app', 'No está en el banco', 'Impuesto ITF', 'Yape']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('Conciliado'), findsOneWidget); // with its check
    expect(find.text('Caja (efectivo)'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    final lista = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Saldo inicial'), 200, scrollable: lista);
    expect(find.text('S/ 4,013.32'), findsOneWidget);
    expect(find.text('Apertura de cuenta'), findsOneWidget);
    expect(pedidos.any((r) => r.url.path.endsWith('/personas/buscar') && r.url.queryParameters['area'] == 'finance'), isFalse);
    expect(pedidos.where((r) => r.url.path.endsWith('/finanzas/movimientos')).every((r) => !r.url.queryParameters.containsKey('cuenta')), isTrue);
    await tester.scrollUntilVisible(find.text('Saldo disponible'), -200, scrollable: lista);
    // The eye hides the balance.
    await tester.ensureVisible(find.byTooltip('Ocultar el saldo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ocultar el saldo'));
    await tester.pump();
    expect(find.text('S/ 3,204.37'), findsNothing);
    expect(find.text('S/ ••••'), findsWidgets);
    // Buscar asks the server with the text; Filtrar asks with the status and shows it, to remove it.
    await http.runWithClient(() async {
      await tester.tap(find.byTooltip('Buscar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'jhon');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.queryParameters['buscar'], 'jhon');
    await http.runWithClient(() async {
      await tester.tap(find.byTooltip('Filtrar por estado'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Conciliado'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.last.url.queryParameters['estado'], 'Conciliado');
    expect(pedidos.last.url.queryParameters['buscar'], 'jhon');
    expect(find.widgetWithText(InputChip, 'Conciliado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a RETIRO (cash) conciliated with a gasto without a photo saves a constancia image as its evidence (18 Nov 2026)', (tester) async {
    var conciliada = false;
    var caja = false;
    Future<http.Response> conRetiro(http.Request req) async {
      final p = req.url.path;
      if (p.endsWith('/finanzas/movimientos/12') && caja) {
        return http.Response(jsonEncode({'movimiento': {
          'id': 12, 'fecha': '2026-11-08', 'banco': 'RETIRO AG 985384', 'operacion': '166556', 'monto': -750, 'estado': 'Conciliado',
          'pago': {'id': 'PY-0022', 'tipo': 'Retiro', 'fecha': '2026-11-08',
            'evidencia': {'tipo': 'expense', 'id': 'EX-0008', 'n': 0, 'titulo': 'Gasto · Mano de obra', 'pago': 'PY-0021'}},
        }}), 200);
      }
      if (p.endsWith('/finanzas/movimientos/12')) {
        return http.Response(jsonEncode({'movimiento': conciliada
            ? {
                'id': 12, 'fecha': '2026-11-15', 'banco': 'RETIRO AG 997600', 'operacion': '25154', 'monto': -350, 'estado': 'Conciliado',
                'pago': {'id': 'PY-0030', 'tipo': 'Gasto', 'categoria': 'Mano de obra', 'descripcion': 'pago a personal en efectivo',
                  'evidencia': {'tipo': 'expense', 'id': 'EX-0014', 'n': 0}},
              }
            : {
                'id': 12, 'fecha': '2026-11-15', 'banco': 'RETIRO AG 997600', 'operacion': '25154', 'monto': -350, 'estado': 'Falta en la app',
                'sugerencias': [{'tipo': 'gasto', 'ref': 'EX-0014', 'titulo': 'Gasto · Mano de obra', 'detalle': 'EX-0014', 'fecha': '2026-11-15', 'monto': 350,
                  'evidencia': {'tipo': 'expense', 'id': 'EX-0014', 'n': 0}}],
              }}), 200);
      }
      if (p.endsWith('/finanzas/movimientos')) {
        return http.Response(jsonEncode({
          'cuenta': {'id': 'AC-01', 'nombre': 'BCP Corriente Soles'},
          'resumen': {'saldo': 3204.37, 'mes': '2026-11-01', 'ingresos': 0, 'gastos': 350},
          'cuentas': [{'id': 'AC-01', 'nombre': 'BCP Corriente Soles'}],
          'filas': [{'id': 'b12', 'movimiento': 12, 'fecha': '2026-11-15', 'banco': 'RETIRO AG 997600', 'operacion': '25154',
            'estado': conciliada ? 'Conciliado' : 'Falta en la app', 'monto': -350, 'saldo': 3204.37}],
          'hayMas': false,
          'inicial': {'fecha': '2026-11-01', 'saldo': 3554.37},
        }), 200);
      }
      return responder(req);
    }

    Future<void> abrirRetiro() async {
      await tester.ensureVisible(find.text('RETIRO AG 997600'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('RETIRO AG 997600'));
      await tester.pumpAndSettle();
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movimientos').last);
      await tester.pumpAndSettle();
      await abrirRetiro();
      await tester.tap(find.text('Conciliar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Conciliar').last);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
    }, () => MockClient(conRetiro));
    final ev = pedidos.lastWhere((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST');
    final cuerpo = jsonDecode(ev.body) as Map<String, dynamic>;
    expect(cuerpo['tipo'], 'expense');
    expect(cuerpo['id'], 'EX-0014');
    expect(base64Decode(cuerpo['archivoBase64'] as String).take(4).toList(), [0x89, 0x50, 0x4E, 0x47]); // a PNG image
    expect(cuerpo['nota'], 'Constancia automática del retiro (operación 25154)');
    expect(find.textContaining('constancia del retiro guardada'), findsOneWidget);

    // A RETIRO conciliated before, without a photo: Guardar constancia del retiro.
    conciliada = true;
    final antes = pedidos.where((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST').length;
    await http.runWithClient(() async {
      await abrirRetiro();
      expect(find.text('Sin foto del pago'), findsOneWidget);
      await tester.tap(find.text('Guardar constancia del retiro'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
    }, () => MockClient(conRetiro));
    expect(pedidos.where((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST').length, antes + 1);
    expect(find.text('Constancia guardada ✓'), findsOneWidget);

    // A RETIRO moved to Caja (fincas 0088): the evidence goes to the gasto paid with that cash.
    final antesCaja = pedidos.where((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST').length;
    caja = true;
    await http.runWithClient(() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
      await abrirRetiro();
      await tester.tap(find.text('Guardar constancia del retiro'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
    }, () => MockClient(conRetiro));
    final evCaja = pedidos.where((r) => r.url.path.endsWith('/evidencias') && r.method == 'POST').toList();
    expect(evCaja.length, antesCaja + 1);
    expect(jsonDecode(evCaja.last.body)['id'], 'EX-0008');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bank line opens its detail: Conciliar a suggestion, or Sin coincidencias; ITF does not open (5 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movimientos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // ITF does not open (the bank's fees, Comisión del banco, follow the same rule).
    final n = pedidos.length;
    await tester.ensureVisible(find.text('IMPUESTO ITF'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('IMPUESTO ITF'));
    await tester.pumpAndSettle();
    expect(pedidos.length, n);
    // The S/ 350 line: a gasto waiting to be paid; Conciliar pays it from this bank line.
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('TRAN.CTAS.TERC.HK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TRAN.CTAS.TERC.HK'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Puede ser', 'Gasto · Personal', 'Conciliar', '6011866', 'registró misael@x', 'Ver evidencia (1)']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    // A store order brings its Pago part with the order detail's own design, only to look: no Agregar, no Revertir.
    final lista = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Historial de pagos'), 200, scrollable: lista);
    await tester.scrollUntilVisible(find.text('Pago Completado'), 200, scrollable: lista);
    expect(find.text('Pago 2'), findsOneWidget);
    expect(find.text('Agregar'), findsNothing);
    expect(find.text('Revertir todos los pagos'), findsNothing);
    expect(find.text('Registrar Pago'), findsNothing);
    await tester.scrollUntilVisible(find.text('Gasto · Personal'), -200, scrollable: lista);
    await http.runWithClient(() async {
      await tester.tap(find.text('Conciliar').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Se registra el pago de Gasto · Personal por S/ 350'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Conciliar').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final c = pedidos.lastWhere((r) => r.url.path.endsWith('/conciliar'));
    expect(c.url.path, endsWith('/finanzas/movimientos/12/conciliar'));
    expect(jsonDecode(c.body), containsPair('tipo', 'gasto'));
    expect(jsonDecode(c.body), containsPair('ref', 'EX-0003'));
    expect(find.text('Puede ser'), findsNothing); // back in Movimientos
    // A line with nothing of its amount says so in the detail.
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Gasto · Combustible'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gasto · Combustible'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Sin coincidencias'), findsOneWidget);
    expect(find.text('Conciliar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Conciliar manualmente: a compra of another amount, paid or leaving the rest; an error stays by the button (15 Dec 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    Future<void> tocar(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movimientos').last);
      await tester.pumpAndSettle();
      // The gasto is less than the bank: only Pagado, so nothing is asked. The server says no: said above the button.
      await tocar(find.text('Gasto · Combustible'));
      await tocar(find.text('Conciliar manualmente'));
      await tocar(find.text('Gasto · Transporte'));
      expect(find.text('El banco pagó S/ 30 más'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      await tocar(find.widgetWithText(ElevatedButton, 'Conciliar'));
      expect(find.text('Ese gasto ya no está por pagar.'), findsOneWidget);
      await tocar(find.byIcon(Icons.close));
      // The search asks the server.
      await tocar(find.text('Conciliar manualmente'));
      await tester.enterText(find.byType(TextField), 'nadie');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ninguna compra o gasto'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      // The compra is S/ 13 more: Marcar pagado is chosen; the person leaves the rest to be paid.
      await tocar(find.text('Compra · Jhonatan'));
      expect(find.text('El banco pagó S/ 13 menos'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Marcar pagado')).selected, isTrue);
      await tocar(find.text('Todavía se debe'));
      expect(find.textContaining('faltan S/ 13 por pagar'), findsOneWidget);
      await tocar(find.widgetWithText(ElevatedButton, 'Conciliar'));
    }, () => MockClient((req) async => responder(req)));
    final c = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/conciliar-manual')).body) as Map;
    expect([c['tipo'], c['ref'], c['cierre'], c['debe']], ['compra', 'PU-0042', 'pendiente', 163]);
    expect(find.text('Conciliado ✓ S/ 13 quedan por pagar'), findsOneWidget);
    expect(find.text('Conciliar manualmente'), findsNothing); // back in Movimientos
    expect(tester.takeException(), isNull);
  });

  testWidgets('an app payment not in the bank opens its detail and takes the operation number (5 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Movimientos').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Compra · Jhonatan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compra · Jhonatan'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Its photos are shown and added here (19 Nov 2026).
    for (final t in ['No está en el banco', 'Yape', 'Agregar foto', 'Agregar número de operación']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await http.runWithClient(() async {
      await tester.tap(find.text('Agregar número de operación'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '06003252');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final o = pedidos.lastWhere((r) => r.url.path.endsWith('/operacion'));
    expect(o.url.path, endsWith('/finanzas/pagos/PY-0008/operacion'));
    expect(jsonDecode(o.body), containsPair('operacion', '06003252'));
    expect(find.textContaining('Conciliado ✓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Comercialización: Registrar vendedor chooses who and the %; a seller opens his months and sends one to Finanzas (17 Nov 2026)', (tester) async {
    Future<http.Response> conVendedores(http.Request req) async {
      final p = req.url.path;
      if (p.endsWith('/comercial/vendedores')) {
        return http.Response(jsonEncode({
          'puede_editar': true,
          'equipo': [
            {'perfil': 'v-1', 'nombre': 'Vendedora Ejemplo', 'rol': 'staff', 'vendedor': true, 'porcentaje': 5, 'clientes': 3, 'comision_mes': 30},
            {'perfil': 'n-1', 'nombre': 'Nuevo Ejemplo', 'rol': 'staff', 'vendedor': false, 'clientes': 0},
          ],
        }), 200);
      }
      if (p.endsWith('/comercial/vendedores/v-1')) {
        return http.Response(jsonEncode({
          'nombre': 'Vendedora Ejemplo', 'porcentaje': 5,
          'meses': [
            {'mes': '2026-10', 'nombre_mes': 'octubre 2026', 'pedidos': 4, 'cobrado': 1200, 'comision': 60},
          ],
        }), 200);
      }
      return responder(req);
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Vendido este mes'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver vendedores'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Comisión 5% · 3 clientes · este mes S/ 30'), findsOneWidget);
      // Registrar vendedor: who (only the team members who do not sell yet), then the %.
      await tester.tap(find.text('Registrar vendedor'));
      await tester.pumpAndSettle();
      expect(find.text('Vendedora Ejemplo'), findsOneWidget); // only in the list behind, not offered
      await tester.tap(find.text('Nuevo Ejemplo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Comisión (%)'), '4');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient(conVendedores));
    final vendedor = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/vendedor')).body);
    expect(vendedor['perfilId'], 'n-1');
    expect('${vendedor['porcentaje']}', '4');
    // A seller: his months; a finished month is sent to Finanzas.
    await http.runWithClient(() async {
      await tester.tap(find.text('Vendedora Ejemplo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 pedidos · cobrado S/ 1,200 · comisión S/ 60'), findsOneWidget);
      expect(find.text('Por enviar'), findsOneWidget);
      await tester.tap(find.text('octubre 2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar'));
      await tester.pumpAndSettle();
    }, () => MockClient(conVendedores));
    final pago = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/pagarComision')).body);
    expect(pago['perfilId'], 'v-1');
    expect(pago['mes'], '2026-10');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Comercialización → Registrar vendedor → Crear enlace de invitación: for someone with no account, with the % (17 Nov 2026)', (tester) async {
    Map<String, dynamic>? pedido;
    Future<http.Response> conInvitacion(http.Request req) async {
      final p = req.url.path;
      if (p.endsWith('/comercial/vendedores')) {
        return http.Response(jsonEncode({
          'puede_editar': true,
          'equipo': [
            {'perfil': 'v-1', 'nombre': 'Vendedora Ejemplo', 'rol': 'staff', 'vendedor': true, 'porcentaje': 5, 'clientes': 3, 'comision_mes': 30},
          ],
        }), 200);
      }
      if (p.endsWith('/api/auth/join-codes')) {
        pedido = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'code': 'ABCD-EFGH', 'expiresAt': '2026-11-19T12:00:00Z', 'vendedor': true, 'porcentaje': 6}), 200);
      }
      return responder(req);
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Vendido este mes'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver vendedores'));
      await tester.pumpAndSettle();
      // Everyone in the team already sells: the invitation is still offered, first.
      await tester.tap(find.text('Registrar vendedor'));
      await tester.pumpAndSettle();
      expect(find.text('Crear enlace de invitación'), findsOneWidget);
      expect(find.text('Para quien todavía no tiene cuenta'), findsOneWidget);
      await tester.tap(find.text('Crear enlace de invitación'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Comisión (%)'), '80');
      await tester.tap(find.text('Crear enlace'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe la comisión, de 0 a 50.'), findsOneWidget);
      expect(pedido, isNull);
      await tester.enterText(find.widgetWithText(TextField, 'Comisión (%)'), '6');
      await tester.tap(find.text('Crear enlace'));
      await tester.pumpAndSettle();
    }, () => MockClient(conInvitacion));
    expect(pedido!['role'], 'staff');
    expect(pedido!['vendedor'], {'porcentaje': 6});
    expect(find.text('Enlace de invitación'), findsOneWidget);
    expect(find.text('ABCD-EFGH'), findsOneWidget);
    expect(find.textContaining('queda como vendedor con 6% de comisión'), findsOneWidget);
    expect(find.text('Compartir invitación'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Comercialización (4 Nov 2026): no data on top, Clientes, Proveedores, Gastos and Últimos pagos 20 a page, PDF; no Pedidos or Productos', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Vendido este mes'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Comercialización'), findsOneWidget); // the first card keeps its indicators
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Reporte de ventas'), findsNothing);
    expect(find.text('Ticket promedio'), findsNothing); // no data on top
    for (final t in ['Registrar gasto', 'Ver vendedores', 'Últimos pagos', 'Por identificar', 'Proveedores', 'Gastos']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    for (final t in ['Registrar pedido', 'Pedidos', 'Productos']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    // The tabs in her order (4 Nov 2026, Proveedores added 6 Nov): Clientes, Proveedores, Gastos, Últimos pagos; it opens
    // on Clientes.
    // Por identificar in place of Vendedores (15 Dec 2026): the first tab, the bank money in with no match.
    final x = ['Por identificar', 'Proveedores', 'Gastos', 'Últimos pagos'].map((t) => tester.getCenter(find.text(t).last).dx).toList();
    expect(x[0] < x[1] && x[1] < x[2] && x[2] < x[3], isTrue);
    expect(pedidos.any((r) => r.url.path.endsWith('/comercial/pagos')), isFalse); // asked only when opened
    for (final t in ['TRAN.CTAS.TERC.HK', 'Hace 1 día · operación 6011866', '+ S/ 350.00']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(pedidos.any((r) => r.url.path.endsWith('/comercial/vendedores')), isFalse); // asked only in Ver vendedores
    expect(pedidos.any((r) => r.url.path.endsWith('/comercial/clientes')), isFalse);
    // Últimos pagos, the last tab: 20 a page; each payment with its order opens the order detail.
    await http.runWithClient(() async {
      await tester.tap(find.text('Últimos pagos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/comercial/pagos') && r.url.queryParameters['limit'] == '20'), isTrue);
    for (final t in ['Cafe Pago', 'Pedido ORD-500 · S/ 80', 'Verificado', 'Sin comprobante']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Por identificar: a line opens its bank detail, the next page loads near the end; staff do not have the tab (15 Dec 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Vendido este mes'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('TRAN.CTAS.TERC.HK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TRAN.CTAS.TERC.HK'));
      await tester.pumpAndSettle();
      expect(find.text('Puede ser'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('EL ULTIMO'), 300, scrollable: find.byType(Scrollable).last);
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/por-identificar')).url.queryParameters['offset'], '20');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Por identificar is only for owners: staff start in Proveedores and the bank is never asked (15 Dec 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Comercialización'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      expect(find.text('Por identificar'), findsNothing);
      await tester.tap(find.text('Últimos pagos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Cafe Pago'), findsOneWidget); // each tab still opens its own list
    expect(pedidos.any((r) => r.url.path.endsWith('/por-identificar')), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Comercialización: a payment opens its order, the same detail as in Pedidos', (tester) async {
    final antes = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.toString().contains('overflowed')) antes?.call(d);
    };
    addTearDown(() => FlutterError.onError = antes);
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Vendido este mes'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Últimos pagos').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cafe Pago'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.byType(DetallePedidoSheet), findsOneWidget);
  });

  testWidgets('Registrar shows only the cards of the areas ticked in Perfil', (tester) async {
    marcadas = ['sourcing'];
    await abrir(tester, rol: 'owner');
    expect(find.text('Compras'), findsOneWidget);
    for (final t in ['Finca', 'Producción', 'Comercialización']) {
      expect(find.text(t), findsNothing, reason: t);
    }
  });

  testWidgets('with no process area ticked, Registrar says where to tick them', (tester) async {
    marcadas = ['finance'];
    await abrir(tester, rol: 'staff');
    expect(find.text('Compras'), findsNothing);
    expect(find.textContaining('Perfil → Mis áreas'), findsOneWidget);
  });

  testWidgets('a process the server does not send (not the person\'s area) has no card even if ticked', (tester) async {
    sinComercial = true;
    await abrir(tester, rol: 'staff');
    expect(find.text('Compras'), findsOneWidget);
    expect(find.text('Comercialización'), findsNothing);
  });

  testWidgets('Compras lists the farmers in pages of 20, searchable, each opening its detail', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      expect(find.text('31'), findsOneWidget); // the count goes in the header, never at the end
      final primero = pedidos.lastWhere((r) => r.url.path.endsWith('/personas/buscar'));
      expect(primero.url.queryParameters['rol'], 'agricultor'); // Compras: only the farmers who sell coffee
      expect(pedidos.where((r) => r.url.path.endsWith('/personas/buscar')).length, 1); // only the first page
      await tester.enterText(find.widgetWithText(TextField, 'Buscar por nombre o apodo'), 'chato');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Pedro Ramírez Ñique'), findsOneWidget); // found by nickname
      expect(find.text('1'), findsWidgets);
      expect(find.byIcon(Icons.chevron_right), findsWidgets); // each provider opens its detail
      await tester.enterText(find.widgetWithText(TextField, 'Buscar por nombre o apodo'), '');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final antes = pedidos.where((r) => r.url.path.endsWith('/personas/buscar')).length;
      await tester.drag(find.text('31'), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(pedidos.where((r) => r.url.path.endsWith('/personas/buscar')).length, greaterThan(antes)); // next page
    }, () => MockClient((req) async => responder(req)));
  });

  testWidgets('Finca and Producción list their own providers', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/personas/buscar')).url.queryParameters['area'], 'production');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Finca'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finca'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/personas/buscar')).url.queryParameters['area'], 'farm');
  });

  testWidgets('Comercialización: Registrar proveedor puts the provider in Comercial (6 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Área: Comercial'), findsOneWidget);
      expect(find.text('Vende'), findsNothing); // Proveedor de insumos comes chosen
      await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'Imprenta Uno');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/proveedor'));
    final body = jsonDecode(r.body) as Map;
    expect(body['nombre'], 'Imprenta Uno');
    expect(body['rol'], 'supplier');
    expect(body['area'], 'commercial');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Producción: Registrar proveedor puts the provider in Producción (1 Dec 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Producción'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Área: Producción'), findsOneWidget);
      expect(find.text('Vende'), findsNothing); // Proveedor de insumos comes chosen
      await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'Tostadora Uno');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/proveedor')).body) as Map;
    expect(body['nombre'], 'Tostadora Uno');
    expect(body['rol'], 'supplier');
    expect(body['area'], 'production');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Registrar proveedor: Proveedor de servicios asks for its code and sends it (6 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar proveedor'));
      await tester.pumpAndSettle();
      expect(find.text('Código de pago (Nº de servicio)'), findsNothing); // only for a service provider
      await tester.tap(find.text('Proveedor de servicios'));
      await tester.pumpAndSettle();
      expect(find.text('Código de pago (Nº de servicio)'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Nombre'), 'Entel');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Falta: Código de pago (Nº de servicio)'), findsOneWidget);
      expect(pedidos.where((r) => r.url.path.endsWith('/registrar/proveedor')), isEmpty);
      await tester.enterText(find.widgetWithText(TextField, 'Código de pago (Nº de servicio)'), '1234567');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/proveedor')).body) as Map;
    expect(body['rol'], 'service');
    expect(body['codigo'], '1234567');
    expect(body['area'], 'commercial');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Comercialización lists its own providers (6 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Comercialización'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/personas/buscar')), isFalse); // asked only when opened
    await http.runWithClient(() async {
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/personas/buscar'));
    expect(r.url.queryParameters['area'], 'commercial');
    expect(r.url.queryParameters['limit'], '20');
    expect(find.text('Buscar por nombre o apodo'), findsOneWidget);
    expect(find.text('Proveedor de servicios'), findsOneWidget); // Entel, a service provider
    expect(tester.takeException(), isNull);
  });

  testWidgets('all the Compras buttons are the same size', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final tamanos = {
      for (final t in ['Registrar compra', 'Solicitar adelanto', 'Registrar proveedor', 'Registrar gasto'])
        tester.getSize(find.ancestor(of: find.text(t), matching: find.byType(InkWell)).first),
    };
    expect(tamanos, hasLength(1));
  });

  testWidgets('Logística with the practices of Compras and Producción: no data on top, 4 tabs, orders 20 a page, Gastos and the PDF button', (tester) async {
    await abrir(tester, rol: 'staff');
    await tester.scrollUntilVisible(find.text('Logística'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Por despachar'), findsOneWidget); // the Procesos card keeps its indicators
    await http.runWithClient(() async {
      await tester.tap(find.text('Logística'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // No data on top: the card's numbers are not repeated here.
    expect(find.text('2 pedidos'), findsNothing);
    for (final t in ['Registrar gasto', 'Por despachar', 'Entregados', 'Proveedores', 'Gastos']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    // Por despachar: the oldest first, asked with orden=antiguos.
    final abiertos = pedidos.lastWhere((r) => r.url.path.contains('/api/pedidos/') && r.url.queryParameters['vista'] == 'PENDIENTES');
    expect(abiertos.url.queryParameters['orden'], 'antiguos');
    expect(abiertos.url.queryParameters['limite'], '20');
    expect(tester.getTopLeft(find.text('Cafe Uno')).dy, lessThan(tester.getTopLeft(find.text('Cafe Dos')).dy));
    expect(find.text('En camino'), findsOneWidget);
    expect(find.text('Pedido ORD-101'), findsOneWidget);
    // Entregados: 20 a page; the second page only near the end.
    await http.runWithClient(() async {
      await tester.tap(find.text('Entregados').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final historial = () => pedidos.where((r) => r.url.path.contains('/api/pedidos/') && r.url.queryParameters['vista'] == 'HISTORIAL').toList();
    expect(historial().map((r) => r.url.queryParameters['pagina']), ['1']);
    expect(find.text('Cancelado'), findsOneWidget);
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Cliente 21'), 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(historial().map((r) => r.url.queryParameters['pagina']), ['1', '2']);
    expect(find.textContaining('en total'), findsNothing); // no text at the end of a list
    // Gastos: the Logística gastos.
    await http.runWithClient(() async {
      await tester.drag(find.byType(Scrollable).last, const Offset(0, 5000)); // back to the top, where the tabs are
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gastos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/gastos-area') && r.url.queryParameters['area'] == 'fulfillment'), isTrue);
    // Registrar gasto keeps the Logística area.
    await http.runWithClient(() async {
      await tester.tap(find.text('Registrar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Monto (S/)'), '35');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/gasto'));
    expect(jsonDecode(req.body)['area'], 'fulfillment');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Logística: an order opens its full detail, the same as in Pedidos', (tester) async {
    // The order detail is Apartalo's own screen; with this short test order its layout may overflow, which is not what
    // this test checks: only that the order opens it.
    final antes = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.toString().contains('overflowed')) antes?.call(d);
    };
    addTearDown(() => FlutterError.onError = antes);
    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Logística'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Logística'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cafe Uno'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.byType(DetallePedidoSheet), findsOneWidget);
  });

  testWidgets('Registrar compra links a product: the Blend ticked by default, coffee first, and it is sent', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra'));
      await tester.pumpAndSettle();
      expect(find.text('Producto vinculado (opcional)'), findsOneWidget);
      final blend = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Blend de Caturra, Pache, typica'));
      expect(blend.selected, isTrue);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Geisha')).selected, isFalse);
      // coffee products first, the pack after them
      expect(tester.getTopLeft(find.text('Geisha')).dy, lessThanOrEqualTo(tester.getTopLeft(find.text('Pack x3: Blend, Obata y Geisha')).dy));
      await tester.tap(find.text('Agricultor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Kilos'), '40');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final req = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/entrega'));
    expect(jsonDecode(req.body)['productoId'], 'prod-blend');
  });

  testWidgets('Compras: no summary on top, the Compras tab lists purchases that open their detail', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(find.text('Adelantos abiertos'), findsNothing); // no summary on top any more
      expect(find.text('Últimos recibidos'), findsNothing);
      expect(find.text('Recibidos'), findsNothing);
      expect(find.text('Adelantos'), findsOneWidget);
      expect(find.text('Sin precio'), findsOneWidget); // its state, on a row with an arrow
      expect(find.byIcon(Icons.chevron_right), findsWidgets);
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      for (final t in ['Compra', 'Blend de Caturra, Pache, typica', 'L-0001 · calidad por revisar', '12.5 %', 'Revisión de calidad', 'Poner precio']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/compras/DL-0001')), isTrue);
  });

  testWidgets('the Compras list loads the next page near the end', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      final antes = pedidos.where((r) => r.url.path.endsWith('/compras')).length;
      await tester.drag(find.text('Pedro Ramírez Ñique'), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(pedidos.where((r) => r.url.path.endsWith('/compras')).length, greaterThan(antes));
    }, () => MockClient((req) async => responder(req)));
  });

  testWidgets('owners see the payment mark on each compra too; the price goes in the line below', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Pagado en parte'), findsOneWidget);
    expect(find.textContaining('falta S/ 500'), findsOneWidget);
    // The rows are taller with the sacks (6 Nov 2026): the paid compras are further down.
    await tester.scrollUntilVisible(find.text('Pagado'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('Pagado'), findsWidgets); // a priced compra shows its mark, not its price
    expect(find.text('S/ 5/kg'), findsNothing);
    expect(find.textContaining('S/ 5/kg'), findsWidgets);
  });

  testWidgets('a compra shows one of the five states, and the discount label', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Sin precio', 'Pagado en parte', 'Rechazado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('Con descuento'), findsOneWidget);
  });

  testWidgets('a compra with a price says the payment was requested; staff never see Finanzas', (tester) async {
    await abrir(tester, rol: 'staff');
    expect(find.text('Finanzas'), findsNothing); // money is only for owners
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor Parte'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Pagar compra'), findsNothing);
  });

  testWidgets('Solicitar pago opens with all that is owed; staff cannot mark it paid from advances', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor Parte'));
      await tester.pumpAndSettle();
      expect(find.text('Marcar como pagado desde adelantos'), findsNothing); // owners only
      expect(find.text('Solicitar pago completo'), findsNothing);
      await tester.tap(find.text('Solicitar pago'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '500'), findsOneWidget); // filled with all that is owed
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/solicitarPago')).body) as Map;
    expect(body['compraId'], 'PU-0002');
    expect(body['metodo'], 'transfer');
    expect(body['monto'], 500);
  });

  testWidgets('Solicitar pago can ask only a part', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor Parte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solicitar pago'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '200');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/solicitarPago')).body) as Map;
    expect(body['monto'], 200);
  });

  testWidgets('an owner marks a compra as paid from advances only when they choose it', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor Parte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como pagado desde adelantos'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ADV-007 (queda S/ 200)'), findsOneWidget);
      await tester.tap(find.text('Marcar como pagado'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/pagoDesdeAdelantos'));
    expect((jsonDecode(r.body) as Map)['compraId'], 'PU-0002');
  });

  testWidgets('a provider is marked as a monthly payment from its detail, owners only (16 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pago mensual'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Qué es (por ejemplo Luz)'), 'Luz');
      await tester.enterText(find.widgetWithText(TextField, 'Día de pago (1 a 28)'), '15');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          // A provider of services, not a farmer: farmers have no Pago mensual (18 Nov 2026).
          final r = await responder(req);
          if (!req.url.path.endsWith('/proveedores/P-0001')) return r;
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          (body['proveedor'] as Map<String, dynamic>)['agricultor'] = false;
          return http.Response(jsonEncode(body), r.statusCode);
        }));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/servicioMensual')).body);
    expect(body['proveedorId'], 'P-0001');
    expect(body['nombre'], 'Luz');
    expect('${body['dia']}', '15');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finanzas → Gastos: a monthly payment waits without amount, and Pagar el mes asks the amount (16 Nov 2026)', (tester) async {
    Future<http.Response> conMensual(http.Request req) async {
      if (req.url.path.endsWith('/finanzas/lista') && req.url.queryParameters['tipo'] == 'gastos') {
        return http.Response(jsonEncode({
          'filas': [
            {'id': 'MB-0001', 'mensual': true, 'fecha': '2026-11-15', 'categoria': 'Servicios', 'nombre': 'Luz', 'proveedor': 'Luz Ejemplo',
             'mes': 'noviembre 2026', 'estado': 'Por confirmar', 'espera': 1},
          ],
          'total': 1, 'hayMas': false,
        }), 200);
      }
      return responder(req);
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      // Pendientes loads compras, gastos and adelantos as Finanzas opens (18 Nov 2026).
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Luz · Luz Ejemplo'));
      await tester.pumpAndSettle();
      expect(find.text('Luz · Luz Ejemplo'), findsOneWidget);
      expect(find.textContaining('Monto por confirmar · Pago mensual · noviembre 2026'), findsOneWidget);
      expect(find.text('Por confirmar'), findsOneWidget);
      await tester.tap(find.text('Luz · Luz Ejemplo'));
      await tester.pumpAndSettle();
      expect(find.text('Pagar el mes'), findsWidgets);
      await tester.enterText(find.widgetWithText(TextField, 'Monto del recibo (S/)'), '87.40');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient(conMensual));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/pagoMensual')).body);
    expect(body['mensualId'], 'MB-0001');
    expect(body['monto'], 87.4);
    expect(body['metodo'], 'transfer');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a monthly payment with a fixed amount waits from its day with its amount, and Pagar el mes starts with it (18 Nov 2026)', (tester) async {
    Future<http.Response> conFijo(http.Request req) async {
      if (req.url.path.endsWith('/finanzas/lista') && req.url.queryParameters['tipo'] == 'gastos') {
        return http.Response(jsonEncode({
          'filas': [
            {'id': 'MB-0002', 'mensual': true, 'fecha': '2026-11-05', 'categoria': 'Servicios profesionales', 'nombre': 'Pago mensual',
             'proveedor': 'Contadora Ejemplo', 'mes': 'noviembre 2026', 'estado': 'Pendiente', 'espera': 0, 'monto': 450},
            // A sueldo waits from the 1st, with the day it is due (1 Dec 2026, fincas 0109).
            {'id': 'MB-0003', 'mensual': true, 'fecha': '2026-12-28', 'categoria': 'Personal', 'nombre': 'Sueldo',
             'proveedor': 'Obed Ejemplo', 'mes': 'diciembre 2026', 'estado': 'Pendiente', 'espera': 0, 'monto': 1500, 'por_vencer': true},
          ],
          'total': 2, 'hayMas': false,
        }), 200);
      }
      return responder(req);
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pago mensual · Contadora Ejemplo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('S/ 450 · Pago mensual · noviembre 2026 · desde el'), findsOneWidget);
      expect(find.textContaining('S/ 1,500 · Pago mensual · diciembre 2026 · vence el 28'), findsOneWidget);
      await tester.tap(find.text('Pago mensual · Contadora Ejemplo'));
      await tester.pumpAndSettle();
      // Where to transfer, as in Pagar gasto (18 Nov 2026).
      expect(find.textContaining('Para pagar a'), findsOneWidget);
      final d = pedidos.lastWhere((r) => r.url.path.endsWith('/finanzas/destino'));
      expect(d.url.queryParameters, {'tipo': 'mensual', 'id': 'MB-0002'});
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
    }, () => MockClient(conFijo));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/pagoMensual')).body);
    expect(body['mensualId'], 'MB-0002');
    expect('${body['monto']}', '450');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finanzas opens Pendientes with one request, not page after page (1 Dec 2026)', (tester) async {
    Future<http.Response> unaVez(http.Request req) async {
      if (req.url.path.endsWith('/finanzas/pendientes')) {
        pedidos.add(req);
        final out = <String, dynamic>{};
        for (final t in ['compras', 'gastos', 'adelantos']) {
          final lista = await responder(http.Request('GET', req.url.replace(path: req.url.path.replaceFirst('pendientes', 'lista'),
              queryParameters: {'tipo': t, 'offset': '0', 'limit': '20'})));
          out[t] = jsonDecode(lista.body)['filas'];
        }
        return http.Response(jsonEncode(out), 200);
      }
      return responder(req);
    }

    await abrir(tester, rol: 'owner');
    await tester.scrollUntilVisible(find.text('Finanzas'), 200, scrollable: find.byType(Scrollable).last);
    pedidos.clear();
    await http.runWithClient(() async {
      await tester.tap(find.text('Finanzas'));
      await tester.pumpAndSettle();
    }, () => MockClient(unaVez));
    expect(pedidos.where((r) => r.url.path.endsWith('/finanzas/pendientes')).length, 1);
    // The three lists inside the mock are read once each; the app itself asks no page of 20.
    expect(pedidos.where((r) => r.url.path.endsWith('/finanzas/lista')).length, 3);
    for (final t in ['Pendiente', 'Urgente', 'Pagado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Finanzas keeps the last month with Pendiente, Urgente or Pagado, and a paid row has no Pagar', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    for (final t in ['Pendiente', 'Urgente', 'Pagado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('espera 9 días'), findsOneWidget);
    // Pendientes asks the three lists at once (18 Nov 2026).
    for (final t in ['compras', 'gastos', 'adelantos']) {
      expect(pedidos.any((r) => r.url.path.endsWith('/finanzas/lista') && r.url.queryParameters['tipo'] == t), isTrue, reason: t);
    }
    // A compra paid only with advances is not Finanzas' (18 Nov 2026).
    expect(find.text('Agricultor Con Adelantos'), findsNothing);
    // What waits comes first, the urgent on top; what was paid comes after.
    final ys = (String t) => tester.getTopLeft(find.text(t).first).dy;
    expect(ys('Urgente') < ys('Pendiente'), isTrue);
    await http.runWithClient(() async {
      await tester.scrollUntilVisible(find.text('Agricultor Pagado'), 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agricultor Pagado'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Tocar la fila abre su detalle; debajo, sólo evidencia (ya está pagada).
    expect(find.text('Ver la compra completa'), findsOneWidget);
    expect(find.text('Subir evidencia'), findsOneWidget);
    expect(find.text('Pagar compra'), findsNothing);
  });

  testWidgets('a waiting compra opens its detail with Pagar compra, Subir evidencia and its image under them (no Ver evidencia)', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Pidieron pagar', 'S/ 300', 'Transferencia', 'Pagar compra', 'Subir evidencia']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('Ver evidencia'), findsNothing); // the image itself, no button (18 Nov 2026)
    expect(find.text('Evidencia'), findsOneWidget);
    expect(find.text('Ver detalle'), findsNothing); // no menu: the detail opens at once
  });

  testWidgets('a paid gasto opens its detail with when and how it was paid', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Mano de obra')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mano de obra'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Pagado el', 'Transferencia', 'owner@x', 'Subir evidencia', 'S/ 80']) {
      expect(find.textContaining(t), findsWidgets, reason: t);
    }
  });

  testWidgets('Finanzas confirms a payment with an advance with one tap', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      expect(find.textContaining('con el adelanto ADV-007'), findsOneWidget);
      await tester.tap(find.text('Agricultor Parte'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar con el adelanto'));
      await tester.pumpAndSettle();
      expect(find.text('¿Pagar con el adelanto?'), findsOneWidget);
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.contains('/registrar/'));
    expect(r.url.path, endsWith('/registrar/pagoConAdelanto'));
    expect(jsonDecode(r.body)['solicitudId'], 9);
  });

  testWidgets('Compras shows Adelantos (instead of En almacén): requests waiting and each advance with what is left', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(find.text('En almacén'), findsNothing);
      await tester.tap(find.text('Adelantos'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Esperan a Finanzas', 'Misael Cusi', 'queda S/ 200', 'Liquidado']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('ADV-007 · S/ 500 · usado en café S/ 300'), findsOneWidget);
    // A matched adelanto shows its operation number (10 Nov 2026); one not matched shows none.
    expect(find.textContaining('Nº de operación 6011697'), findsOneWidget);
    expect(find.textContaining('Nº de operación'), findsOneWidget);
  });

  for (final dueno in [true, false]) {
    testWidgets('an adelanto opens its detail (10 Nov 2026): money, parts with operation, compras; evidence only for owners (dueño: $dueno)',
        (tester) async {
      await abrir(tester, rol: dueno ? 'owner' : 'staff');
      await http.runWithClient(() async {
        await tester.tap(find.text('Compras'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Adelantos'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pedro Ramírez Ñique'));
        await tester.pumpAndSettle();
      }, () => MockClient((req) async => responder(req)));
      for (final t in ['Adelanto', 'Usado en parte', 'Queda', 'S/ 200', 'Nº de operación', '6011697', 'Devuelve en', 'Café', 'Entregado', 'Usado en compras']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.textContaining('Nº de operación 5896'), findsOneWidget);
      expect(find.textContaining('PU-0008'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
      await tester.pumpAndSettle();
      // Owners see the evidence right in the detail, asked with the detail (no button first), and Subir evidencia.
      expect(find.text('Evidencia'), dueno ? findsOneWidget : findsNothing);
      expect(find.text('Subir evidencia'), dueno ? findsOneWidget : findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('evidencias-adelanto')), matching: find.byType(InkWell)),
          dueno ? findsOneWidget : findsNothing);
      final ev = pedidos.where((r) => r.url.path.endsWith('/evidencias') && r.method == 'GET').toList();
      expect(ev.map((r) => '${r.url.queryParameters['tipo']} ${r.url.queryParameters['id']}'), dueno ? ['advance ADV-007'] : isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Compras has a Gastos tab after Proveedores: the Compras gastos with their status', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      final tabs = ['Compras', 'Adelantos', 'Proveedores', 'Gastos'].map((t) => tester.getCenter(find.text(t).last).dx).toList();
      for (var i = 1; i < tabs.length; i++) {
        expect(tabs[i], greaterThan(tabs[i - 1]));
      }
      await tester.tap(find.text('Gastos').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.any((r) => r.url.path.endsWith('/gastos-area') && r.url.queryParameters['area'] == 'sourcing'), isTrue);
    for (final t in ['Transporte', 'Pendiente']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('30 · Lobato'), findsOneWidget);
    expect(find.text('Flete'), findsNothing); // only the Compras area
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compras PDF button opens Generar reporte: Mensual with Desde and Hasta, or Anual; the server is asked only then', (tester) async {
    await abrir(tester, rol: 'owner');
    final hoy = DateTime.now();
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // A short form, not a list of every month.
    for (final t in ['Generar reporte', 'Mensual', 'Anual', 'FECHA DE INICIO', 'FECHA DE FIN', 'PERÍODO DEL REPORTE', '1 mes seleccionado', 'Generar PDF']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('${ComprasPdfService.nombreMes(hoy.month)} ${hoy.year}'), findsNWidgets(3)); // this month by default
    expect(pedidos.any((r) => r.url.path.endsWith('/compras/reporte')), isFalse);
    // The period is information, not a button: nothing to tap on it.
    expect(find.ancestor(of: find.text('PERÍODO DEL REPORTE'), matching: find.byType(InkWell)), findsNothing);
    // The start date opens its months right here; a future month cannot be chosen.
    await tester.tap(find.text('FECHA DE INICIO'));
    await tester.pumpAndSettle();
    if (hoy.month < 12) {
      final futuro = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, ComprasPdfService.mesCorto(hoy.month + 1)).first);
      expect(futuro.onSelected, isNull);
    }
    // Anual: the year with arrows; the next year is not offered.
    await tester.tap(find.text('Anual'));
    await tester.pumpAndSettle();
    expect(find.text('Año ${hoy.year}'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await http.runWithClient(() async {
      await tester.tap(find.text('Generar PDF'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/compras/reporte'));
    expect(r.url.queryParameters, {'desde': '${hoy.year - 1}-01', 'hasta': '${hoy.year - 1}-12'});
    expect(find.byType(SnackBar), findsOneWidget); // the error is said, nothing is left half done
  });

  testWidgets('Finanzas Generar reporte can be only what is por conciliar, money in or money out', (tester) async {
    // General Manager, 9 Nov 2026: "in Mensual report add the option to choose just pending match incoming or out".
    await abrir(tester, rol: 'owner');
    final hoy = DateTime.now();
    final mes = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}';
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Qué incluir'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Todo')).selected, isTrue); // the full report by default
    await tester.scrollUntilVisible(find.text('Salidas por conciliar'), 100, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Salidas por conciliar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sólo el dinero que salió'), findsOneWidget);
    await http.runWithClient(() async {
      await tester.tap(find.text('Generar PDF'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/finanzas/reporte'));
    expect(r.url.queryParameters, {'desde': mes, 'hasta': mes, 'solo': 'salidas'});
  });

  testWidgets('Other processes have no Qué incluir in Generar reporte', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Generar reporte'), findsWidgets);
    expect(find.text('Qué incluir'), findsNothing);
  });

  testWidgets('Generar reporte: Hasta follows Desde, and more than 12 months is refused next to the button', (tester) async {
    await abrir(tester, rol: 'owner');
    final hoy = DateTime.now();
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Inicio: January of last year. Fin moves only if it was before; here Fin stays this month: more than 12 months.
    await tester.tap(find.text('FECHA DE INICIO'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_left).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ene').first);
    await tester.pumpAndSettle();
    expect(find.text('Un reporte cubre como máximo 12 meses.'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(find.ancestor(of: find.text('Generar PDF'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton))).onPressed, isNull);
    expect(find.text('Ene ${hoy.year - 1} – ${ComprasPdfService.mesCorto(hoy.month)} ${hoy.year}'), findsOneWidget);
    // The X closes without asking anything.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Generar reporte'), findsNothing);
    expect(pedidos.any((r) => r.url.path.endsWith('/compras/reporte')), isFalse);
  });

  testWidgets('lists end without a text: no "en total" and no "Se ven los…" at the bottom', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.drag(find.text('Pedro Ramírez Ñique'), const Offset(0, -6000));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('en total'), findsNothing);
    expect(find.textContaining('Se ven los'), findsNothing);
  });

  testWidgets('the label of a row sits at the right edge, next to the arrow', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final flecha = tester.getTopLeft(find.byIcon(Icons.chevron_right).first).dx;
    final etiqueta = tester.getTopRight(find.text('Sin precio').first).dx;
    expect(flecha - etiqueta, lessThan(20)); // label right before the arrow
  });

  testWidgets('a provider opens its detail; staff never see DNI, phone, accounts or money', (tester) async {
    await abrir(tester, rol: 'staff');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Like the report (18 Nov 2026): COMPRAS as a table, without money for staff; no ADELANTOS or LE DEBEMOS.
    for (final t in ['Proveedor', 'COMPRAS', 'Fecha', 'Café', 'Kilos', 'Estado', 'Pergamino', '2 compras · 130 kg · última el 3 nov']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    final lista = find.ancestor(of: find.text('COMPRAS'), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Sector Ejemplo'), 150, scrollable: lista);
    for (final t in ['DNI o RUC', 'Teléfono', 'Cuentas para pagarle', 'LE DEBEMOS:', 'Total', 'Editar datos', 'Agregar cuenta', 'ADELANTOS']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    // Everyone can make the report (without money for staff): the round PDF floating button, as in the processes.
    expect(find.widgetWithIcon(FloatingActionButton, Icons.picture_as_pdf_outlined), findsOneWidget);
    expect(find.byTooltip('Generar reporte'), findsOneWidget);
    // The detail reads the report's compras to show them like the report (18 Nov 2026).
    expect(pedidos.where((r) => r.url.path.endsWith('/proveedores/P-0001/reporte')), isNotEmpty);
  });

  testWidgets('Compras: the PDF floating button hides while the provider search has the keyboard, and comes back', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final pdf = find.widgetWithIcon(FloatingActionButton, Icons.picture_as_pdf_outlined);
    expect(pdf, findsOneWidget);
    await tester.tap(find.widgetWithText(TextField, 'Buscar por nombre o apodo'));
    await tester.pumpAndSettle();
    expect(pdf, findsNothing); // typing: the button does not cover the list over the keyboard
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(pdf, findsOneWidget); // keyboard closed: it is back
  });

  testWidgets('a process screen asks the server only for its own summary', (tester) async {
    await abrir(tester, rol: 'owner');
    pedidos.clear();
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    final procesos = pedidos.where((r) => r.url.path.endsWith('/procesos')).toList();
    expect(procesos, isNotEmpty);
    expect(procesos.last.url.queryParameters['solo'], 'compras');
  });

  testWidgets('owners edit a provider and its accounts, and see its advances', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Editar datos', 'Agregar cuenta']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('Generar reporte'), findsNothing); // not a tile any more: the floating PDF button
    expect(find.byTooltip('Generar reporte'), findsOneWidget);
    final lista = find.ancestor(of: find.text('Editar datos'), matching: find.byType(Scrollable)).first;
    // COMPRAS and ADELANTOS come first, like the report; Datos last (18 Nov 2026).
    expect(find.text('ADELANTOS'), findsOneWidget);
    expect(find.text('S/ 500'), findsOneWidget);
    expect(find.text('S/ 200'), findsWidgets); // its saldo
    await tester.scrollUntilVisible(find.text('Editar datos'), -200, scrollable: lista);
    await tester.drag(lista, const Offset(0, 3000)); // all the way up: the buttons are three since 16 Nov 2026
    await tester.pumpAndSettle();
    await http.runWithClient(() async {
      await tester.tap(find.text('Editar datos'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Editar proveedor'), findsWidgets);
    expect(find.descendant(of: find.byType(TextFormField), matching: find.text('Pedro Ramírez Ñique')), findsOneWidget); // filled with today's data
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('000-0000000-0-00'), 200, scrollable: lista);
    await tester.tap(find.text('000-0000000-0-00'));
    await tester.pumpAndSettle();
    expect(find.text('Editar cuenta'), findsOneWidget);
    expect(find.text('Quitar cuenta'), findsOneWidget);
  });

  testWidgets('owners see the provider\'s DNI, phone, accounts and what we owe', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    // Adelantos and Últimas compras first; Datos (DNI, teléfono) at the end (General Manager, 18 Nov 2026).
    final lista = find.ancestor(of: find.text('Editar datos'), matching: find.byType(Scrollable)).first;
    expect(tester.getTopLeft(find.text('COMPRAS')).dy, lessThan(tester.getTopLeft(find.text('ADELANTOS')).dy));
    // No Falta pagar in COMPRAS, no Nº de operación in ADELANTOS (18 Nov 2026).
    expect(find.text('Falta pagar'), findsNothing);
    expect(find.text('Nº de operación'), findsNothing);
    for (final t in ['Total', 'LE DEBEMOS:', 'S/ 300', 'Cuentas para pagarle', '000-0000000-0-00', 'Cuenta · BCP · Pedro Ramírez Ñique', 'DNI o RUC', 'Teléfono']) {
      for (var i = 0; i < 20 && find.text(t).evaluate().isEmpty; i++) {
        await tester.drag(lista, const Offset(0, -150));
        await tester.pumpAndSettle();
      }
      expect(find.text(t), findsWidgets, reason: t);
    }
  });

  // A provider of insumos: no coffee and no advances, only gastos (General Manager, 17 Dec 2026). Invented data.
  Future<void> abrirConGastos(WidgetTester tester, {bool agricultor = false, bool sinCargar = false}) async {
    await abrir(tester, rol: 'owner');
    Future<http.Response> conGastos(http.Request req) async {
      final r = await responder(req);
      if (req.url.path.endsWith('/proveedores/P-0001')) {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        final p = body['proveedor'] as Map<String, dynamic>;
        if (!agricultor) {
          p.addAll({'nombre': 'Agro Ejemplo', 'tipo': 'business', 'agricultor': false, 'vende': null, 'recientes': [], 'adelantos_lista': [],
            'compras': {'n': 0, 'kg': 0, 'ultima': null}, 'dinero': {'comprado': 0, 'debe': 0}, 'adelantos': {'n': 0, 'saldo': 0}});
        }
        p['gastos_lista'] = sinCargar ? null : [
          {'id': 'EX-0103', 'expense_date': '2026-11-19', 'category': 'Insumos', 'description': 'Abono', 'amount': 300, 'status': 'Pendiente de pago', 'debe': 300, 'situacion': 'Pendiente', 'credito': true},
          {'id': 'EX-0102', 'expense_date': '2026-11-19', 'category': 'Insumos', 'description': null, 'amount': 210, 'status': 'Pendiente de pago', 'pagado': 190, 'falta': 20, 'debe': 20, 'situacion': 'Pagado en parte'},
          {'id': 'EX-0101', 'expense_date': '2026-10-02', 'category': 'Insumos', 'description': 'Cal', 'amount': 1100, 'status': 'Pagado', 'debe': 0, 'situacion': 'Pagado'},
        ];
        if (!sinCargar) {
          p['gastos'] = {'n': 3, 'total': 1610, 'pagado': 1290, 'debe': 320};
          p['le_debemos'] = agricultor ? 620 : 320;
        }
        return http.Response(jsonEncode(body), 200);
      }
      if (req.url.path.endsWith('/proveedores/P-0001/reporte') && !agricultor) {
        return http.Response(jsonEncode({'reporte': {'compras_lista': []}}), 200);
      }
      return r;
    }

    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient(conGastos));
  }

  Future<void> bajarHasta(WidgetTester tester, String t) async {
    final lista = find.ancestor(of: find.text('Ver también lo cerrado'), matching: find.byType(Scrollable)).first;
    for (var i = 0; i < 20 && find.text(t).evaluate().isEmpty; i++) {
      await tester.drag(lista, const Offset(0, -120));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('a provider of insumos opens with all its gastos, paid too, and what we owe (17 Dec 2026)', (tester) async {
    await abrirConGastos(tester);
    expect(find.text('GASTOS'), findsOneWidget);
    for (final t in ['Insumos: Abono', 'Pendiente', 'Falta S/ 20', 'Insumos: Cal', 'Pagado', 'S/ 1,100']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('COMPRAS'), findsNothing);
    await bajarHasta(tester, 'LE DEBEMOS:');
    expect(find.text('S/ 1,610'), findsOneWidget);
    expect(find.text('− S/ 1,290'), findsOneWidget);
    expect(find.text('S/ 320'), findsOneWidget);
    expect(find.text('Comprado:'), findsNothing); // it sells no coffee
    // A row opens the same detail as the Gastos tab.
    await tester.ensureVisible(find.text('Insumos: Abono'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Insumos: Abono'));
    await tester.pumpAndSettle();
    expect(find.textContaining('EX-0103'), findsWidgets);
  });

  testWidgets('a farmer with gastos shows only the ones to pay, added to the coffee we owe', (tester) async {
    await abrirConGastos(tester, agricultor: true);
    await bajarHasta(tester, 'GASTOS');
    expect(find.text('Insumos: Cal'), findsNothing); // paid: with Ver también lo cerrado
    await bajarHasta(tester, 'LE DEBEMOS:');
    expect(find.text('Gastos por pagar:'), findsOneWidget);
    expect(find.text('S/ 620'), findsOneWidget);
  });

  testWidgets('when the gastos could not be read, the profile says so', (tester) async {
    await abrirConGastos(tester, agricultor: true, sinCargar: true);
    await bajarHasta(tester, 'LE DEBEMOS:');
    expect(find.textContaining('No se pudieron cargar sus gastos'), findsOneWidget);
  });

  testWidgets('a provider shows only what is active; Ver también lo cerrado shows the paid and the settled (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    Future<http.Response> conCerradas(http.Request req) async {
      final r = await responder(req);
      if (req.url.path.endsWith('/proveedores/P-0001')) {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        (body['proveedor'] as Map<String, dynamic>)['adelantos_lista'] = [
          {'id': 'ADV-007', 'fecha': '2026-11-01', 'monto': 500, 'usado': 300, 'saldo': 200},
          {'id': 'ADV-001', 'fecha': '2026-06-01', 'monto': 900, 'usado': 900, 'saldo': 0},
        ];
        return http.Response(jsonEncode(body), 200);
      }
      if (req.url.path.endsWith('/proveedores/P-0001/reporte')) {
        return http.Response(jsonEncode({'reporte': {'compras_lista': [
          {'id': 'DL-0001', 'fecha': '2026-11-03', 'estado': 'parchment', 'kg': 100, 'total': 2000, 'debe': 300, 'situacion': 'Pagado en parte'},
          {'id': 'DL-0009', 'fecha': '2026-06-09', 'estado': 'parchment', 'kg': 77, 'total': 1540, 'debe': 0, 'situacion': 'Pagado'},
        ]}}), 200);
      }
      return r;
    }

    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient(conCerradas));
    expect(find.text('Pagado en parte'), findsOneWidget);
    expect(find.text('77 kg'), findsNothing); // paid: hidden
    expect(find.text('S/ 900'), findsNothing); // settled advance: hidden
    // The summary counts only what is pending: S/ 2,000 bought, S/ 1,700 of it already paid (18 Nov 2026).
    final lista = find.ancestor(of: find.text('Ver también lo cerrado'), matching: find.byType(Scrollable)).first;
    for (var i = 0; i < 10 && find.text('Comprado pendiente de pago:').evaluate().isEmpty; i++) {
      await tester.drag(lista, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(find.text('Comprado pendiente de pago:'), findsOneWidget);
    expect(find.text('S/ 2,000'), findsWidgets);
    expect(find.text('− S/ 1,700'), findsOneWidget);
    await tester.ensureVisible(find.text('Ver también lo cerrado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver también lo cerrado'));
    await tester.pumpAndSettle();
    expect(find.text('77 kg'), findsOneWidget);
    for (var i = 0; i < 10 && find.text('Comprado:').evaluate().isEmpty; i++) {
      await tester.drag(lista, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(find.text('Comprado:'), findsOneWidget); // with the closed ones, all that was bought
    expect(find.text('S/ 900'), findsWidgets);
  });

  testWidgets('a farmer has Cerrar cuentas and no Pago mensual; it shows what will happen, then closes (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    Future<http.Response> conCierre(http.Request req) async {
      if (req.url.path.endsWith('/proveedores/P-0001/cierre')) {
        return http.Response(jsonEncode({'cierre': {'compras': 2, 'debe': 1000, 'adelantos': 300, 'con_adelantos': 300, 'solicitar': 700,
          'queda_adelanto': 0, 'ya_solicitadas': 0, 'ya_solicitado': 0}}), 200);
      }
      if (req.url.path.endsWith('/registrar/cerrarCuentas')) {
        pedidos.add(req);
        return http.Response(jsonEncode({'ok': true, 'resultado': {'con_adelantos': 300, 'solicitado': 700, 'queda_adelanto': 0}}), 200);
      }
      return responder(req);
    }

    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      expect(find.text('Pago mensual'), findsNothing); // a farmer
      await tester.tap(find.text('Cerrar cuentas'));
      await tester.pumpAndSettle();
      for (final t in ['Por pagar', 'S/ 1,000 · 2 compras', 'Adelantos abiertos', 'Se paga con adelantos', 'Monto a pedir ahora (S/)']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.text('Queda en adelantos'), findsNothing);
      // The farmer asks only S/ 500 now: S/ 200 stays owed (18 Nov 2026).
      await tester.enterText(find.widgetWithText(TextField, 'Monto a pedir ahora (S/)'), '500');
      await tester.pumpAndSettle();
      expect(find.text('Queda por pagar'), findsOneWidget);
      expect(find.text('S/ 200'), findsWidgets);
      await tester.enterText(find.widgetWithText(TextField, 'Monto a pedir ahora (S/)'), '900');
      await tester.pumpAndSettle();
      expect(find.textContaining('hasta S/ 700'), findsOneWidget); // more than what is owed
      await tester.enterText(find.widgetWithText(TextField, 'Monto a pedir ahora (S/)'), '500');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Cerrar cuentas'));
      await tester.pumpAndSettle();
    }, () => MockClient(conCierre));
    final body = jsonDecode(pedidos.lastWhere((r) => r.url.path.endsWith('/registrar/cerrarCuentas')).body);
    expect(body['proveedorId'], 'P-0001');
    expect('${body['monto']}', '500');
    expect(find.textContaining('Cuentas cerradas ✓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a compra opened from its provider has the owner\'s Marcar como pagado desde adelantos (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await http.runWithClient(() async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Proveedores'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
      // Últimas compras is near the top now; its compra opens the same detail as in the Compras tab.
      await tester.tap(find.text('3 nov').first);
      await tester.pumpAndSettle();
      expect(find.text('Marcar como pagado desde adelantos'), findsOneWidget);
    }, () => MockClient((req) async {
          // This compra, like DL-0002 in the mock, owes S/ 500 and its farmer has an open advance.
          if (req.url.path.endsWith('/compras/DL-0001')) {
            return responder(http.Request('GET', req.url.replace(path: req.url.path.replaceAll('DL-0001', 'DL-0002'))));
          }
          return responder(req);
        }));
  });

  testWidgets('Finanzas shows how much evidence a row has, and its detail shows the image itself (18 Nov 2026)', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    expect(find.textContaining('1 evidencia'), findsOneWidget);
    await http.runWithClient(() async {
      await tester.tap(find.text('Pedro Ramírez Ñique'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.textContaining('Ver evidencia'), findsNothing);
    expect(find.text('Evidencia'), findsOneWidget);
    expect(find.text('Subir evidencia'), findsOneWidget);
    final r = pedidos.lastWhere((r) => r.url.path.endsWith('/evidencias'));
    expect(r.url.queryParameters, {'tipo': 'purchase', 'id': 'PU-0001'});
  });

  testWidgets('gastos and advance requests also offer Subir evidencia', (tester) async {
    await abrir(tester, rol: 'owner');
    await entrarFinanzas(tester);
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Gas')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(find.text('Pagar gasto'), findsOneWidget);
    expect(find.text('Subir evidencia'), findsOneWidget);
    expect(find.textContaining('Ver evidencia'), findsNothing); // none yet
    await tester.tapAt(const Offset(10, 10)); // close the menu
    await tester.pumpAndSettle();
    await http.runWithClient(() async {
      await tester.ensureVisible(find.text('Misael Cusi')); // Pendientes: one list (18 Nov 2026)
      await tester.pumpAndSettle();
      await tester.tap(find.text('Misael Cusi'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    for (final t in ['Aprobar y entregar', 'Rechazar', 'Subir evidencia']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('the photo goes to the server with what it belongs to', (tester) async {
    await abrir(tester, rol: 'owner');
    late dynamic r;
    await http.runWithClient(() async {
      r = await AdministracionService.subirEvidencia(tipo: 'expense', id: 'EX-0001', bytes: [0xff, 0xd8, 0xff, 0xe0]);
    }, () => MockClient((req) async => responder(req)));
    expect(r.isSuccess, isTrue);
    final body = jsonDecode(pedidos.last.body) as Map;
    expect(body['tipo'], 'expense');
    expect(body['id'], 'EX-0001');
    expect(base64Decode(body['archivoBase64'] as String), [0xff, 0xd8, 0xff, 0xe0]);
  });


  // Good practices for speed (General Manager, 5 Nov 2026). Measured with this same flow before the change:
  // 4 requests for all the summaries, 0 of 3 screens with data at once, 3 category requests; now 1, 3 of 3 and 1.
  testWidgets('speed: a process opens with its data at once, the cards are not asked again for nothing, categories are kept', (tester) async {
    await abrir(tester, rol: 'owner');
    bool todos(http.Request r) => r.url.path.endsWith('/procesos') && !r.url.queryParameters.containsKey('solo');
    bool uno(http.Request r) => r.url.path.endsWith('/procesos') && r.url.queryParameters.containsKey('solo');
    expect(pedidos.where(todos).length, 1);
    final lento = MockClient((req) async {
      await Future.delayed(const Duration(seconds: 1));
      return responder(req);
    });
    for (var i = 0; i < 3; i++) {
      await http.runWithClient(() async {
        await tester.tap(find.text('Compras'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400)); // open; the server has not answered yet
        expect(find.text('Registrar compra'), findsOneWidget, reason: 'visit ${i + 1}: the data is there at once');
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }, () => lento);
    }
    // Each visit still asks the server for its own summary (money is always confirmed), never all of them again.
    expect(pedidos.where(uno).length, 3);
    expect(pedidos.where(todos).length, 1);
    // The gasto form's categories (not money) are asked once.
    for (var i = 0; i < 3; i++) {
      await http.runWithClient(() async {
        await abrirGasto(tester);
        await tester.tap(find.byTooltip('Cancelar'));
        await tester.pumpAndSettle();
      }, () => MockClient((req) async => responder(req)));
    }
    expect(pedidos.where((r) => r.url.path.endsWith('/categorias')).length, 1);
    // After saving anything, the memory is forgotten: the categories and, on coming back, the cards are asked again.
    await http.runWithClient(() async {
      final r = await AdministracionService.registrar('gasto', {'monto': 10}, clave: AdministracionService.nuevaClave('gasto'));
      expect(r.isSuccess, isTrue);
      await abrirGasto(tester);
      await tester.tap(find.byTooltip('Cancelar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
    }, () => MockClient((req) async => responder(req)));
    expect(pedidos.where((r) => r.url.path.endsWith('/categorias')).length, 2);
    expect(pedidos.where(todos).length, 2);
    expect(tester.takeException(), isNull);
  });

  test('speed: the same read asked twice at the same time goes to the server once', () async {
    var n = 0;
    await http.runWithClient(() async {
      final a = AdministracionService.compra('PU-1');
      final b = AdministracionService.compra('PU-1');
      final r = await Future.wait([a, b]);
      expect(r.every((x) => x.isSuccess), isTrue);
      await AdministracionService.compra('PU-1'); // once it answered, a new visit asks again (money is not kept)
    }, () => MockClient((req) async {
          n++;
          return http.Response(jsonEncode({'compra': {'id': 'PU-1'}}), 200);
        }));
    expect(n, 2);
  });
}
