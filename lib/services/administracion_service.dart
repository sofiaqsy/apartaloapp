import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'api_service.dart';

/// Administración: gastos, adelantos, entregas de café, pagos y pendientes.
/// Habla con /api/administracion del backend, que reenvía el login de la persona a la base de
/// operaciones (fincas). Las reglas las decide la base: miembro de la finca, sólo el dueño entrega
/// adelantos, nada se borra.
class AdministracionService {
  static String get _base => '${ApiService.baseUrl}/api/administracion/${ApiService.businessId}';
  static const _json = {'Content-Type': 'application/json'};
  static final _random = Random.secure();

  // ─── Memoria corta (buenas prácticas de rendimiento, General Manager 5 nov 2026) ───────────────────────────────
  // Sin librerías ni base local: sólo mapas en memoria, que se pierden al cerrar la app.
  // - Una misma lectura pedida dos veces a la vez sale una sola vez (_enCurso).
  // - Las categorías de gasto (no son dinero) se guardan 10 minutos.
  // - El último resumen de cada proceso se muestra al instante al abrir su pantalla, que igual lo pide de nuevo:
  //   el dinero siempre lo confirma el servidor.
  // - Cada vez que algo se guarda, la memoria se borra y [version] sube: quien mostraba datos sabe que cambiaron.
  static final Map<String, Future<ApiResponse<Map<String, dynamic>>>> _enCurso = {};
  static final Map<String, (DateTime, Map<String, dynamic>)> _guardado = {};
  static final Map<String, Map<String, dynamic>> _procesosVistos = {};
  static const _vidaCategorias = Duration(minutes: 10);

  /// Sube cada vez que se guarda algo con éxito (formularios, pagos, evidencias, conciliar…).
  static int version = 0;

  /// Olvida todo lo guardado en memoria (al entrar con otra cuenta o negocio, y en las pruebas).
  static void olvidarMemoria() {
    _enCurso.clear();
    _guardado.clear();
    _procesosVistos.clear();
  }

  static void _seGuardoAlgo() {
    version++;
    _guardado.clear();
    _procesosVistos.clear();
  }

  /// El último resumen recibido de un proceso ('compras', 'finanzas'…) de este negocio, o null.
  static Map<String, dynamic>? procesoEnMemoria(String clave) => _procesosVistos['${ApiService.businessId}/$clave'];

  static void _recordarProcesos(Map<String, dynamic> data) {
    data.forEach((k, v) {
      if (v is Map) _procesosVistos['${ApiService.businessId}/$k'] = Map<String, dynamic>.from(v);
    });
  }

  /// Clave única por envío: si la señal falla y se reintenta, la base guarda una sola vez.
  static String nuevaClave(String formulario) {
    final suffix = List.generate(8, (_) => _random.nextInt(36).toRadixString(36)).join();
    return '$formulario-${DateTime.now().millisecondsSinceEpoch}-$suffix';
  }

  /// formulario: gasto, pagoGasto, adelanto, aprobarAdelanto, rechazarAdelanto, entrega, precio, pago, proveedor, retiro.
  static Future<ApiResponse<Map<String, dynamic>>> registrar(
    String formulario,
    Map<String, dynamic> datos, {
    required String clave,
  }) async {
    try {
      final res = await http
          .post(Uri.parse('$_base/registrar/$formulario'), headers: _json, body: jsonEncode({...datos, 'clientRef': clave}))
          .timeout(const Duration(seconds: 25));
      final body = _decode(res.body);
      if (res.statusCode == 200 && body is Map && body['ok'] == true) {
        _seGuardoAlgo();
        return ApiResponse.success(Map<String, dynamic>.from(body['result'] ?? {}));
      }
      return ApiResponse.error(_mensaje(res.statusCode, body));
    } catch (_) {
      return ApiResponse.error('No se guardó: revisa la señal e inténtalo de nuevo. No se duplicará.');
    }
  }

  static Future<ApiResponse<Map<String, dynamic>>> pendientes() => _get('pendientes');

  /// Este teléfono recibe las notificaciones de las áreas de la persona (General Manager, 10 nov 2026): Nuevo pedido a
  /// Comercialización, Pago pendiente a Finanzas. [quitar] al cerrar sesión, antes de salir.
  static Future<bool> telefonoParaAvisos(String token, {String? plataforma, bool quitar = false}) async {
    try {
      final url = Uri.parse('$_base/push-token');
      final body = jsonEncode({'token': token, if (plataforma != null) 'platform': plataforma});
      final res = await (quitar ? http.delete(url, headers: _json, body: body) : http.post(url, headers: _json, body: body))
          .timeout(const Duration(seconds: 15));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<ApiResponse<Map<String, dynamic>>> resumen() => _get('resumen');

  /// Tarjetas Compras y Producción: {compras: {...}, produccion: {...}} (el dinero sólo para dueños).
  /// Con [solo] (p. ej. 'compras') el servidor calcula sólo ese proceso: la pantalla de un proceso no pide todos.
  static Future<ApiResponse<Map<String, dynamic>>> procesos({String? solo}) async {
    final r = await _get(solo == null ? 'procesos' : 'procesos?solo=${Uri.encodeComponent(solo)}');
    if (r.isSuccess) _recordarProcesos(r.data!);
    return r;
  }

  /// Pestaña Compras: compras de la más nueva a la más antigua, de [limit] en [limit] ({compras, total, hayMas}).
  static Future<ApiResponse<Map<String, dynamic>>> compras({int offset = 0, int limit = 20}) => _get('compras?offset=$offset&limit=$limit');

  /// Finanzas: una pestaña ('compras', 'gastos' o 'adelantos') de [limit] en [limit] ({filas, total, hayMas}): lo que
  /// espera (Pendiente o Urgente) y lo pagado o decidido el último mes. Sólo dueños (lo decide la base).
  static Future<ApiResponse<Map<String, dynamic>>> finanzasLista(String tipo, {int offset = 0, int limit = 20}) =>
      _get('finanzas/lista?tipo=${Uri.encodeComponent(tipo)}&offset=$offset&limit=$limit');

  /// Finanzas → Movimientos (dueños): el estado de una cuenta ([cuenta]; sin ella, el banco), del más nuevo al más
  /// antiguo, de 20 en 20, con el saldo después de cada movimiento; la última página trae el saldo inicial.
  /// En el banco trae las líneas reales del BCP (las guarda la extensión) cruzadas con los pagos, cada una con su estado.
  static Future<ApiResponse<Map<String, dynamic>>> movimientosCuenta(
          {String? cuenta, int offset = 0, int limit = 20, String? buscar, String? estado}) =>
      _get('finanzas/movimientos?${Uri(queryParameters: {
        if (cuenta != null) 'cuenta': cuenta,
        if (buscar != null && buscar.trim().isNotEmpty) 'buscar': buscar.trim(),
        if (estado != null) 'estado': estado,
        'offset': '$offset',
        'limit': '$limit',
      }).query}');

  /// Una línea del banco ({movimiento}, dueños): con qué se concilió o, si no, los registros del mismo monto que
  /// podrían ser (sugerencias) o sin_coincidencias.
  static Future<ApiResponse<Map<String, dynamic>>> movimiento(int id) => _get('finanzas/movimientos/$id');

  /// Conciliar una línea del banco con una sugerencia: [tipo] pago, pedido, gasto o compra y su [ref]. Un gasto o
  /// una compra se pagan con esa línea del banco.
  static Future<ApiResponse<Map<String, dynamic>>> conciliarMovimiento(int id, String tipo, String ref, {required String clave}) =>
      _post('finanzas/movimientos/$id/conciliar', {'tipo': tipo, 'ref': ref, 'clientRef': clave});

  /// Conciliar manualmente (General Manager, 15 dic 2026): las compras y gastos por pagar que pueden ser esta línea del
  /// banco aunque el monto sea otro, del más parecido al menos, de 20 en 20 ({candidatos, hayMas}). Las reglas (qué se
  /// puede hacer con la diferencia) vienen del servidor en cada uno.
  static Future<ApiResponse<Map<String, dynamic>>> candidatosConciliar(int id, {String q = '', int offset = 0}) =>
      _get('finanzas/movimientos/$id/candidatos?${Uri(queryParameters: {if (q.isNotEmpty) 'q': q, 'offset': '$offset'}).query}');

  /// Paga esa compra o gasto con el monto del banco. [cierre]: 'pagado' (cerrada, sea cual sea la diferencia) o
  /// 'pendiente' (el resto se sigue debiendo). [debe] es lo que la persona vio que se debía.
  static Future<ApiResponse<Map<String, dynamic>>> conciliarManual(int id, String tipo, String ref,
          {required String cierre, required num debe, required String clave}) =>
      _post('finanzas/movimientos/$id/conciliar-manual', {'tipo': tipo, 'ref': ref, 'cierre': cierre, 'debe': debe, 'clientRef': clave});

  /// Tostar café (General Manager, 5 nov 2026): el lote con el que se tuesta un producto ({lote: {id, codigo, kg, de}},
  /// vacío si ninguno tiene café): el que crece con sus compras, el suyo en la tienda o el más nuevo de sus compras.
  static Future<ApiResponse<Map<String, dynamic>>> loteDelProducto(String productoId) =>
      _get('produccion/lote-del-producto?producto=${Uri.encodeQueryComponent(productoId)}');

  /// A quién y dónde se paga (General Manager, 5 nov 2026): para una compra, un gasto o un adelanto ([tipo] compra,
  /// gasto o adelanto), la persona, su teléfono y sus cuentas activas ({destino}). Sólo dueños.
  static Future<ApiResponse<Map<String, dynamic>>> destinoPago(String tipo, String id) =>
      _get('finanzas/destino?tipo=${Uri.encodeQueryComponent(tipo)}&id=${Uri.encodeQueryComponent(id)}');

  /// Un pago de la app ({pago}, dueños): su estado frente al banco, su número de operación y su evidencia.
  static Future<ApiResponse<Map<String, dynamic>>> pago(String id) => _get('finanzas/pagos/${Uri.encodeComponent(id)}');

  /// Escribe el número de operación del banco en un pago que no cruzó solo, y vuelve a cruzar (los formularios nunca
  /// lo piden; es una acción opcional del pago).
  static Future<ApiResponse<Map<String, dynamic>>> operacionPago(String id, String operacion, {required String clave}) =>
      _post('finanzas/pagos/${Uri.encodeComponent(id)}/operacion', {'operacion': operacion, 'clientRef': clave});

  /// Compras → Adelantos: los pedidos por aprobar (en la primera página) y los adelantos, del más nuevo al más antiguo.
  static Future<ApiResponse<Map<String, dynamic>>> adelantos({int offset = 0, int limit = 20}) => _get('adelantos?offset=$offset&limit=$limit');

  /// Detalle de un proveedor ({proveedor}); DNI o RUC, teléfono, cuentas y dinero sólo para dueños.
  static Future<ApiResponse<Map<String, dynamic>>> proveedor(String id) => _get('proveedores/${Uri.encodeComponent(id)}');

  /// Reporte de un proveedor para el PDF ({reporte}): se pide sólo al tocar Generar reporte.
  /// Reporte de Compras de [desde] a [hasta] (meses; a lo más 12, lo revisa la base). El dinero sólo llega a dueños.
  static Future<ApiResponse<Map<String, dynamic>>> reporteCompras(DateTime desde, DateTime hasta) {
    String mes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    return _get('compras/reporte?desde=${mes(desde)}&hasta=${mes(hasta)}');
  }

  /// Reporte de Producción de [desde] a [hasta] (meses; a lo más 12). Los costos sólo llegan a dueños.
  static Future<ApiResponse<Map<String, dynamic>>> reporteProduccion(DateTime desde, DateTime hasta) {
    String mes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    return _get('produccion/reporte?desde=${mes(desde)}&hasta=${mes(hasta)}');
  }

  /// Lotes verdes (General Manager, 4 nov 2026, tras la reunión de lotes): las compras que pueden entrar al lote del
  /// Blend, Agregar café al lote y Cerrar lote. Sólo dueños; lo decide la base de datos.
  /// Detalle de un lote verde (4 nov 2026): datos, producto, lo agregado y el cierre, los últimos tuestes.
  static Future<ApiResponse<Map<String, dynamic>>> loteVerde(String loteId) => _get('produccion/lotes-verdes/${Uri.encodeComponent(loteId)}');

  /// Estado de cuenta de un lote verde, de 20 en 20 (General Manager, 4 nov 2026: "don't forget the pagination").
  static Future<ApiResponse<Map<String, dynamic>>> cuentaLote(String loteId, {int desde = 0}) =>
      _get('produccion/lotes-verdes/${Uri.encodeComponent(loteId)}/cuenta?offset=$desde&limit=20');

  /// Estado de lote de un lote tostado para un producto, de 20 en 20 (General Manager, 4 nov 2026).
  static Future<ApiResponse<Map<String, dynamic>>> cuentaTostado(String tuesteId, String productoId, {int desde = 0}) =>
      _get('produccion/tostados/${Uri.encodeComponent(tuesteId)}/cuenta?producto=${Uri.encodeComponent(productoId)}&offset=$desde&limit=20');

  static Future<ApiResponse<Map<String, dynamic>>> comprasParaLote(String loteId) => _get('produccion/lotes-verdes/${Uri.encodeComponent(loteId)}/compras');

  static Future<ApiResponse<Map<String, dynamic>>> agregarCafeLote(String loteId, Map<String, dynamic> datos, {required String clave}) =>
      _post('produccion/lotes-verdes/${Uri.encodeComponent(loteId)}/agregar', {...datos, 'clientRef': clave});

  static Future<ApiResponse<Map<String, dynamic>>> cerrarLote(String loteId, num kgContados, String motivo, {required String clave}) =>
      _post('produccion/lotes-verdes/${Uri.encodeComponent(loteId)}/cerrar', {'kgContados': kgContados, 'motivo': motivo, 'clientRef': clave});

  static Future<ApiResponse<Map<String, dynamic>>> _post(String path, Map<String, dynamic> datos) async {
    try {
      final res = await http.post(Uri.parse('$_base/$path'), headers: _json, body: jsonEncode(datos)).timeout(const Duration(seconds: 25));
      final body = _decode(res.body);
      if (res.statusCode == 200 && body is Map && body['ok'] == true) {
        _seGuardoAlgo();
        return ApiResponse.success(Map<String, dynamic>.from(body['resultado'] ?? {}));
      }
      return ApiResponse.error(_mensaje(res.statusCode, body));
    } catch (_) {
      return ApiResponse.error('No se guardó: revisa la señal e inténtalo de nuevo. No se duplicará.');
    }
  }

  /// Detalle de un lote de tostado (General Manager, 4 nov 2026): entró, salió, merma, lote verde, datos del tueste,
  /// notas, fotos y kilos por producto.
  static Future<ApiResponse<Map<String, dynamic>>> tostado(String id) => _get('produccion/tostados/${Uri.encodeComponent(id)}');

  /// Reporte de Logística (General Manager, 4 nov 2026): el mismo formulario que Compras y Producción.
  static Future<ApiResponse<Map<String, dynamic>>> reporteLogistica(DateTime desde, DateTime hasta) {
    String mes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    return _get('logistica/reporte?desde=${mes(desde)}&hasta=${mes(hasta)}');
  }

  /// Los gastos de un área para su pestaña Gastos, de 20 en 20 (4 nov 2026).
  /// Comercialización → Vendedores (17 nov 2026): el equipo, quién vende con qué %, sus clientes y la comisión del mes
  /// ({puede_editar, equipo}); y los meses de un vendedor ({nombre, porcentaje, meses}).
  static Future<ApiResponse<Map<String, dynamic>>> vendedores() => _get('comercial/vendedores');
  static Future<ApiResponse<Map<String, dynamic>>> comisionesVendedor(String perfil) =>
      _get('comercial/vendedores/${Uri.encodeComponent(perfil)}');

  /// Comercialización → Por identificar (dueños, 15 dic 2026): el dinero que entró al banco y nadie concilió, de 20 en
  /// 20, del más nuevo al más antiguo ({filas, hayMas}).
  static Future<ApiResponse<Map<String, dynamic>>> porIdentificar({int desde = 0}) => _get('comercial/por-identificar?offset=$desde');

  /// Finca → Inversiones (dueños, 14 nov 2026): el dinero que ponen los dueños, de 20 en 20 ({filas, total, hayMas}).
  static Future<ApiResponse<Map<String, dynamic>>> inversiones({int desde = 0}) => _get('finca/inversiones?offset=$desde&limit=20');

  /// Los dueños, para "Quién aporta" en Registrar inversión ({aportantes}).
  static Future<ApiResponse<Map<String, dynamic>>> aportantes() => _get('finca/aportantes');

  /// Personal (1 dic 2026, sólo dueños): de 20 en 20, con búsqueda por nombre ({personal, total, hayMas}).
  static Future<ApiResponse<Map<String, dynamic>>> personal({String q = '', int desde = 0}) =>
      _get('personal?offset=$desde&limit=20${q.isEmpty ? '' : '&q=${Uri.encodeQueryComponent(q)}'}');

  /// Registrar personal (1 dic 2026): quienes del equipo todavía no están en Personal ({equipo: [{id, nombre}]}).
  static Future<ApiResponse<Map<String, dynamic>>> personalCandidatos() => _get('personal/candidatos');

  /// Finanzas → Pendientes en una sola respuesta (1 dic 2026): {compras, gastos, adelantos}, cada lista entera.
  static Future<ApiResponse<Map<String, dynamic>>> finanzasPendientes() => _get('finanzas/pendientes');

  static Future<ApiResponse<Map<String, dynamic>>> gastosArea(String area, {int desde = 0}) =>
      _get('gastos-area?area=${Uri.encodeComponent(area)}&offset=$desde&limit=20');

  /// Reportes de Finca y de Finanzas (4 nov 2026): el mismo formulario que los demás procesos.
  static Future<ApiResponse<Map<String, dynamic>>> reporteFinca(DateTime desde, DateTime hasta) => _reporte('finca', desde, hasta);
  /// [solo] 'entradas' o 'salidas': sólo lo que falta conciliar, lo que entra o lo que sale (General Manager, 9 nov 2026).
  static Future<ApiResponse<Map<String, dynamic>>> reporteFinanzas(DateTime desde, DateTime hasta, {String? solo}) =>
      _reporte('finanzas', desde, hasta, solo: solo);
  static Future<ApiResponse<Map<String, dynamic>>> _reporte(String ruta, DateTime desde, DateTime hasta, {String? solo}) {
    String mes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
    return _get('$ruta/reporte?desde=${mes(desde)}&hasta=${mes(hasta)}${solo == null ? '' : '&solo=$solo'}');
  }

  /// Comercialización (4 nov 2026): su reporte, sus clientes (de sus pedidos) y sus productos más vendidos, de 20 en 20.
  static Future<ApiResponse<Map<String, dynamic>>> reporteComercial(DateTime desde, DateTime hasta) => _reporte('comercial', desde, hasta);
  static Future<ApiResponse<Map<String, dynamic>>> clientesComercial({int desde = 0, String? buscar}) =>
      _get('comercial/clientes?offset=$desde&limit=20${buscar == null || buscar.isEmpty ? '' : '&q=${Uri.encodeComponent(buscar)}'}');
  /// Últimos pagos (General Manager, 4 nov 2026): los pagos registrados en los pedidos, de 20 en 20, cada uno con su pedido.
  static Future<ApiResponse<Map<String, dynamic>>> pagosComercial({int desde = 0}) => _get('comercial/pagos?offset=$desde&limit=20');

  static Future<ApiResponse<Map<String, dynamic>>> reporteProveedor(String id) => _get('proveedores/${Uri.encodeComponent(id)}/reporte');

  /// Cerrar cuentas, antes de confirmar (dueños, fincas 0093): {cierre: {compras, debe, adelantos, con_adelantos,
  /// solicitar, queda_adelanto, ya_solicitadas, ya_solicitado}}.
  static Future<ApiResponse<Map<String, dynamic>>> cierreProveedor(String id) => _get('proveedores/${Uri.encodeComponent(id)}/cierre');

  /// Reporte con evidencias (dueños, 10 nov 2026): la evidencia de las compras, adelantos y gastos del proveedor, cada
  /// una con a qué pertenece y un enlace de 10 minutos ({evidencias}).
  static Future<ApiResponse<Map<String, dynamic>>> evidenciasProveedor(String id) =>
      _get('proveedores/${Uri.encodeComponent(id)}/evidencias');

  /// Subir evidencia (dueños): una foto o PDF del voucher o recibo de una compra (purchase), un gasto (expense),
  /// un pedido de adelanto (advance_request) o un adelanto (advance). El servidor revisa que sea foto o PDF.
  static Future<ApiResponse<Map<String, dynamic>>> subirEvidencia(
      {required String tipo, required String id, required List<int> bytes, String? nota}) async {
    try {
      final res = await http
          .post(Uri.parse('$_base/evidencias'),
              headers: _json,
              body: jsonEncode({'tipo': tipo, 'id': id, 'archivoBase64': base64Encode(bytes), 'nota': nota, 'clientRef': nuevaClave('evidencia')}))
          .timeout(const Duration(seconds: 60));
      final body = _decode(res.body);
      if (res.statusCode == 200 && body is Map && body['ok'] == true) return ApiResponse.success(Map<String, dynamic>.from(body));
      return ApiResponse.error(_mensaje(res.statusCode, body));
    } catch (_) {
      return ApiResponse.error('No se subió: revisa la señal e inténtalo de nuevo.');
    }
  }

  /// La evidencia de un registro ({evidencias}), con enlaces que sirven 10 minutos.
  static Future<ApiResponse<Map<String, dynamic>>> evidencias(String tipo, String id) =>
      _get('evidencias?tipo=${Uri.encodeComponent(tipo)}&id=${Uri.encodeComponent(id)}');

  /// Detalle de una compra ({compra}); el precio y los pagos sólo para dueños.
  static Future<ApiResponse<Map<String, dynamic>>> compra(String id) => _get('compras/${Uri.encodeComponent(id)}');

  /// Compras → Adelantos: un adelanto con sus partes, las compras que lo usaron y su número de operación ({adelanto}).
  static Future<ApiResponse<Map<String, dynamic>>> adelanto(String id) => _get('adelantos/${Uri.encodeComponent(id)}');

  /// Mis solicitudes: lo que la persona pidió y en qué quedó (Administración ve todas).
  static Future<ApiResponse<Map<String, dynamic>>> solicitudes() => _get('solicitudes');

  /// Categorías de gasto con el área y el centro de costo que sugieren, y la lista de áreas.
  static Future<ApiResponse<Map<String, dynamic>>> categorias() => _get('categorias', vida: _vidaCategorias);

  /// Qué área pondría la base a un gasto (para Combustible: compra o entrega del mismo día, o la de la persona).
  /// Registrar gasto (16 nov 2026): la categoría del proveedor elegido, por su último gasto o Servicios si es un
  /// servicio ({categoria, por}; categoria null si no se sabe).
  static Future<ApiResponse<Map<String, dynamic>>> sugerirCategoria(String proveedorId) =>
      _get('sugerir-categoria?proveedor=${Uri.encodeQueryComponent(proveedorId)}');

  static Future<ApiResponse<Map<String, dynamic>>> sugerirArea(String categoria, [String? fecha]) =>
      _get('sugerir-area?categoria=${Uri.encodeQueryComponent(categoria)}${fecha == null ? '' : '&fecha=$fecha'}');

  /// Mi área: las áreas de la persona y, de la elegida, sus gastos por mes y los últimos.
  static Future<ApiResponse<Map<String, dynamic>>> miArea([String? area]) =>
      _get(area == null ? 'mi-area' : 'mi-area?area=${Uri.encodeQueryComponent(area)}');

  /// El equipo del negocio (sólo dueños): nombre, rol y áreas activas de cada persona.
  static Future<ApiResponse<Map<String, dynamic>>> equipo() => _get('equipo');

  /// Áreas sugeridas para una persona según lo que registró en 60 días (sólo dueños).
  static Future<ApiResponse<Map<String, dynamic>>> sugerenciaAreas(String perfilId) => _get('equipo/${Uri.encodeComponent(perfilId)}/sugerencia');

  /// Busca personas por nombre o apodo, de a una página: {personas, total, hayMas}.
  /// [area]: sólo los proveedores de ese proceso (los asignados o los que le vendieron un gasto).
  static Future<ApiResponse<Map<String, dynamic>>> buscarPersonas({String q = '', String? rol, String? area, int offset = 0, int limit = 20}) {
    final qs = Uri(queryParameters: {
      if (q.isNotEmpty) 'q': q,
      if (rol != null) 'rol': rol,
      if (area != null) 'area': area,
      'offset': '$offset',
      'limit': '$limit',
    }).query;
    return _get('personas/buscar?$qs');
  }

  static Future<ApiResponse<List<Map<String, dynamic>>>> personas() async {
    try {
      final res = await http.get(Uri.parse('$_base/personas')).timeout(const Duration(seconds: 20));
      final body = _decode(res.body);
      if (res.statusCode == 200 && body is List) {
        return ApiResponse.success(body.map((e) => Map<String, dynamic>.from(e as Map)).toList());
      }
      return ApiResponse.error(_mensaje(res.statusCode, body));
    } catch (_) {
      return ApiResponse.error('Sin conexión');
    }
  }

  /// Una lectura. Si la misma ya está en camino, se espera esa (no sale dos veces). Con [vida], una respuesta buena
  /// se reutiliza ese tiempo (sólo datos que no son dinero; se borra al guardar algo).
  static Future<ApiResponse<Map<String, dynamic>>> _get(String path, {Duration? vida}) {
    final url = '$_base/$path';
    final guardado = _guardado[url];
    if (vida != null && guardado != null && DateTime.now().difference(guardado.$1) < vida) {
      return Future.value(ApiResponse.success(Map<String, dynamic>.from(guardado.$2)));
    }
    final enCurso = _enCurso[url];
    if (enCurso != null) return enCurso;
    final version0 = version;
    final pedido = _leer(url).then((r) {
      // Si mientras tanto se guardó algo, la respuesta puede ser vieja: no se recuerda.
      if (vida != null && r.isSuccess && version0 == version) _guardado[url] = (DateTime.now(), Map<String, dynamic>.from(r.data!));
      return r;
    }).whenComplete(() {
      _enCurso.remove(url); // sin devolverlo: whenComplete esperaría al mismo pedido y nunca terminaría
    });
    _enCurso[url] = pedido;
    return pedido;
  }

  static Future<ApiResponse<Map<String, dynamic>>> _leer(String url) async {
    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      final body = _decode(res.body);
      if (res.statusCode == 200 && body is Map) return ApiResponse.success(Map<String, dynamic>.from(body));
      return ApiResponse.error(_mensaje(res.statusCode, body));
    } catch (_) {
      return ApiResponse.error('Sin conexión');
    }
  }

  static dynamic _decode(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static String _mensaje(int status, dynamic body) {
    if (status == 401) return 'Vuelve a iniciar sesión';
    if (status == 403) return 'Sin acceso a la administración de este negocio';
    if (status == 503) return 'La administración aún no está activada en el servidor';
    if (body is Map && body['error'] != null) return body['error'].toString();
    return 'No se pudo guardar';
  }
}
