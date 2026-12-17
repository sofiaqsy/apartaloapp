part of 'administracion_tab.dart';

// ─── Procesos (antes Registrar): tarjetas por proceso ───────────────────────
// General Manager, 3 nov 2026: Registrar se ordena por proceso. Cada tarjeta muestra un resumen
// (lotes y café de hoy) y al entrar tiene sus acciones: Compras (compras, adelantos, pagar
// compras) y Producción (tostar café). Los datos vienen de la base: purchasing_summary y
// production_summary, que leen nuestros registros y los lotes y tuestes de Apartalo sin cambiarlos.

/// Estados de una compra (General Manager, 3 nov 2026, tras la reunión con Compras, Finanzas, Calidad y TI).
const _coloresCompra = {
  'Sin precio': Colors.orange,
  // Lo que todavía se debe va en naranja, igual que Pendiente en Finanzas (General Manager, 3 nov 2026).
  'Por pagar': Colors.orange,
  'Pago solicitado': Colors.indigo, // Compras tocó "Solicitar pago": espera a Finanzas
  'Pagado en parte': Colors.orange,
  'Pagado': Colors.green,
  'Rechazado': Colors.red,
};
const _decisiones = {
  'accepted': 'Aceptado',
  'accepted_with_discount': 'Aceptado con descuento',
  'rejected': 'Rechazado',
  'on_hold': 'En espera',
};

const _estadosCafe = {'parchment': 'Pergamino', 'cherry': 'Cereza', 'green': 'Verde', 'roasted': 'Tostado', 'packaged': 'Empacado'};

String _kg(dynamic v) {
  final n = (v is num) ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  final s = n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toStringAsFixed(1);
  return '${s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')} kg';
}

String _soles(dynamic v) {
  final n = (v is num) ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  return 'S/ ${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2).replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
}

String _fechaCorta(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '';
  const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  return '${d.day} ${meses[d.month - 1]}';
}

/// "Lunes 2 de noviembre": el día de la semana, el día y el mes (General Manager, 4 nov 2026, para los lotes de tostado).
/// La fecha viene como "2026-11-02" (día de Lima); se lee tal cual, sin pasar por la hora del teléfono.
String _fechaLarga(dynamic iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  if (d == null) return '';
  const dias = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
  const meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
  return '${dias[d.weekday - 1]} ${d.day} de ${meses[d.month - 1]}';
}

/// Ancho en píxeles para decodificar una foto que ocupa 1/[columnas] de la pantalla: una foto del teléfono pesa unos
/// 48 MB en memoria a tamaño completo y menos de 1 MB a este tamaño. Sólo en miniaturas; al abrirla se ve completa.
int _anchoMiniatura(BuildContext context, int columnas) =>
    (MediaQuery.sizeOf(context).width / columnas * MediaQuery.devicePixelRatioOf(context)).round();

Map<String, dynamic> _mapa(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _lista(dynamic v) => v is List ? v.map(_mapa).toList() : <Map<String, dynamic>>[];

/// Las mismas áreas que Perfil marca: las guardadas que son de la persona; sin nada guardado, la principal.
/// (Los dueños sin áreas asignadas tienen todas.) null si no se pudo leer.
Future<Set<String>?> _areasMarcadas() async {
  final r = await AdministracionService.miArea();
  List<String> guardadas = [];
  try {
    guardadas = (await SharedPreferences.getInstance()).getStringList(claveAreasElegidas) ?? [];
  } catch (_) {}
  if (!r.isSuccess) return null;
  final todas = ((r.data!['areas'] as List?) ?? []).map(_mapa).toList();
  final asignadas = todas.where((a) => a['role'] == 'lead' || a['role'] == 'member').toList();
  final mias = asignadas.isNotEmpty ? asignadas : todas;
  final validas = mias.map((a) => '${a['area']}').toSet();
  final elegidas = guardadas.where(validas.contains).toSet();
  if (elegidas.isEmpty && mias.isNotEmpty) {
    elegidas.add('${mias.firstWhere((a) => a['principal'] == true, orElse: () => mias.first)['area']}');
  }
  return elegidas;
}

Future<T?> _abrirPantalla<T>(BuildContext context, Widget pantalla) => Navigator.of(context).push<T>(CupertinoPageRoute(builder: (_) => pantalla));

class _Registrar extends StatefulWidget {
  const _Registrar({required this.esDueno});
  final bool esDueno;

  @override
  State<_Registrar> createState() => _RegistrarState();
}

class _RegistrarState extends State<_Registrar> {
  Map<String, dynamic>? _finca;
  Map<String, dynamic>? _compras;
  Map<String, dynamic>? _produccion;
  Map<String, dynamic>? _comercial;
  Map<String, dynamic>? _logistica;
  Map<String, dynamic>? _finanzas;
  Map<String, dynamic>? _personal; // sólo dueños (1 dic 2026)
  String? _error;
  Set<String>? _areas; // las áreas marcadas en Perfil; null mientras carga
  bool _cargado = false; // ya llegaron los resúmenes (hasta entonces cada tarjeta muestra su carga)
  DateTime? _cargadoEn; // cuándo llegaron; al volver de un proceso se piden de nuevo sólo si algo cambió o ya pasó un minuto
  int _version = -1; // AdministracionService.version de esa carga

  @override
  void initState() {
    super.initState();
    cambioDeAreas.addListener(_leerAreas);
    _cargar();
  }

  @override
  void dispose() {
    cambioDeAreas.removeListener(_leerAreas);
    super.dispose();
  }

  Future<void> _leerAreas() async {
    final m = await _areasMarcadas();
    if (mounted && m != null) setState(() => _areas = m);
  }

  Future<void> _cargar() async {
    _leerAreas();
    final version = AdministracionService.version;
    final r = await AdministracionService.procesos();
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) {
        _cargado = true;
        _cargadoEn = DateTime.now();
        _version = version;
        // El servidor sólo manda los procesos de las áreas de la persona; los que faltan quedan en null.
        Map<String, dynamic>? de(String k) => r.data![k] is Map ? _mapa(r.data![k]) : null;
        _finca = de('finca');
        _compras = de('compras');
        _produccion = de('produccion');
        _comercial = de('comercial');
        _logistica = de('logistica');
        // Finanzas es dinero: sólo para dueños (la base responde "solo_duenos" a los demás).
        final fin = de('finanzas');
        _finanzas = fin == null || fin['solo_duenos'] == true ? null : fin;
        // Personal (General Manager, 1 dic 2026): el servidor sólo lo manda a los dueños.
        _personal = de('personal');
      }
    });
  }

  // Al volver de un proceso, los resúmenes se piden de nuevo sólo si dentro se guardó algo o tienen más de un minuto
  // (antes se pedían siempre: los seis procesos en cada vuelta).
  Future<void> _entrar(Widget pantalla) async {
    await _abrirPantalla<String>(context, pantalla);
    if (!mounted) return;
    final cargadoEn = _cargadoEn;
    if (_version != AdministracionService.version || cargadoEn == null || DateTime.now().difference(cargadoEn) > const Duration(minutes: 1)) {
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Una tarjeta por proceso, en el orden que pidió la General Manager (3 nov 2026): Comercialización,
    // Producción, Compras y Finca al final.
    // Registrar gasto y el retiro de efectivo están dentro de cada proceso (General Manager, 3 nov 2026).
    // Sólo se ven las de las áreas marcadas en Perfil → Mis áreas (General Manager, 3 nov 2026).
    final tarjetas = <(String, Object?, Widget)>[
      (
        'commercial',
        _comercial,
        _TarjetaProceso(
          titulo: 'Comercialización',
          indicadores: _comercial == null ? null : _indicadoresComercial(_comercial!),
          error: _error,
          onTap: () => _entrar(_ComercialScreen(esDueno: widget.esDueno)),
        )
      ),
      (
        'production',
        _produccion,
        _TarjetaProceso(
          titulo: 'Producción',
          indicadores: _produccion == null ? null : _indicadoresProduccion(_produccion!),
          error: _error,
          onTap: () => _entrar(_ProduccionScreen(esDueno: widget.esDueno)),
        )
      ),
      (
        'sourcing',
        _compras,
        _TarjetaProceso(
          titulo: 'Compras',
          indicadores: _compras == null ? null : _indicadoresCompras(_compras!, widget.esDueno),
          error: _error,
          onTap: () => _entrar(_ComprasScreen(esDueno: widget.esDueno)),
        )
      ),
      (
        'fulfillment',
        _logistica,
        _TarjetaProceso(
          titulo: 'Logística',
          indicadores: _logistica == null ? null : _indicadoresLogistica(_logistica!, widget.esDueno),
          error: _error,
          onTap: () => _entrar(_LogisticaScreen(esDueno: widget.esDueno)),
        )
      ),
      (
        'farm',
        _finca,
        _TarjetaProceso(
          titulo: 'Finca',
          indicadores: _finca == null ? null : _indicadoresFinca(_finca!, widget.esDueno),
          error: _error,
          onTap: () => _entrar(_FincaScreen(esDueno: widget.esDueno)),
        )
      ),
      (
        'finance',
        _finanzas,
        _TarjetaProceso(
          titulo: 'Finanzas',
          indicadores: _finanzas == null ? null : _indicadoresFinanzas(_finanzas!),
          error: _error,
          onTap: () => _entrar(const _FinanzasScreen()),
        )
      ),
      // Personal (General Manager, 1 dic 2026): el sueldo de cada mes de quienes trabajan en la empresa; sólo dueños.
      (
        'people',
        _personal,
        _TarjetaProceso(
          titulo: 'Personal',
          indicadores: _personal == null ? null : _indicadoresPersonal(_personal!),
          error: _error,
          onTap: () => _entrar(const _PersonalScreen()),
        )
      ),
    ];
    final areas = _areas;
    // Marcada en Perfil y, ya cargado, con datos del servidor (que no manda procesos de áreas ajenas).
    final visibles = areas == null
        ? <Widget>[]
        : [
            for (final (area, datos, t) in tarjetas)
              if (areas.contains(area) && (!_cargado || datos != null)) t
          ];
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (areas == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (visibles.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Tus áreas marcadas no tienen tarjeta aquí. Marca Finca, Compras, Producción o Comercial en Perfil → Mis áreas.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade700),
              ),
            ),
          for (final (i, t) in visibles.indexed) ...[if (i > 0) const SizedBox(height: 10), t],
        ],
      ),
    );
  }
}

/// Un dato de un proceso: ícono, valor grande, nombre y una nota corta. [atencion] lo marca en naranja
/// sólo cuando alguien tiene que hacer algo (por ejemplo café sin precio).
/// [tono] es el color propio del dato (siempre el mismo para ese dato, no dice si es bueno o malo).
class _Indicador {
  const _Indicador(this.icono, this.valor, this.nombre, {this.nota, this.atencion = false, this.tono = Colors.blue});
  final MaterialColor tono;
  final IconData icono;
  final String valor;
  final String nombre;
  final String? nota;
  final bool atencion;
}

const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

/// Finca: siempre 4. Dueños: gastos del mes, por pagar, gastos del año y cosecha del año.
/// El equipo no ve dinero: cuántos gastos, parcelas, actividades del mes y cosecha.
List<_Indicador> _indicadoresFinca(Map<String, dynamic> f, bool esDueno) {
  final mes = _mapa(f['gastos_mes']);
  final anio = _mapa(f['gastos_anio']);
  final cosecha = _mapa(f['cosecha']);
  final nMes = (mes['n'] as num?)?.toInt() ?? 0;
  final gastos = (int n) => '$n ${n == 1 ? 'gasto' : 'gastos'}';
  final cosechaInd =
      _Indicador(Icons.agriculture, _kg(cosecha['kg']), 'Cosecha', tono: Colors.green, nota: 'cereza · ${cosecha['anio'] ?? DateTime.now().year}');
  if (esDueno && mes['total'] != null) {
    final porPagar = (_mapa(f['por_pagar'])['total'] as num?) ?? 0;
    return [
      _Indicador(Icons.receipt_long, _soles(mes['total']), 'Gastos este mes',
          tono: Colors.orange, nota: '${_meses[DateTime.now().month - 1]} · ${gastos(nMes)}'),
      _Indicador(Icons.account_balance_wallet, _soles(porPagar), 'Por pagar',
          tono: Colors.blue, atencion: porPagar > 0, nota: porPagar > 0 ? 'gastos de finca' : 'todo pagado'),
      _Indicador(Icons.calendar_month, _soles(anio['total']), 'Gastos en el año',
          tono: Colors.purple, nota: '${DateTime.now().year} · ${gastos((anio['n'] as num?)?.toInt() ?? 0)}'),
      cosechaInd,
    ];
  }
  final parcelas = _mapa(f['parcelas']);
  final nAct = (f['actividades_mes'] as num?)?.toInt() ?? 0;
  return [
    _Indicador(Icons.receipt_long, '$nMes', 'Gastos este mes', tono: Colors.orange, nota: 'registrados'),
    cosechaInd,
    _Indicador(Icons.landscape, '${parcelas['n'] ?? 0}', 'Parcelas', tono: Colors.brown, nota: '${parcelas['hectareas'] ?? 0} ha'),
    _Indicador(Icons.event_note, '$nAct', 'Labores del mes', tono: Colors.blue, nota: 'en las parcelas'),
  ];
}

/// Compras: siempre 4. Dueños: lo recibido, lo que falta precio, lo que se debe y los adelantos.
/// El equipo no ve dinero: en su lugar, el café en almacén y el último recibido.
List<_Indicador> _indicadoresCompras(Map<String, dynamic> c, bool esDueno) {
  final mes = _mapa(c['mes']);
  final sinPrecio = _mapa(c['sin_precio']);
  final nRecibidos = (mes['recibidos'] as num?)?.toInt() ?? 0;
  final nSinPrecio = (sinPrecio['n'] as num?)?.toInt() ?? 0;
  // Comprado: sólo el café que no se rechazó (General Manager, 3 nov 2026).
  final rechazados = (c['rechazados_mes'] as num?)?.toInt() ?? 0;
  final recibido = _Indicador(Icons.move_to_inbox, _kg(mes['kg']), 'Comprado',
      tono: Colors.green,
      nota: '${_meses[DateTime.now().month - 1]} · $nRecibidos ${nRecibidos == 1 ? 'compra' : 'compras'}'
          '${rechazados > 0 ? ' · $rechazados ${rechazados == 1 ? 'rechazada' : 'rechazadas'}' : ''}');
  final precio = _Indicador(Icons.sell_outlined, '$nSinPrecio', 'Sin precio',
      tono: Colors.orange, nota: nSinPrecio == 0 ? 'todo con precio' : _kg(sinPrecio['kg']), atencion: nSinPrecio > 0);
  if (esDueno && c['por_pagar'] != null) {
    final porPagar = _mapa(c['por_pagar']);
    final adelantos = _mapa(c['adelantos']);
    final nPagar = (porPagar['n'] as num?)?.toInt() ?? 0;
    final nAdel = (adelantos['n'] as num?)?.toInt() ?? 0;
    return [
      recibido,
      _Indicador(Icons.account_balance_wallet, _soles(porPagar['total']), 'Por pagar',
          tono: Colors.blue, nota: '$nPagar ${nPagar == 1 ? 'compra' : 'compras'}', atencion: nPagar > 0),
      _Indicador(Icons.handshake, _soles(adelantos['saldo']), 'Adelantos abiertos',
          tono: Colors.purple, nota: '$nAdel ${nAdel == 1 ? 'persona' : 'personas'}'),
    ];
  }
  final almacen = _lista(c['almacen']);
  final kgAlmacen = almacen.fold<double>(0, (t, a) => t + ((a['kg'] as num?)?.toDouble() ?? 0));
  return [
    recibido,
    precio,
    _Indicador(Icons.inventory_2_outlined, _kg(kgAlmacen), 'En almacén',
        tono: Colors.brown, nota: almacen.map((a) => _estadosCafe[a['estado']] ?? '${a['estado']}').join(', ')),
    _Indicador(Icons.event, c['ultimo'] == null ? '—' : _fechaCorta(c['ultimo']), 'Última compra', tono: Colors.blue),
  ];
}

/// Producción: siempre 4. Café tostado, café verde, lotes de tostado del mes y merma.
List<_Indicador> _indicadoresProduccion(Map<String, dynamic> p) {
  final lotes = _lista(p['lotes_verdes']);
  final tuestes = _lista(p['tuestes']);
  final mes = _mapa(p['mes']);
  final enCurso = tuestes.where((t) => t['estado'] == 'in_progress').length;
  final programados = tuestes.length - enCurso;
  return [
    // Primero el tostado, luego el verde (General Manager, 3 nov 2026).
    _Indicador(Icons.coffee, _kg(p['tostado_kg']), 'Café tostado', tono: Colors.orange, nota: 'disponible'),
    _Indicador(Icons.eco, _kg(p['verde_kg']), 'Café verde', tono: Colors.green, nota: '${lotes.length} ${lotes.length == 1 ? 'lote' : 'lotes'}'),
    _Indicador(Icons.local_fire_department, '${mes['tuestes'] ?? 0}', 'Lotes de tostado este mes', // antes "Tuestes" (General Manager, 4 nov 2026)
        tono: Colors.blue,
        nota: enCurso > 0 ? '$enCurso tostando ahora' : (programados > 0 ? '$programados programados' : 'ninguno programado'),
        atencion: enCurso > 0),
    _Indicador(Icons.trending_down, mes['merma_pct'] != null ? '${mes['merma_pct']}%' : '—', 'Merma',
        tono: Colors.red, nota: '${_kg(mes['kg_verde'])} → ${_kg(mes['kg_tostado'])}'),
  ];
}

/// Logística: siempre 4. Primero lo que hay que despachar y lo entregado en el mes (pedidos de la tienda);
/// luego, dueños: gastos del mes y por pagar; equipo: en camino y cuántos gastos.
List<_Indicador> _indicadoresLogistica(Map<String, dynamic> l, bool esDueno) {
  int n(dynamic v) => (v as num?)?.toInt() ?? 0;
  final despachar = n(l['por_despachar']);
  final camino = n(l['en_camino']);
  final mes = _mapa(l['gastos_mes']);
  String pedidos(int k) => '$k ${k == 1 ? 'pedido' : 'pedidos'}';
  final primeros = [
    _Indicador(Icons.outbox, pedidos(despachar), 'Por despachar',
        tono: Colors.orange, atencion: despachar > 0, nota: camino > 0 ? '$camino en camino' : 'de la tienda'),
    _Indicador(Icons.local_shipping, pedidos(n(l['entregados_mes'])), 'Entregados', tono: Colors.green, nota: _meses[DateTime.now().month - 1]),
  ];
  if (esDueno && mes['total'] != null) {
    final porPagar = (_mapa(l['por_pagar'])['total'] as num?) ?? 0;
    return [
      ...primeros,
      _Indicador(Icons.receipt_long, _soles(mes['total']), 'Gastos este mes',
          tono: Colors.purple, nota: '${n(mes['n'])} ${n(mes['n']) == 1 ? 'gasto' : 'gastos'} · flete, empaque'),
      _Indicador(Icons.account_balance_wallet, _soles(porPagar), 'Por pagar',
          tono: Colors.blue, atencion: porPagar > 0, nota: porPagar > 0 ? 'gastos de logística' : 'todo pagado'),
    ];
  }
  return [
    ...primeros,
    _Indicador(Icons.route, pedidos(camino), 'En camino', tono: Colors.blue, nota: 'enviados'),
    _Indicador(Icons.receipt_long, '${n(mes['n'])}', 'Gastos este mes', tono: Colors.purple, nota: 'registrados'),
  ];
}

/// Finanzas (sólo dueños): siempre 4. Primero todo lo que espera pago y los adelantos por aprobar.
List<_Indicador> _indicadoresFinanzas(Map<String, dynamic> f) {
  final compras = _mapa(f['compras']);
  final gastos = _mapa(f['gastos']);
  final adelantos = _mapa(f['adelantos']);
  num v(Map m) => (m['total'] as num?) ?? num.tryParse('${m['total']}') ?? 0;
  int n(Map m) => (m['n'] as num?)?.toInt() ?? 0;
  String cuantos(int k, String uno, String varios) => '$k ${k == 1 ? uno : varios}';
  final porPagar = v(compras) + v(gastos);
  return [
    _Indicador(Icons.payments, _soles(porPagar), 'Por pagar',
        tono: Colors.blue, atencion: porPagar > 0, nota: '${cuantos(n(compras), 'compra', 'compras')} · ${cuantos(n(gastos), 'gasto', 'gastos')}'),
    _Indicador(Icons.handshake, _soles(v(adelantos)), 'Adelantos por aprobar',
        tono: Colors.purple, atencion: n(adelantos) > 0, nota: cuantos(n(adelantos), 'solicitud', 'solicitudes')),
    _Indicador(Icons.shopping_bag, _soles(v(compras)), 'Compras por pagar',
        tono: Colors.green,
        nota: '${cuantos(n(compras), 'solicitada', 'solicitadas')}'
            '${((f['sin_solicitar'] as num?) ?? 0) > 0 ? ' · ${f['sin_solicitar']} sin solicitar' : ''}'),
    _Indicador(Icons.receipt_long, _soles(v(gastos)), 'Gastos por pagar', tono: Colors.orange, nota: cuantos(n(gastos), 'gasto', 'gastos')),
  ];
}

/// Personal (1 dic 2026): cuántas personas, sus sueldos del mes, el próximo día de pago y quién no tiene cuenta.
List<_Indicador> _indicadoresPersonal(Map<String, dynamic> p) {
  final n = (p['total'] as num?)?.toInt() ?? 0;
  final sinCuenta = (p['sin_cuenta'] as num?)?.toInt() ?? 0;
  final dia = (p['proximo_dia'] as num?)?.toInt();
  final hoy = DateTime.now();
  final mesPago = dia == null || dia >= hoy.day ? hoy.month : hoy.month % 12 + 1;
  return [
    _Indicador(Icons.badge_outlined, '$n', n == 1 ? 'Persona' : 'Personas', tono: Colors.teal, nota: 'con sueldo cada mes'),
    _Indicador(Icons.payments_outlined, _soles(p['mensual'] ?? 0), 'Sueldos al mes', tono: Colors.blue, nota: 'los paga Finanzas'),
    _Indicador(Icons.event_outlined, dia == null ? '-' : 'Día $dia', 'Próximo pago',
        tono: Colors.purple, nota: dia == null ? 'sin sueldos' : _meses[mesPago - 1]),
    _Indicador(Icons.account_balance_outlined, '$sinCuenta', 'Sin cuenta',
        tono: Colors.orange, atencion: sinCuenta > 0, nota: sinCuenta == 0 ? 'todos con cuenta' : 'falta dónde transferir'),
  ];
}

/// Comercialización: siempre 4, de las ventas de la tienda por mes (pedidos no cancelados).
/// "Por cobrar" no va aquí: el estado de pago de los pedidos en la base no coincide con el reporte;
/// la lista de clientes por cobrar está dentro, en el reporte de ventas.
List<_Indicador> _indicadoresComercial(Map<String, dynamic> c) {
  final meses = _lista(c['meses']);
  final hoy = DateTime.now();
  String clave(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
  Map<String, dynamic> mes(DateTime d) => meses.firstWhere((m) => '${m['month']}'.startsWith(clave(d)), orElse: () => <String, dynamic>{});
  num n(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;
  final actual = mes(hoy);
  final anterior = mes(DateTime(hoy.year, hoy.month - 1));
  final pedidos = n(actual['orders']);
  final anio = meses.where((m) => '${m['month']}'.startsWith('${hoy.year}-'));
  final pedidosAnio = anio.fold<num>(0, (t, m) => t + n(m['orders']));
  String plural(num k) => '$k ${k == 1 ? 'pedido' : 'pedidos'}';
  return [
    _Indicador(Icons.point_of_sale, _soles(n(actual['total'])), 'Vendido este mes',
        tono: Colors.green, nota: '${_meses[hoy.month - 1]} · ${plural(pedidos)}'),
    _Indicador(Icons.history, _soles(n(anterior['total'])), 'Mes anterior',
        tono: Colors.blue, nota: '${_meses[DateTime(hoy.year, hoy.month - 1).month - 1]} · ${plural(n(anterior['orders']))}'),
    _Indicador(Icons.receipt, pedidos > 0 ? _soles((n(actual['total']) / pedidos).round()) : '—', 'Ticket promedio',
        tono: Colors.purple, nota: 'por pedido este mes'),
    _Indicador(Icons.calendar_month, _soles(anio.fold<num>(0, (t, m) => t + n(m['total']))), 'En el año',
        tono: Colors.orange, nota: '${hoy.year} · ${plural(pedidosAnio)}'),
  ];
}

/// Tarjeta de un proceso (estándar, General Manager 3 nov 2026): el nombre y una flecha, y siempre 4 datos
/// en dos filas. Toda la tarjeta abre el proceso.
class _TarjetaProceso extends StatelessWidget {
  const _TarjetaProceso({required this.titulo, required this.indicadores, required this.onTap, this.error});
  final String titulo;
  final List<_Indicador>? indicadores; // null mientras carga
  final VoidCallback onTap;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final datos = indicadores;
    return Material(
      color: Colors.blue.shade50,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(titulo, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
              Icon(Icons.chevron_right, color: Colors.grey.shade700),
            ]),
            const SizedBox(height: 6),
            if (datos == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: error != null ? Text(error!) : const Center(child: CircularProgressIndicator()),
              )
            else
              // En la tarjeta sólo los 2 más importantes (General Manager, 3 nov 2026); los 4 están dentro.
              _CuatroDatos(indicadores: datos.take(2).toList()),
          ]),
        ),
      ),
    );
  }
}

/// Los 4 datos en una cuadrícula de 2 x 2. En la tarjeta van en cajas blancas; arriba de la pantalla
/// del proceso ([grande]) cada caja lleva el color propio del dato.
class _CuatroDatos extends StatelessWidget {
  const _CuatroDatos({required this.indicadores, this.grande = false});
  final List<_Indicador> indicadores;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    // La información se ve como información, no como botones (General Manager, 3 nov 2026): nada de cajas
    // por dato, sólo líneas finas entre ellos. En la tarjeta, toda la tarjeta es el único botón; en la pantalla
    // del proceso, los 4 van en un solo panel gris que no se toca.
    final linea = grande ? Colors.grey.shade300 : Colors.blue.shade100;
    final filas = <Widget>[];
    for (var i = 0; i < indicadores.length; i += 2) {
      if (i > 0) filas.add(Divider(height: 1, thickness: 1, color: linea));
      filas.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _DatoCaja(indicadores[i], grande: grande)),
          VerticalDivider(width: 17, thickness: 1, color: linea),
          Expanded(child: i + 1 < indicadores.length ? _DatoCaja(indicadores[i + 1], grande: grande) : const SizedBox()),
        ]),
      ));
    }
    if (!grande) return Column(children: filas);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
      child: Column(children: filas),
    );
  }
}

class _DatoCaja extends StatelessWidget {
  const _DatoCaja(this.d, {this.grande = false});
  final _Indicador d;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final color = grande ? d.tono.shade700 : (d.atencion ? Colors.orange.shade800 : Colors.blue.shade700);
    final valorColor = d.atencion ? Colors.orange.shade800 : Colors.black87;
    // Sin caja ni sombra: el ícono lleva el color propio del dato y nada invita a tocarlo.
    return Padding(
      padding: EdgeInsets.symmetric(vertical: grande ? 10 : 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(d.icono, size: grande ? 22 : 20, color: color)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(d.valor, style: TextStyle(fontSize: grande ? 21 : 18, height: 1.15, fontWeight: FontWeight.bold, color: valorColor)),
            ),
            Text(d.nombre, style: TextStyle(fontSize: 13, height: 1.2, color: Colors.grey.shade800), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (d.nota != null && d.nota!.isNotEmpty)
              Text(d.nota!, style: TextStyle(fontSize: 12, height: 1.2, color: Colors.grey.shade600), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

/// Botones de acción del proceso: todos del mismo tamaño, dos por fila (General Manager, 3 nov 2026).
class _Acciones extends StatelessWidget {
  const _Acciones({required this.acciones});
  final List<(IconData, String, VoidCallback)> acciones;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.3,
      children: [
        for (final (icono, texto, onTap) in acciones)
          Material(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [
                  Icon(icono, size: 24, color: Colors.blue.shade700),
                  const SizedBox(width: 8),
                  Expanded(
                    child:
                        Text(texto, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

/// Pantalla de un proceso: resumen, acciones y listas. Se carga sola y se refresca deslizando hacia abajo.
abstract class _ProcesoState<T extends StatefulWidget> extends State<T> {
  Map<String, dynamic>? datos;
  String? error;
  String get clave; // 'compras' o 'produccion'

  @override
  void initState() {
    super.initState();
    // El resumen que ya trajo su tarjeta se ve al instante (sin rueda de carga); igual se pide de nuevo enseguida,
    // así el dinero siempre lo confirma el servidor.
    datos = AdministracionService.procesoEnMemoria(clave);
    cargar();
  }

  Future<void> cargar() async {
    final r = await AdministracionService.procesos(solo: clave);
    if (!mounted) return;
    setState(() {
      error = r.isSuccess ? null : r.error;
      if (r.isSuccess && r.data![clave] is! Map) error = 'Este proceso no es de tus áreas.';
      if (r.isSuccess && r.data![clave] is Map) datos = _mapa(r.data![clave]);
    });
  }

  /// Abre un formulario; al guardar, el resumen se vuelve a cargar.
  Future<void> formulario(String form, {Map<String, dynamic> fijos = const {}, String? subtitulo, Map<String, dynamic> iniciales = const {}}) async {
    if (await _abrirFormulario(context, form, fijos: fijos, subtitulo: subtitulo, iniciales: iniciales)) cargar();
  }

  /// Un campo de la pantalla tiene el foco (el teclado está abierto).
  bool escribiendo = false;

  Widget pantalla(String titulo, List<Widget> Function(Map<String, dynamic> d) contenido, {VoidCallback? alFinal, Widget? botonFlotante}) {
    final d = datos;
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      // El botón flotante se esconde mientras se escribe, para no tapar la lista sobre el teclado; vuelve al cerrarlo
      // (General Manager, 6 nov 2026, como en Pedidos). Se mira el foco, no la altura del teclado.
      floatingActionButton: escribiendo ? null : botonFlotante,
      body: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) {
          if (mounted && f != escribiendo) setState(() => escribiendo = f);
        },
        child: NotificationListener<ScrollNotification>(
          // Cerca del final de la lista se pide la página siguiente (listas largas, como los proveedores).
          onNotification: (n) {
            if (alFinal != null && n.metrics.extentAfter < 300) alFinal();
            return false;
          },
          child: RefreshIndicator(
            onRefresh: cargar,
            child: d == null
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: error != null ? Text(error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                    ),
                  ])
                : ListView(
                    // Con botón flotante, espacio al final para que no tape la última fila.
                    padding: EdgeInsets.fromLTRB(16, 16, 16, botonFlotante == null ? 16 : 88),
                    children: contenido(d)),
          ),
        ),
      ),
    );
  }
}

Widget _vacio(String texto) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(texto, style: TextStyle(color: Colors.grey.shade600)),
    );

// ─── Partes de la pantalla de un proceso ─────────────────────────────────────
// Estándar (General Manager, 3 nov 2026, de su ejemplo de Producción): los 4 datos con su color, dos
// botones grandes con la acción principal, pestañas para las listas, y cada fila es una ficha blanca.

/// Pestañas debajo de las acciones: el texto elegido en azul y subrayado.
class _Pestanas extends StatelessWidget {
  const _Pestanas({required this.nombres, required this.elegida, required this.onElegir, this.anchoPorNombre = false});
  final List<String> nombres;
  /// Cada pestaña tan ancha como su nombre, para que un nombre largo ("Lotes de tostado") se lea sin achicarse (4 nov 2026).
  final bool anchoPorNombre;
  final int elegida;
  final ValueChanged<int> onElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8), // menos espacio bajo los botones (General Manager, 4 nov 2026)
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
      child: Row(children: [
        for (final (i, n) in nombres.indexed)
          Expanded(
            flex: anchoPorNombre ? (n.length < 6 ? 6 : n.length) : 1,
            child: InkWell(
              onTap: () => onElegir(i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: i == elegida ? Colors.blue.shade700 : Colors.transparent, width: 3)),
                ),
                // Si no cabe, el texto se achica un poco en vez de cortarse.
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(n,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: nombres.length > 3 ? 14 : 16, // cuatro pestañas caben en una línea del iPhone
                          fontWeight: FontWeight.w600,
                          color: i == elegida ? Colors.blue.shade700 : Colors.grey.shade600,
                        ))),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Título de la lista con cuántos hay a la derecha ("6 lotes").
Widget _encabezado(String titulo, String cuenta) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(children: [
        Expanded(child: Text(titulo, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        Text(cuenta, style: TextStyle(fontSize: 15, color: Colors.grey.shade700)),
      ]),
    );

/// Una etiqueta corta en una caja de color (el código del lote, la fecha).
class _Insignia extends StatelessWidget {
  const _Insignia(this.texto, {this.tono = Colors.blue});
  final String texto;
  final MaterialColor tono;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(color: tono.shade50, borderRadius: BorderRadius.circular(10)),
      child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, color: tono.shade800)),
    );
  }
}

/// La misma caja de color que [_Insignia], con un ícono en vez de texto.
class _InsigniaIcono extends StatelessWidget {
  const _InsigniaIcono(this.icono, {this.tono = Colors.blue});
  final IconData icono;
  final MaterialColor tono;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: tono.shade50, borderRadius: BorderRadius.circular(10)),
      child: Icon(icono, color: tono.shade700),
    );
  }
}

/// Un número o estado corto en una píldora de color (76 %, Sin precio).
class _Pildora extends StatelessWidget {
  const _Pildora(this.texto, this.tono);
  final String texto;
  final MaterialColor tono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: tono.shade50, borderRadius: BorderRadius.circular(20)),
      child: Text(texto,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: tono.shade800), maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Ficha blanca de una fila. Sin flecha: las filas de estas listas no abren otra pantalla.
class _Ficha extends StatelessWidget {
  const _Ficha({required this.inicio, required this.titulo, this.detalle, this.debajo, this.fin, this.onTap});
  final Widget inicio;
  final String titulo;
  final String? detalle;
  final Widget? debajo; // un dibujo bajo el texto, por ejemplo las bolsas de un lote tostado
  final Widget? fin;
  final VoidCallback? onTap; // con acción: ficha blanca y flecha; sin acción: fila simple con una línea debajo

  @override
  Widget build(BuildContext context) {
    final fila = Row(children: [
      inicio,
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (detalle != null)
            Text(detalle!, style: TextStyle(fontSize: 13, color: Colors.grey.shade700), maxLines: 2, overflow: TextOverflow.ellipsis),
          if (debajo != null) Padding(padding: const EdgeInsets.only(top: 6), child: debajo),
        ]),
      ),
      // La etiqueta siempre pegada a la derecha, junto a la flecha (General Manager, 3 nov 2026); el texto toma el
      // resto. Nunca más de 150 de ancho, así no empuja la fila fuera de la pantalla.
      if (fin != null) ...[
        const SizedBox(width: 8),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150), child: fin!),
      ],
      if (onTap != null) Icon(Icons.chevron_right, color: Colors.grey.shade600),
    ]);
    // Lo que no se toca no parece botón (General Manager, 3 nov 2026): sin caja blanca, sólo una línea fina.
    if (onTap == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade200))),
        child: fila,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade300)),
            child: fila,
          ),
        ),
      ),
    );
  }
}

/// Lista de proveedores de un proceso dentro de su pantalla: buscar por nombre o apodo, de 20 en 20 desde el
/// servidor al llegar al final, con su carga. Compras: los agricultores que venden café; Finca y Producción: los
/// proveedores de su área (General Manager, 3 nov 2026).
mixin _ProveedoresDelProceso<T extends StatefulWidget> on State<T> {
  String? get rolProveedores => null;
  String? get areaProveedores => null;
  String get vacioProveedores => 'Todavía no hay proveedores de este proceso.';

  // Proveedores: de 20 en 20 desde el servidor, con búsqueda por nombre o apodo (como el buscador de personas).
  static const _porPagina = 20;
  final List<Map<String, dynamic>> _proveedores = [];
  String _busqueda = '';
  bool _cargandoProv = false;
  bool _hayMasProv = true;
  int? _totalProv;
  String? _errorProv;
  int _pedidoProv = 0; // descarta respuestas viejas si la búsqueda cambió
  Timer? _espera;

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  /// Otra vez desde el principio, por ejemplo después de Registrar proveedor.
  void recargarProveedores() {
    setState(() {
      _proveedores.clear();
      _hayMasProv = true;
      _totalProv = null;
      _errorProv = null;
      _cargandoProv = false;
      _pedidoProv++;
    });
    masProveedores();
  }

  /// Primera página al abrir la pestaña.
  void abrirProveedores() {
    if (_proveedores.isEmpty && _hayMasProv && !_cargandoProv) masProveedores();
  }

  void _buscarProveedor(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _busqueda = texto.trim();
        _proveedores.clear();
        _hayMasProv = true;
        _totalProv = null;
        _errorProv = null;
        _cargandoProv = false;
        _pedidoProv++;
      });
      masProveedores();
    });
  }

  Future<void> masProveedores() async {
    if (_cargandoProv || !_hayMasProv) return;
    final pedido = _pedidoProv;
    setState(() => _cargandoProv = true);
    final r = await AdministracionService.buscarPersonas(
        q: _busqueda, rol: rolProveedores, area: areaProveedores, offset: _proveedores.length, limit: _porPagina);
    if (!mounted || pedido != _pedidoProv) return;
    setState(() {
      _cargandoProv = false;
      if (r.isSuccess) {
        _proveedores.addAll(((r.data!['personas'] as List?) ?? []).map(_mapa));
        _hayMasProv = r.data!['hayMas'] == true;
        _totalProv = (r.data!['total'] as num?)?.toInt();
      } else {
        _errorProv = r.error;
        _hayMasProv = false;
      }
    });
  }

  String _queEs(Map<String, dynamic> p) {
    const vende = {'cherry': 'vende cereza', 'parchment': 'vende pergamino', 'both': 'vende cereza y pergamino'};
    final partes = [
      if (p['agricultor'] == true) 'Agricultor${p['vende'] != null ? ' · ${vende[p['vende']] ?? p['vende']}' : ''}',
      if (p['comprador'] == true) 'Comprador',
      if (p['agricultor'] != true && p['comprador'] != true) p['servicio'] == true ? 'Proveedor de servicios' : 'Proveedor',
      if (p['recogidoPorNombre'] != null) 'lo recoge ${p['recogidoPorNombre']}',
      if ((p['detalle'] ?? '').toString().isNotEmpty) '${p['detalle']}',
    ];
    return partes.join(' · ');
  }

  String _inicialesProv(String nombre) =>
      nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0].toUpperCase()).join();

  List<Widget> _listaProveedores() => [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por nombre o apodo', border: OutlineInputBorder()),
            textInputAction: TextInputAction.search,
            onChanged: _buscarProveedor,
          ),
        ),
        _encabezado('Proveedores', _totalProv == null ? '' : '$_totalProv'),
        for (final p in _proveedores)
          _Ficha(
            inicio: _Insignia(_inicialesProv('${p['nombre'] ?? ''}'), tono: p['agricultor'] == true ? Colors.green : Colors.blue),
            titulo: '${p['nombre'] ?? 'Sin nombre'}',
            detalle: _queEs(p),
            // Cada proveedor abre su detalle (General Manager, 3 nov 2026).
            onTap: () => _abrirPantalla<void>(context, _ProveedorDetalleScreen(id: '${p['id']}')),
          ),
        if (_errorProv != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_errorProv!, textAlign: TextAlign.center))
        else if (_cargandoProv || _hayMasProv)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_proveedores.isEmpty)
          _vacio(_busqueda.isEmpty ? vacioProveedores : 'Nadie con ese nombre.'),
      ];
}

// ─── Logística ───────────────────────────────────────────────────────────────

class _LogisticaScreen extends StatefulWidget {
  const _LogisticaScreen({required this.esDueno});
  final bool esDueno;

  @override
  State<_LogisticaScreen> createState() => _LogisticaScreenState();
}

class _LogisticaScreenState extends _ProcesoState<_LogisticaScreen> with _ProveedoresDelProceso, _GastosDelArea, _ReporteDelProceso {
  // Las mismas buenas prácticas de Compras y Producción (General Manager, 4 nov 2026; las pestañas y el reporte los
  // propuso el área de Logística): sin datos arriba, pestañas Por despachar | Entregados | Proveedores | Gastos.
  int _pestana = 0; // 0 Por despachar, 1 Entregados, 2 Proveedores, 3 Gastos

  @override
  String get clave => 'logistica';
  @override
  String? get areaProveedores => 'fulfillment';
  @override
  String get vacioProveedores => 'Todavía no hay proveedores de logística (empaque, transporte).';
  @override
  String get areaGastos => 'fulfillment';
  @override
  String get vacioGastos => 'Todavía no hay gastos de Logística.';
  @override
  bool get duenoGastos => widget.esDueno;

  @override
  String get nombreReporte => 'Logística';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) => AdministracionService.reporteLogistica(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => LogisticaPdfService.generarBytes(reporte);

  // Los pedidos, de 20 en 20 desde el servidor, como la pestaña Pedidos: por despachar los más antiguos primero (son
  // los siguientes); entregados y cancelados, los más nuevos primero. Cada pedido abre su detalle completo.
  static const _vistas = ['PENDIENTES', 'HISTORIAL'];
  final _pedidos = [<Map<String, dynamic>>[], <Map<String, dynamic>>[]];
  final _paginas = [0, 0];
  final _hayMas = [true, true];
  final _cargandoPedidos = [false, false];
  final _errores = <String?>[null, null];
  int _vuelta = 0;

  @override
  Future<void> cargar() async {
    _vuelta++;
    for (var i = 0; i < 2; i++) {
      _pedidos[i].clear();
      _paginas[i] = 0;
      _hayMas[i] = true;
      _cargandoPedidos[i] = false;
      _errores[i] = null;
    }
    await Future.wait([super.cargar(), _masPedidos(_pestana < 2 ? _pestana : 0)]);
  }

  Future<void> _masPedidos(int i) async {
    if (_cargandoPedidos[i] || !_hayMas[i]) return;
    final vuelta = _vuelta;
    setState(() => _cargandoPedidos[i] = true);
    final r = await ApiService.getPedidos(vista: _vistas[i], pagina: _paginas[i] + 1, limite: 20, orden: i == 0 ? 'antiguos' : null);
    if (!mounted || vuelta != _vuelta) return;
    setState(() {
      _cargandoPedidos[i] = false;
      if (r.isSuccess && r.data != null) {
        _pedidos[i].addAll(r.data!.pedidos);
        _paginas[i]++;
        _hayMas[i] = r.data!.hayMas;
      } else {
        _errores[i] = r.error ?? 'No se pudieron cargar los pedidos.';
        _hayMas[i] = false;
      }
    });
  }

  List<Widget> _listaPedidos(int i) {
    final pedidos = _pedidos[i];
    return [
      if (pedidos.isEmpty && !_cargandoPedidos[i])
        _vacio(_errores[i] ?? (i == 0 ? 'No hay pedidos por despachar.' : 'Todavía no hay pedidos entregados.')),
      for (final p in pedidos) _fichaPedido(context, p, onActualizado: cargar),
      // Sin texto al final de la lista: sólo la carga mientras llega la siguiente página.
      if (_cargandoPedidos[i]) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return pantalla('Logística', botonFlotante: botonReporte(), alFinal: () {
      if (_pestana < 2) _masPedidos(_pestana);
      if (_pestana == 2) masProveedores();
      if (_pestana == 3) masGastos();
    }, (d) {
      return [
        // Sin datos arriba, como Compras y Producción: la tarjeta de Procesos ya los muestra (4 nov 2026).
        _Acciones(acciones: [
          (
            Icons.receipt_long,
            _titulos['gasto']!, // el mismo nombre en cada proceso; el área va fija (General Manager, 3 nov 2026)
            () => formulario('gasto', fijos: const {'area': 'fulfillment'}, subtitulo: 'Área: Logística')
          ),
        ]),
        _Pestanas(
          nombres: const ['Por despachar', 'Entregados', 'Proveedores', 'Gastos'],
          anchoPorNombre: true,
          elegida: _pestana,
          onElegir: (i) {
            setState(() => _pestana = i);
            if (i < 2 && _pedidos[i].isEmpty) _masPedidos(i);
            if (i == 2) abrirProveedores();
            if (i == 3) cargarGastos();
          },
        ),
        if (_pestana == 3)
          ...listaGastos()
        else if (_pestana == 2)
          ..._listaProveedores()
        else
          ..._listaPedidos(_pestana),
      ];
    });
  }
}

// ─── Finanzas ────────────────────────────────────────────────────────────────

/// Abre Finanzas (al tocar un aviso de Pago pendiente, 10 nov 2026).
Future<void> abrirFinanzas(BuildContext context) => _abrirPantalla<void>(context, const _FinanzasScreen());

/// Abre Finanzas con un comprobante compartido, para elegir qué se pagó (ver [_FinanzasScreen.comprobante]).
/// Con [tipo] y [fila] (el último registro abierto, 18 nov 2026) se abre ese registro de una vez, con el comprobante.
Future<void> pagarConComprobante(BuildContext context, String imagen, {String? tipo, Map<String, dynamic>? fila}) =>
    _abrirPantalla<void>(context, _FinanzasScreen(comprobante: imagen, primeroTipo: tipo, primero: fila));

/// Finanzas paga lo que piden las otras áreas (General Manager, 3 nov 2026): compras con precio, gastos, y
/// aprueba los adelantos. Cada fila abre su pago (transferencia por defecto; el número de operación llega solo
/// con el archivo del BCP). Sólo dueños.
class _FinanzasScreen extends StatefulWidget {
  const _FinanzasScreen({this.comprobante, this.primeroTipo, this.primero});

  /// El último registro abierto, que se abre al entrar (con el comprobante compartido).
  final String? primeroTipo;
  final Map<String, dynamic>? primero;

  /// Un comprobante compartido desde WhatsApp (General Manager, 7 nov 2026: con el área Finanzas se abre lo que está
  /// por pagar): arriba se ve el comprobante, se marca lo que coincide con su monto y, al pagar con el formulario de
  /// siempre, la imagen queda como la evidencia de ese pago. Al salir, la copia temporal se borra.
  final String? comprobante;

  @override
  State<_FinanzasScreen> createState() => _FinanzasScreenState();
}

class _FinanzasScreenState extends _ProcesoState<_FinanzasScreen> with _ReporteDelProceso {
  // Rediseñada con el área (General Manager, 4 nov 2026; la propuesta de Finanzas): sin datos arriba, los mismos pagos
  // y aprobaciones de siempre y el reporte en PDF. Sin pestaña "Gastos del área": Finanzas paga los gastos de todas las
  // áreas en Gastos. Movimientos en lugar de Proveedores (General Manager, 5 nov 2026).
  // Pendientes en lugar de Compras, Gastos y Adelantos (General Manager, 18 nov 2026: "join Compras gastos adelantos in
  // just one option like Pendientes"): una sola lista, primero lo que espera pago o aprobación (lo urgente primero, luego
  // lo más antiguo) y después lo pagado o decidido del último mes, lo más nuevo primero.
  int _pestana = 0; // 0 Pendientes, 1 Movimientos

  ComprobanteLeido? _leido;
  bool _pagadoConComprobante = false;

  @override
  void initState() {
    super.initState();
    final c = widget.comprobante;
    if (c != null) {
      ComprobanteService.leer(c).then((l) {
        if (mounted) setState(() => _leido = l);
      });
    }
    final t = widget.primeroTipo, f = widget.primero;
    if (t != null && f != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _detalle(t, f);
      });
    }
  }

  /// El monto de la fila coincide con el del comprobante (sólo lo que espera pago).
  bool _coincide(Map<String, dynamic> f, Object? monto) {
    final m = _leido?.monto;
    final v = monto is num ? monto.toDouble() : double.tryParse('$monto');
    return widget.comprobante != null && m != null && v != null && _esperaFila(f) && (v - m).abs() < 0.005;
  }

  /// Arriba de Finanzas, en lugar de las acciones: el comprobante y lo que se leyó.
  Widget _comprobanteArriba() {
    final l = _leido;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(File(widget.comprobante!), width: 72, height: 96, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const SizedBox(width: 72, height: 96, child: Icon(Icons.broken_image_outlined))),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            l == null
                ? 'Leyendo el comprobante…'
                : l.monto == null
                    ? 'No se leyó el monto.'
                    : 'Comprobante de ${_soles(l.monto)}${l.operacion != null ? '\nNº de operación ${l.operacion}' : ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text('Elige lo que se pagó: págalo o, si ya está pagado, sube el comprobante. Queda como su evidencia.', style: TextStyle(color: Colors.grey.shade700)),
        ]),
      ),
    ]);
  }

  @override
  String get nombreReporte => 'Finanzas';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) => AdministracionService.reporteFinanzas(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => FinanzasPdfService.generarBytes(reporte);
  // Sólo lo que falta conciliar, lo que entra o lo que sale (General Manager, 9 nov 2026).
  @override
  List<ReporteOpcion> get opcionesReporte => [
        for (final (solo, texto, ayuda) in const [
          ('entradas', 'Entradas por conciliar', 'Sólo el dinero que entró y falta conciliar: en el banco y no en la app, o al revés.'),
          ('salidas', 'Salidas por conciliar', 'Sólo el dinero que salió y falta conciliar: en el banco y no en la app, o al revés.'),
        ])
          ReporteOpcion(
            texto: texto,
            ayuda: ayuda,
            pedir: (desde, hasta) => AdministracionService.reporteFinanzas(desde, hasta, solo: solo),
            armar: FinanzasPdfService.porConciliarBytes,
          ),
      ];

  @override
  String get clave => 'finanzas';

  // Cada pestaña: lo que espera (Pendiente o Urgente) y lo del último mes, de 20 en 20 desde el servidor
  // (General Manager, 3 nov 2026). Se pide recién al abrir la pestaña.
  static const _tipos = ['compras', 'gastos', 'adelantos'];
  final _filas = [<Map<String, dynamic>>[], <Map<String, dynamic>>[], <Map<String, dynamic>>[]];
  final _cargando = [false, false, false];
  final _hayMas = [true, true, true];
  final _errores = <String?>[null, null, null];
  int _vuelta = 0; // al recargar, las respuestas viejas se descartan

  /// Recarga el resumen y vuelve a empezar las listas (después de pagar, aprobar o subir evidencia).
  @override
  Future<void> cargar() async {
    _vuelta++;
    for (var i = 0; i < 3; i++) {
      _filas[i].clear();
      _cargando[i] = false;
      _hayMas[i] = true;
      _errores[i] = null;
    }
    _vueltaMov++;
    _movimientos.clear();
    _cargandoMov = false;
    _hayMasMov = true;
    _errorMov = null;
    _inicial = null;
    _pendientes = null;
    _errorPend = null;
    _mostrados = 20;
    _cargandoPend = false;
    await Future.wait([super.cargar(), if (_pestana == 0) _cargarPendientes() else _masMovimientos()]);
  }

  // Pendientes: las tres listas juntas. Cada una trae sólo el último mes, así que se piden enteras y se muestran de 20 en
  // 20 al bajar.
  List<(int, Map<String, dynamic>)>? _pendientes; // (0 compra, 1 gasto, 2 adelanto; la fila)
  String? _errorPend;
  bool _cargandoPend = false;
  int _mostrados = 20;

  Future<void> _cargarPendientes() async {
    if (_cargandoPend) return;
    _cargandoPend = true;
    final vuelta = _vuelta;
    // Las tres listas en una sola respuesta (General Manager, 1 dic 2026: "the first charge is really slow"); antes se
    // pedían de 20 en 20, una página después de otra. Si el servidor no la tiene todavía, como antes.
    final r = await AdministracionService.finanzasPendientes();
    if (!mounted || vuelta != _vuelta) return;
    if (r.isSuccess && _tipos.every((t) => r.data?[t] is List)) {
      for (var i = 0; i < 3; i++) {
        _filas[i]
          ..clear()
          ..addAll(_lista(r.data![_tipos[i]]));
        _hayMas[i] = false;
        _errores[i] = null;
      }
    } else {
      await Future.wait([for (var i = 0; i < 3; i++) _todas(i)]);
    }
    if (vuelta == _vuelta) _cargandoPend = false;
    if (!mounted || vuelta != _vuelta) return;
    // Una compra pagada sólo con adelantos no es de Finanzas: no salió dinero, sólo se actualizó en Compras (General
    // Manager, 18 nov 2026: "the fields paid from adelanto should not create a pending in finanzas, it is just an update
    // inside compras"). Lo que espera pago sí sale siempre.
    bool soloAdelantos(int i, Map<String, dynamic> f) {
      if (i != 0 || _esperaFila(f)) return false;
      final adel = (f['de_adelantos'] as num?) ?? num.tryParse('${f['de_adelantos']}') ?? 0;
      final pagado = (f['pagado'] as num?) ?? num.tryParse('${f['pagado']}') ?? 0;
      return adel > 0 && adel >= pagado;
    }

    final todas = [for (var i = 0; i < 3; i++) for (final f in _filas[i]) if (!soloAdelantos(i, f)) (i, f)];
    String cuando((int, Map<String, dynamic>) x) => '${x.$2['pagado_el'] ?? x.$2['decidido_el'] ?? x.$2['fecha'] ?? ''}';
    final esperan = todas.where((x) => _esperaFila(x.$2)).toList()
      ..sort((a, b) {
        final u = (a.$2['estado'] == 'Urgente' ? 0 : 1).compareTo(b.$2['estado'] == 'Urgente' ? 0 : 1);
        return u != 0 ? u : cuando(a).compareTo(cuando(b));
      });
    final hechas = todas.where((x) => !_esperaFila(x.$2)).toList()..sort((a, b) => cuando(b).compareTo(cuando(a)));
    setState(() {
      _errorPend = _errores.firstWhere((e) => e != null, orElse: () => null);
      _pendientes = [...esperan, ...hechas];
    });
  }

  /// Una lista entera, página por página (a lo más 10 páginas de 20).
  Future<void> _todas(int i) async {
    for (var n = 0; n < 10 && _hayMas[i] && _errores[i] == null; n++) {
      _cargando[i] = false;
      await _mas(i);
    }
  }

  // Movimientos (General Manager, 5 nov 2026): el estado de una cuenta, como el Estado de lote; lo que entra en verde y
  // lo que sale en naranja, con el saldo después de cada uno, de 20 en 20, y el saldo inicial al final.
  // Con el diseño de una app de banco (General Manager, 5 nov 2026, con una imagen): arriba el saldo disponible y lo que
  // entró y salió en el mes; la lista por día, con Buscar y Filtrar por estado. Sin Caja (efectivo): sólo el banco.
  Map<String, dynamic> _cuentaMov = const {};
  Map<String, dynamic>? _resumen;
  final List<Map<String, dynamic>> _movimientos = [];
  bool _cargandoMov = false;
  bool _hayMasMov = true;
  String? _errorMov;
  Map<String, dynamic>? _inicial;
  int _vueltaMov = 0; // al buscar o filtrar, las respuestas viejas se descartan
  bool _verSaldo = true;
  bool _buscando = false;
  final _buscar = TextEditingController();
  Timer? _esperaBuscar;
  String? _filtro; // un estado; null, todos

  static const _estadosMov = ['Conciliado', 'Falta en la app', 'No está en el banco', 'Ignorada'];

  @override
  void dispose() {
    _esperaBuscar?.cancel();
    _buscar.dispose();
    ComprobanteService.borrarTemporal(widget.comprobante); // pagado o no, la copia temporal no queda
    super.dispose();
  }

  Future<void> _masMovimientos() async {
    if (_cargandoMov || !_hayMasMov) return;
    _cargandoMov = true;
    final vuelta = _vuelta;
    final vueltaMov = _vueltaMov;
    final r = await AdministracionService.movimientosCuenta(offset: _movimientos.length, buscar: _buscar.text, estado: _filtro);
    if (!mounted || vuelta != _vuelta || vueltaMov != _vueltaMov) return;
    setState(() {
      _cargandoMov = false;
      if (r.isSuccess) {
        _cuentaMov = _mapa(r.data!['cuenta']);
        if (r.data!['resumen'] != null) _resumen = _mapa(r.data!['resumen']);
        _movimientos.addAll(_lista(r.data!['filas']));
        _hayMasMov = r.data!['hayMas'] == true;
        if (r.data!['inicial'] != null) _inicial = _mapa(r.data!['inicial']);
      } else {
        _errorMov = r.error;
        _hayMasMov = false;
      }
    });
  }

  /// La lista vuelve a empezar (después de conciliar, al buscar o al filtrar).
  void _reiniciarMovimientos() {
    if (!mounted) return;
    setState(() {
      _vueltaMov++;
      _movimientos.clear();
      _cargandoMov = false;
      _hayMasMov = true;
      _errorMov = null;
      _inicial = null;
    });
    _masMovimientos();
  }

  Future<void> _abrirMovimiento(Map<String, dynamic> m) =>
      _recargarSiCambio(_abrirPantalla<bool>(context, _MovimientoDetalleScreen(id: (m['movimiento'] as num).toInt())));

  Future<void> _abrirPago(String id) async {
    var cambio = false;
    await _abrirPantalla<void>(context, _PagoDetalleScreen(id: id, onCambio: () => cambio = true));
    await _recargarSiCambio(Future.value(cambio));
  }

  Future<void> _recargarSiCambio(Future<bool?> pantalla) async {
    if (await pantalla == true) _reiniciarMovimientos();
  }

  void _alternarBuscar() {
    final cerrar = _buscando;
    setState(() => _buscando = !_buscando);
    if (cerrar && _buscar.text.trim().isNotEmpty) {
      _buscar.clear();
      _reiniciarMovimientos();
    }
  }

  Future<void> _elegirFiltro() async {
    final elegido = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text('Filtrar por estado', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
          for (final e in ['Todos', ..._estadosMov])
            ListTile(
              title: Text(e),
              trailing: (e == 'Todos' ? _filtro == null : _filtro == e) ? Icon(Icons.check, color: Colors.blue.shade700) : null,
              onTap: () => Navigator.of(context).pop(e),
            ),
        ]),
      ),
    );
    if (elegido == null) return;
    _filtrar(elegido == 'Todos' ? null : elegido);
  }

  void _filtrar(String? estado) {
    if (estado == _filtro) return;
    _filtro = estado;
    _reiniciarMovimientos();
  }

  // Cada línea del banco abre su detalle, donde se concilia (General Manager, 5 nov 2026); los cargos del banco
  // (Impuesto ITF, Comisión del banco) no importan y no se abren.
  VoidCallback? _alTocar(Map<String, dynamic> m) => m['movimiento'] != null
      ? (const {'Impuesto ITF', 'Comisión del banco'}.contains(m['estado']) ? null : () => _abrirMovimiento(m))
      // Un pago de la app que el banco todavía no trae abre su detalle (evidencia, número de operación).
      : ('${m['id'] ?? ''}'.startsWith('PY-') ? () => _abrirPago('${m['id']}') : null);

  List<Widget> _listaMovimientos() {
    final listo = !_cargandoMov && !_hayMasMov && _errorMov == null;
    final filas = [
      ..._movimientos,
      if (listo && _inicial != null) {'tipo': 'Saldo inicial', 'fecha': _inicial!['fecha'], 'saldo': _inicial!['saldo']},
    ];
    // Por día, del más nuevo al más antiguo, como llegan.
    final dias = <String, List<Map<String, dynamic>>>{};
    for (final m in filas) {
      (dias['${m['fecha'] ?? ''}'] ??= []).add(m);
    }
    final buscado = _buscar.text.trim().isNotEmpty || _filtro != null;
    return [
      const SizedBox(height: 16),
      _TarjetaSaldo(cuenta: _cuentaMov, resumen: _resumen, visible: _verSaldo, onVer: () => setState(() => _verSaldo = !_verSaldo)),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 0, 4),
        child: Row(children: [
          const Expanded(child: Text('Movimientos', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          _BotonRedondo(icono: _buscando ? Icons.close : Icons.search, ayuda: _buscando ? 'Cerrar la búsqueda' : 'Buscar', onTap: _alternarBuscar),
          const SizedBox(width: 10),
          _BotonRedondo(icono: Icons.tune, ayuda: 'Filtrar por estado', activo: _filtro != null, onTap: _elegirFiltro),
        ]),
      ),
      if (_buscando)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: _buscar,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Nombre, monto u operación',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onChanged: (_) {
              _esperaBuscar?.cancel();
              _esperaBuscar = Timer(const Duration(milliseconds: 400), _reiniciarMovimientos);
            },
            onSubmitted: (_) {
              _esperaBuscar?.cancel();
              _reiniciarMovimientos();
            },
          ),
        ),
      if (_filtro != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InputChip(label: Text(_filtro!), onDeleted: () => _filtrar(null), deleteButtonTooltipMessage: 'Quitar el filtro'),
          ),
        ),
      for (final d in dias.entries) ...[
        _DiaMovimientos(fecha: d.key),
        _GrupoMovimientos(children: [for (final m in d.value) _LineaMovimiento(movimiento: m, onTap: _alTocar(m))]),
      ],
      if (_errorMov != null)
        Padding(padding: const EdgeInsets.all(16), child: Text(_errorMov!, textAlign: TextAlign.center))
      else if (_cargandoMov || _hayMasMov)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (_movimientos.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _vacio(buscado ? 'Ningún movimiento con esa búsqueda.' : 'Esta cuenta no tiene movimientos todavía.'),
        ),
    ];
  }

  Future<void> _mas(int i) async {
    if (_cargando[i] || !_hayMas[i]) return;
    _cargando[i] = true;
    final vuelta = _vuelta;
    final r = await AdministracionService.finanzasLista(_tipos[i], offset: _filas[i].length);
    if (!mounted || vuelta != _vuelta) return;
    setState(() {
      _cargando[i] = false;
      if (r.isSuccess) {
        _filas[i].addAll(_lista(r.data!['filas']));
        _hayMas[i] = r.data!['hayMas'] == true;
      } else {
        _errores[i] = r.error;
        _hayMas[i] = false;
      }
    });
  }

  static const _coloresEstado = {
    'Urgente': Colors.red,
    'Pendiente': Colors.orange,
    'Pagado': Colors.green,
    'Por confirmar': Colors.orange, // un pago mensual que espera su monto (16 nov 2026)
    'Pagado en parte': Colors.orange, // el mismo color que Pendiente: todavía se debe (General Manager, 3 nov 2026)
    'Aprobado': Colors.green,
    'Rechazado': Colors.grey,
  };
  static bool _esperaFila(Map<String, dynamic> f) => f['estado'] == 'Pendiente' || f['estado'] == 'Urgente' || f['estado'] == 'Por confirmar';
  static _Pildora _estado(Map<String, dynamic> f) => _Pildora('${f['estado'] ?? ''}', _coloresEstado[f['estado']] ?? Colors.grey);
  static String? _diasEsperando(Map<String, dynamic> f) {
    final d = (f['espera'] as num?)?.toInt();
    if (d == null || !_esperaFila(f)) return null;
    return d == 0 ? 'pedido hoy' : (d == 1 ? 'espera 1 día' : 'espera $d días');
  }

  static int _nEvidencias(Map<String, dynamic> f) => (f['evidencias'] as num?)?.toInt() ?? 0;
  static String _textoEvidencias(Map<String, dynamic> f) => _nEvidencias(f) == 1 ? '1 evidencia' : '${_nEvidencias(f)} evidencias';

  /// Tocar una fila abre su detalle (General Manager, 3 nov 2026); debajo, lo que se puede hacer: pagar o aprobar
  /// (sólo si espera), Subir evidencia y Ver evidencia. Al volver, si algo cambió, Finanzas se recarga.
  Future<void> _detalle(String tipo, Map<String, dynamic> f) async {
    UltimoRegistro.finanzas(ApiService.businessId, tipo, f);
    final espera = _esperaFila(f);
    final datos = <(String, String?)>[
      ('Estado', '${f['estado'] ?? ''}${_diasEsperando(f) != null ? ' · ${_diasEsperando(f)}' : ''}'),
      if (tipo == 'purchase') ...[
        ('Agricultor', f['agricultor']?.toString()),
        ('Compra', '${f['id']} · ${_kg(f['kg'])}'),
        if (espera) ('Pidieron pagar', _soles(f['monto'] ?? f['debe'])),
        if (espera) ('Cómo', f['metodo'] == 'advance' ? 'Con el adelanto ${f['adelanto']}' : 'Transferencia'),
        if (espera) ('Pidió', f['por']?.toString()),
        if (espera) ('Nota', f['nota']?.toString()),
        ('Total', _soles(f['total'])),
        ('Pagado', _soles(f['pagado'])),
        if (((f['de_adelantos'] as num?) ?? 0) > 0) ('De adelantos', _soles(f['de_adelantos'])),
        ('Falta pagar', _soles(f['debe'])),
        (espera ? 'Pedido el' : 'Último pago', _fechaCorta(f['fecha'])),
        ('Nº de operación', f['operacion']?.toString()),
      ] else if (tipo == 'expense') ...[
        // Pagado en parte (General Manager, 21 nov 2026): lo que falta, el total y lo ya pagado.
        if (f['en_parte'] == true) ...[
          ('Falta pagar', _soles(f['monto'])),
          ('Total del gasto', _soles(f['total'])),
          ('Ya pagado', _soles(f['pagado'])),
        ] else
          ('Monto', _soles(f['monto'])),
        ('Proveedor', f['proveedor']?.toString()),
        ('Categoría', f['categoria']?.toString()),
        ('Descripción', f['descripcion']?.toString()),
        ('Área', f['area'] == null ? null : '${_areas[f['area']] ?? f['area']}${f['revisar'] == true ? ' (por revisar)' : ''}'),
        ('Fecha', _fechaCorta(f['fecha'])),
        ('Registrado por', f['por']?.toString()),
        ('Pagado el', f['pagado_el'] == null ? null : _fechaCorta(f['pagado_el'])),
        ('Cómo se pagó', f['metodo'] == null ? null : (_metodosPago[f['metodo']] ?? '${f['metodo']}')),
        ('Nº de operación', f['operacion']?.toString()),
        ('Pagado por', f['pagado_por']?.toString()),
        ('Código', '${f['id']}'),
      ] else ...[
        ('Para', f['para']?.toString()),
        ('Monto', _soles(f['monto'])),
        ('Motivo', f['motivo']?.toString()),
        ('Devuelve en', f['devuelve'] == null ? null : (_devuelveEn[f['devuelve']] ?? '${f['devuelve']}')),
        ('Fecha', _fechaCorta(f['fecha'])),
        ('Pidió', f['por']?.toString()),
        ('Adelanto entregado', f['adelanto']?.toString()),
        ('Nº de operación', f['operacion']?.toString()),
        ('Decidido el', f['decidido_el'] == null ? null : _fechaCorta(f['decidido_el'])),
        ('Decidido por', f['decidido_por']?.toString()),
        ('Motivo del rechazo', f['motivo_rechazo']?.toString()),
        ('Código', '${f['id']}'),
      ],
    ];
    // Las compras del mismo proveedor que esperan pago por transferencia (General Manager, 21 nov 2026): se pueden pagar
    // juntas con un solo pago, así una transferencia queda como una sola línea y se concilia con el banco.
    final juntas = tipo == 'purchase' && espera && f['metodo'] != 'advance' && f['agricultor'] != null
        ? [
            for (final c in _filas[0])
              if (_esperaFila(c) && c['metodo'] != 'advance' && c['agricultor'] == f['agricultor']) c
          ]
        : const <Map<String, dynamic>>[];
    // Los gastos del mismo proveedor que esperan pago (General Manager, 21 nov 2026): se pagan juntos con un solo pago.
    final gastosJuntos = tipo == 'expense' && espera && f['mensual'] != true && f['proveedor_id'] != null
        ? [
            for (final g in _filas[1])
              if (_esperaFila(g) && g['mensual'] != true && g['proveedor_id'] == f['proveedor_id']) g
          ]
        : const <Map<String, dynamic>>[];
    final totalGastos = gastosJuntos.fold<num>(0, (a, g) => a + ((g['monto'] as num?) ?? num.tryParse('${g['monto']}') ?? 0));
    num pedido(Map<String, dynamic> c) => (c['monto'] as num?) ?? num.tryParse('${c['monto']}') ?? (c['debe'] as num?) ?? 0;
    final totalJuntas = juntas.fold<num>(0, (a, c) => a + pedido(c));
    // Lo que espera se paga o se decide desde aquí; true si se guardó (entonces el detalle se cierra).
    final acciones = <(IconData, String, Future<bool> Function(BuildContext))>[
      if (juntas.length >= 2)
        (
          Icons.payments_outlined,
          'Pagar las ${juntas.length} compras juntas · ${_soles(totalJuntas)}',
          (ctx) => _pagar(ctx, 'pagoVarias', 'purchase', '${f['id']}',
              fijos: {'compraIds': [for (final c in juntas) '${c['id']}']},
              subtitulo: '${f['agricultor']} · ${[for (final c in juntas) '${c['id']} ${_soles(pedido(c))}'].join(' + ')}')
        ),
      if (espera && tipo == 'purchase')
        f['metodo'] == 'advance'
            ? (Icons.savings_outlined, 'Pagar con el adelanto', (ctx) => _confirmarConAdelanto(ctx, f))
            : (
                Icons.payments_outlined,
                _titulos['pago']!,
                (ctx) => _pagar(ctx, 'pago', 'purchase', '${f['id']}',
                    fijos: {'compraId': f['id']},
                    subtitulo: '${f['agricultor'] ?? f['id']} · pidieron ${_soles(f['monto'] ?? f['debe'])}',
                    iniciales: {if (f['monto'] != null) 'monto': f['monto']})
              ),
      if (gastosJuntos.length >= 2)
        (
          Icons.payments_outlined,
          'Pagar los ${gastosJuntos.length} gastos juntos · ${_soles(totalGastos)}',
          (ctx) => _pagar(ctx, 'pagoGastos', 'expense', '${f['id']}',
              fijos: {'gastos': [for (final g in gastosJuntos) {'id': '${g['id']}'}]},
              subtitulo: '${f['proveedor']} · ${[for (final g in gastosJuntos) '${g['id']} ${_soles(g['monto'])}'].join(' + ')}')
        ),
      if (espera && tipo == 'expense')
        (
          Icons.payments_outlined,
          _titulos['pagoGasto']!,
          (ctx) =>
              // El monto viene lleno con lo que falta pagar (el total si no hay pagos), General Manager 21 nov 2026.
              _pagar(ctx, 'pagoGasto', 'expense', '${f['id']}', fijos: {'gastoId': f['id']}, subtitulo: '${f['categoria']} · ${_soles(f['monto'])}',
                  iniciales: {if (f['monto'] != null) 'monto': f['monto']})
        ),
      // Editar o anular un gasto que espera pago (General Manager, 19 nov 2026); quien lo registró o un dueño.
      if (espera && tipo == 'expense' && f['mensual'] != true && f['en_parte'] != true) ...[
        (
          Icons.edit_outlined,
          'Editar gasto',
          (ctx) => _abrirFormulario(ctx, 'editarGasto',
              fijos: {'gastoId': f['id']},
              iniciales: {
                if (f['categoria'] != null) 'categoria': '${f['categoria']}',
                if (f['monto'] != null) 'monto': f['monto'],
                if ((f['descripcion'] ?? '').toString().isNotEmpty) 'descripcion': '${f['descripcion']}',
                if (DateTime.tryParse('${f['fecha'] ?? ''}') != null) 'fecha': DateTime.parse('${f['fecha']}'),
                if (f['proveedor_id'] != null) 'proveedorId': '${f['proveedor_id']}',
              },
              nombres: {if (f['proveedor_id'] != null && f['proveedor'] != null) 'proveedorId': '${f['proveedor']}'},
              subtitulo: '${f['categoria'] ?? 'Gasto'} · ${f['id']}')
        ),
        (Icons.block_outlined, 'Anular gasto', (ctx) => _anularGasto(ctx, '${f['id']}', '${f['categoria'] ?? 'Gasto'} · ${_soles(f['monto'])}')),
      ],
      // Antes estaba en Pendientes, que se quitó (General Manager, 4 nov 2026).
      if (tipo == 'expense' && f['revisar'] == true) (Icons.help_outline, 'Elegir para qué fue', (ctx) => _elegirParaQue(ctx, f)),
      if (espera && tipo == 'advance_request') ...[
        (
          Icons.check_circle_outline,
          'Aprobar y entregar',
          (ctx) => _pagar(ctx, 'aprobarAdelanto', 'advance_request', '${f['id']}',
              fijos: {'solicitudId': f['id']}, subtitulo: '${f['para'] ?? ''} · ${_soles(f['monto'])}')
        ),
        (
          Icons.cancel_outlined,
          'Rechazar',
          (ctx) => _abrirFormulario(ctx, 'rechazarAdelanto', fijos: {'solicitudId': f['id']}, subtitulo: '${f['para'] ?? ''}')
        ),
      ],
    ];
    var cambio = false;
    await _abrirPantalla<void>(
        context,
        _FinanzaDetalleScreen(
          titulo: switch (tipo) {
            'purchase' => 'Compra · ${f['agricultor'] ?? ''}',
            'expense' => '${f['categoria'] ?? 'Gasto'}',
            _ => 'Adelanto · ${f['para'] ?? ''}',
          },
          datos: datos,
          acciones: acciones,
          tipo: tipo,
          id: '${f['id']}',
          evidencias: _nEvidencias(f),
          entrega: tipo == 'purchase' ? f['entrega']?.toString() : null,
          onCambio: () => cambio = true,
          comprobante: widget.comprobante,
          onComprobanteSubido: () => _pagadoConComprobante = true,
        ));
    // Pagado con el comprobante compartido: listo, se vuelve a donde estaba.
    if (_pagadoConComprobante && mounted) {
      Navigator.of(context).pop();
      return;
    }
    if (cambio && mounted) cargar();
  }

  /// Paga (o aprueba) y, si se guardó, ofrece subir la evidencia del pago en el momento. true si se guardó.
  Future<bool> _pagar(BuildContext ctx, String form, String tipo, String id,
      {required Map<String, dynamic> fijos, required String subtitulo, Map<String, dynamic> iniciales = const {}}) async {
    // A quién y dónde se paga, mientras el formulario se abre (General Manager, 5 nov 2026).
    final destino = AdministracionService.destinoPago(const {'purchase': 'compra', 'expense': 'gasto', 'advance_request': 'adelanto'}[tipo] ?? tipo, id);
    if (!await _abrirFormulario(ctx, form, fijos: fijos, subtitulo: subtitulo, iniciales: iniciales, destino: destino) || !ctx.mounted) {
      return false;
    }
    final compartido = widget.comprobante;
    if (compartido != null) {
      // La evidencia es el comprobante compartido: se sube sin preguntar.
      await _subirComprobanteCompartido(ctx, tipo, id, compartido, pagado: true);
      _pagadoConComprobante = true;
      return true;
    }
    final subir = await showDialog<bool>(
      context: ctx,
      builder: (d) => AlertDialog(
        title: const Text('¿Subir la evidencia?'),
        content: const Text('Una foto del voucher o del recibo, para tenerla con el pago.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Después')),
          ElevatedButton(onPressed: () => Navigator.pop(d, true), child: const Text('Subir evidencia')),
        ],
      ),
    );
    if (subir == true && ctx.mounted) await _subirEvidencia(ctx, tipo, id);
    return true;
  }

  /// Administración dice para qué fue el gasto (la base no pudo saberlo): queda como corrección; el gasto no se cambia.
  Future<bool> _elegirParaQue(BuildContext ctx, Map<String, dynamic> g) async {
    final eleccion = await showModalBottomSheet<String>(
      context: ctx,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text('${g['categoria']} · ${_soles(g['monto'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('¿Para qué fue?')),
          for (final e in _paraQueCombustible.entries.where((e) => e.key != 'otro'))
            ListTile(title: Text(e.value.$1), subtitle: Text(_areas[e.value.$2] ?? e.value.$2), onTap: () => Navigator.pop(s, e.key)),
        ]),
      ),
    );
    if (eleccion == null || !ctx.mounted) return false;
    final p = _paraQueCombustible[eleccion]!;
    final r = await AdministracionService.registrar('corregirArea', {'gastoId': g['id'], 'area': p.$2, 'centro': p.$3, 'motivo': p.$1},
        clave: AdministracionService.nuevaClave('corregirArea'));
    if (!ctx.mounted) return false;
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Área corregida ✓ ${_areas[p.$2]}' : (r.error ?? 'No se guardó'))));
    return r.isSuccess;
  }

  /// Pagar con adelanto no mueve dinero: Finanzas confirma y la base descuenta el adelanto (revisando el saldo otra vez).
  Future<bool> _confirmarConAdelanto(BuildContext ctx, Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (d) => AlertDialog(
        title: const Text('¿Pagar con el adelanto?'),
        content: Text('${c['agricultor'] ?? ''}: ${_soles(c['monto'])} del adelanto ${c['adelanto']}. No sale dinero del banco.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(d, true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok != true || !ctx.mounted) return false;
    final r = await AdministracionService.registrar('pagoConAdelanto', {'solicitudId': c['solicitud']},
        clave: AdministracionService.nuevaClave('pagoConAdelanto'));
    if (!ctx.mounted) return false;
    final res = r.data ?? const {};
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
        content: Text(r.isSuccess
            ? 'Pagado con el adelanto ✓ ${_soles(res['amount'])} · al adelanto le queda ${_soles(res['advance_left'])}'
            : (r.error ?? 'No se guardó'))));
    return r.isSuccess;
  }

  @override
  Widget build(BuildContext context) {
    final conComprobante = widget.comprobante != null;
    return pantalla(conComprobante ? '¿Qué se pagó?' : 'Finanzas',
        botonFlotante: datos?['solo_duenos'] == true || conComprobante ? null : botonReporte(), alFinal: () {
      if (_pestana == 0 && (_pendientes?.length ?? 0) > _mostrados) setState(() => _mostrados += 20);
      if (_pestana == 1) _masMovimientos();
    }, (d) {
      if (d['solo_duenos'] == true) return [_vacio('Finanzas es sólo para los dueños.')];
      final pend = _pendientes ?? const <(int, Map<String, dynamic>)>[];
      return [
        // Sin datos arriba (General Manager, 4 nov 2026): la tarjeta de Procesos ya los muestra.
        if (conComprobante)
          _comprobanteArriba()
        else
          _Acciones(acciones: [
          (Icons.account_balance_wallet, _titulos['retiro']!, () => formulario('retiro')),
          (Icons.receipt_long, _titulos['gasto']!, () => formulario('gasto', fijos: const {'area': 'finance'}, subtitulo: 'Área: Finanzas')),
          // Registrar proveedor (General Manager, 18 nov 2026), por ejemplo la contadora: queda en Finanzas, con su cuenta.
          // Sin Agricultor ni Comprador (General Manager, 18 nov 2026).
          (Icons.person_add_alt_1, _titulos['proveedorFinanzas']!, () => formulario('proveedorFinanzas', subtitulo: 'Proveedor de servicios · Finanzas')),
        ]),
        // Sin números en las pestañas: un número no parece botón (4 nov 2026). Cada lista trae primero lo que espera.
        _Pestanas(
          nombres: const ['Pendientes', 'Movimientos'],
          anchoPorNombre: true,
          elegida: _pestana,
          onElegir: (i) {
            setState(() => _pestana = i);
            if (i == 0 && _pendientes == null) _cargarPendientes();
            if (i == 1 && _movimientos.isEmpty) _masMovimientos();
          },
        ),
        if (_pestana == 1) ..._listaMovimientos(),
        if (_pestana == 0) ...[
          const SizedBox(height: 12),
          for (final x in pend.take(_mostrados))
            if (x.$1 == 0) _filaCompra(x.$2) else if (x.$1 == 1) _filaGasto(x.$2) else _filaAdelanto(x.$2),
          if (_pendientes == null && _errorPend == null)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
          else if (_errorPend != null && pend.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(_errorPend!, textAlign: TextAlign.center))
          else if (pend.isEmpty)
            _vacio('Nada por pagar ni por aprobar, y nada pagado en el último mes.'),
        ],
      ];
    });
  }

  // Sólo las compras con "Solicitar pago" o pagadas el último mes; las demás esperan en Compras.
  Widget _filaCompra(Map<String, dynamic> c) {
    final espera = _esperaFila(c);
    final monto = espera ? (c['monto'] ?? c['debe']) : c['total'];
    return _Ficha(
      inicio: _Insignia(_fechaCorta(c['fecha']), tono: Colors.green),
      titulo: '${c['agricultor'] ?? 'Sin nombre'}',
      detalle: [
        if (_coincide(c, monto)) 'Coincide el monto',
        '${_soles(monto)} · ${c['id']} · ${_kg(c['kg'])}',
        if (espera) c['metodo'] == 'advance' ? 'con el adelanto ${c['adelanto']}' : 'por transferencia',
        if (_diasEsperando(c) != null) _diasEsperando(c)!,
        if (espera && ((c['pagado'] as num?) ?? 0) > 0) 'pagado ${_soles(c['pagado'])}',
        if (!espera && ((c['debe'] as num?) ?? 0) > 0) 'falta ${_soles(c['debe'])}',
        if ((c['nota'] ?? '').toString().isNotEmpty) '${c['nota']}',
        if (_nEvidencias(c) > 0) _textoEvidencias(c),
      ].join(' · '),
      fin: _estado(c),
      onTap: () => _detalle('purchase', c),
    );
  }

  /// Un pago mensual que espera desde su día (16 y 18 nov 2026): con su monto fijo (la contadora) o sin monto todavía
  /// (la luz); tocarlo abre Pagar el mes, con el monto fijo ya puesto o el del recibo.
  Widget _filaMensual(Map<String, dynamic> g) => _Ficha(
        inicio: _Insignia(_fechaCorta(g['fecha']), tono: Colors.orange),
        titulo: '${g['nombre'] ?? 'Pago mensual'} · ${g['proveedor'] ?? ''}',
        detalle: [
          g['monto'] != null ? _soles(g['monto']) : 'Monto por confirmar',
          'Pago mensual · ${g['mes'] ?? ''}',
          // Un sueldo se ve desde el 1 del mes, con el día en que vence (General Manager, 1 dic 2026).
          g['por_vencer'] == true ? 'vence el ${_fechaCorta(g['fecha'])}' : 'desde el ${_fechaCorta(g['fecha'])}',
        ].join(' · '),
        fin: _estado(g),
        onTap: () async {
          if (await _abrirFormulario(context, 'pagoMensual',
                  fijos: {'mensualId': g['id']},
                  iniciales: {if (g['monto'] != null) 'monto': g['monto']},
                  // A quién y a qué cuenta se transfiere (General Manager, 18 nov 2026), como al pagar un gasto.
                  destino: AdministracionService.destinoPago('mensual', '${g['id']}'),
                  subtitulo: '${g['nombre'] ?? ''} · ${g['mes'] ?? ''} · ${g['proveedor'] ?? ''}') &&
              mounted) {
            cargar();
          }
        },
      );

  Widget _filaGasto(Map<String, dynamic> g) {
    if (g['mensual'] == true) return _filaMensual(g);
    final espera = _esperaFila(g);
    return _Ficha(
      inicio: _Insignia(_fechaCorta(g['fecha']), tono: Colors.orange),
      titulo: '${g['categoria'] ?? 'Gasto'}',
      detalle: [
        if (_coincide(g, g['monto'])) 'Coincide el monto',
        _soles(g['monto']),
        if ((g['descripcion'] ?? '').toString().isNotEmpty) '${g['descripcion']}',
        if (g['area'] != null) '${_areas[g['area']] ?? g['area']}${g['revisar'] == true ? ' por revisar' : ''}',
        if (_diasEsperando(g) != null) _diasEsperando(g)!,
        if (!espera && g['pagado_el'] != null) 'pagado el ${_fechaCorta(g['pagado_el'])}',
        if (_nEvidencias(g) > 0) _textoEvidencias(g),
      ].join(' · '),
      fin: _estado(g),
      onTap: () => _detalle('expense', g),
    );
  }

  Widget _filaAdelanto(Map<String, dynamic> a) {
    return _Ficha(
      inicio: _Insignia(_fechaCorta(a['fecha']), tono: Colors.purple),
      titulo: '${a['para'] ?? 'Sin nombre'}',
      detalle: [
        if (_coincide(a, a['monto'])) 'Coincide el monto',
        _soles(a['monto']),
        if ((a['motivo'] ?? '').toString().isNotEmpty) '${a['motivo']}',
        if (a['por'] != null) 'pidió ${a['por']}',
        if (_diasEsperando(a) != null) _diasEsperando(a)!,
        if (a['estado'] == 'Aprobado' && a['adelanto'] != null) '${a['adelanto']}',
        if (_nEvidencias(a) > 0) _textoEvidencias(a),
      ].join(' · '),
      fin: _estado(a),
      onTap: () => _detalle('advance_request', a),
    );
  }
}

/// Detalle de una fila de Finanzas (compra, gasto o adelanto): sólo información y, debajo, lo que se puede hacer:
/// pagar o decidir (si espera), Subir evidencia y Ver evidencia (General Manager, 3 nov 2026).
class _FinanzaDetalleScreen extends StatefulWidget {
  const _FinanzaDetalleScreen({
    required this.titulo,
    required this.datos,
    required this.acciones,
    required this.tipo,
    required this.id,
    required this.evidencias,
    required this.onCambio,
    this.entrega,
    this.comprobante,
    this.onComprobanteSubido,
  });
  final String titulo;
  final List<(String, String?)> datos;
  final List<(IconData, String, Future<bool> Function(BuildContext))> acciones;
  final String tipo;
  final String id;
  final int evidencias;
  final String? entrega; // la compra completa (sólo compras)
  final VoidCallback onCambio;

  /// El comprobante compartido desde WhatsApp: en algo ya pagado, Subir evidencia sube esa imagen, sin la galería
  /// (General Manager, 9 nov 2026: en "¿Qué se pagó?" no se podía subir la imagen elegida a un pago ya hecho).
  final String? comprobante;
  final VoidCallback? onComprobanteSubido;

  @override
  State<_FinanzaDetalleScreen> createState() => _FinanzaDetalleScreenState();
}

class _FinanzaDetalleScreenState extends State<_FinanzaDetalleScreen> {
  late int _n = widget.evidencias;

  Future<void> _accion(Future<bool> Function(BuildContext) hacer) async {
    if (await hacer(context) && mounted) {
      widget.onCambio();
      Navigator.of(context).pop(); // ya no espera: Finanzas se recarga con su nuevo estado
    }
  }

  Future<void> _subir() async {
    final compartido = widget.comprobante;
    if (compartido != null) {
      if (await _subirComprobanteCompartido(context, widget.tipo, widget.id, compartido) && mounted) {
        widget.onCambio();
        widget.onComprobanteSubido?.call();
        Navigator.of(context).pop(); // listo: Finanzas también se cierra y se vuelve a donde estaba
      }
      return;
    }
    if (await _subirEvidencia(context, widget.tipo, widget.id) && mounted) {
      widget.onCambio();
      setState(() => _n++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibles = widget.datos.where((d) => d.$2 != null && d.$2!.isNotEmpty && d.$2 != 'null').toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.titulo)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            for (final d in visibles)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 140, child: Text(d.$1, style: TextStyle(color: Colors.grey.shade700))),
                  Expanded(child: Text(d.$2!, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
          ]),
        ),
        if (widget.entrega != null) ...[
          const SizedBox(height: 12),
          _Ficha(
            inicio: const _InsigniaIcono(Icons.move_to_inbox, tono: Colors.green),
            titulo: 'Ver la compra completa',
            detalle: 'Café, revisión de calidad, lote y pagos',
            onTap: () => _abrirPantalla<void>(context, _CompraDetalleScreen(id: widget.entrega!, esDueno: true, onCambio: widget.onCambio)),
          ),
        ],
        const SizedBox(height: 20),
        // Lo que se puede hacer (botones de verdad, debajo del detalle).
        _Acciones(acciones: [
          for (final a in widget.acciones) (a.$1, a.$2, () => _accion(a.$3)),
          widget.comprobante != null
              ? (Icons.receipt_long_outlined, 'Subir este comprobante', _subir)
              : (Icons.add_a_photo_outlined, 'Subir evidencia', _subir),
        ]),
        // La imagen en el detalle, sin botón Ver evidencia (General Manager, 18 nov 2026).
        if (_n > 0) ...[
          const SizedBox(height: 16),
          _EvidenciaEnDetalle(
            key: ValueKey('evidencia-$_n'),
            tipo: widget.tipo,
            id: widget.id,
            onQuitada: (n) {
              widget.onCambio();
              setState(() => _n = n);
            },
          ),
        ],
      ]),
    );
  }
}

// ─── Finca ───────────────────────────────────────────────────────────────────

class _FincaScreen extends StatefulWidget {
  const _FincaScreen({required this.esDueno});
  final bool esDueno;

  @override
  State<_FincaScreen> createState() => _FincaScreenState();
}

class _FincaScreenState extends _ProcesoState<_FincaScreen> with _ProveedoresDelProceso, _GastosDelArea, _ReporteDelProceso {
  // Rediseñada con el área (General Manager, 4 nov 2026; la propuesta de Finca): sin datos arriba, Registrar gasto,
  // pestañas Gastos | Proveedores y el reporte en PDF. Parcelas, cosechas, labores, lluvia y plagas vendrán con sus
  // formularios; hoy no se muestran pestañas vacías.
  int _pestana = 0; // 0 Gastos, 1 Proveedores, 2 Inversiones (dueños)

  // Inversiones (General Manager, 14 nov 2026): el dinero que ponen los dueños, de 20 en 20, lo más nuevo primero.
  final List<Map<String, dynamic>> _inversiones = [];
  bool _cargandoInversiones = false;
  bool _hayMasInversiones = true;
  bool _inversionesPedidas = false;
  String? _errorInversiones;

  Future<void> _cargarInversiones() async {
    _inversiones.clear();
    _hayMasInversiones = true;
    _errorInversiones = null;
    _inversionesPedidas = true;
    await _masInversiones();
  }

  Future<void> _masInversiones() async {
    if (_cargandoInversiones || !_hayMasInversiones) return;
    setState(() => _cargandoInversiones = true);
    final r = await AdministracionService.inversiones(desde: _inversiones.length);
    if (!mounted) return;
    setState(() {
      _cargandoInversiones = false;
      if (r.isSuccess) {
        _inversiones.addAll(_lista(r.data!['filas']));
        _hayMasInversiones = r.data!['hayMas'] == true;
      } else {
        _errorInversiones = r.error ?? 'No se pudo cargar';
        _hayMasInversiones = false;
      }
    });
  }

  static const _colorInversion = {'Conciliado': Colors.green, 'Falta en el banco': Colors.orange, 'En caja': Colors.teal};

  // Cada inversión es información (no abre nada): una fila simple, con su estado frente al banco a la derecha.
  List<Widget> _listaInversiones() {
    if (_errorInversiones != null && _inversiones.isEmpty) {
      return [Padding(padding: const EdgeInsets.all(16), child: Text(_errorInversiones!, textAlign: TextAlign.center))];
    }
    return [
      const SizedBox(height: 8),
      if (_inversiones.isEmpty && !_cargandoInversiones && _inversionesPedidas) _vacio('Todavía no hay inversiones.'),
      for (final c in _inversiones)
        _Ficha(
          inicio: _Insignia(_fechaCorta(c['fecha']), tono: Colors.indigo),
          titulo: '${c['quien'] ?? ''}',
          detalle: [
            _soles(c['monto']),
            '${c['para'] ?? ''}',
            if ((c['descripcion'] ?? '').toString().isNotEmpty) '${c['descripcion']}',
            '${c['como'] ?? ''}',
            if (c['operacion'] != null) 'Nº de operación ${c['operacion']}',
          ].join(' · '),
          fin: _Pildora('${c['estado'] ?? ''}', _colorInversion[c['estado']] ?? Colors.grey),
        ),
      if (_cargandoInversiones || !_inversionesPedidas) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
    ];
  }

  @override
  String get clave => 'finca';
  @override
  String? get areaProveedores => 'farm';
  @override
  String get areaGastos => 'farm';
  @override
  String get vacioGastos => 'Todavía no hay gastos de la finca.';
  @override
  bool get duenoGastos => widget.esDueno;

  @override
  String get nombreReporte => 'Finca';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) => AdministracionService.reporteFinca(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => FincaPdfService.generarBytes(reporte);

  /// El resumen y, en la pestaña Gastos (la primera), sus gastos desde el comienzo (también después de Registrar gasto).
  @override
  Future<void> cargar() async {
    if (_pestana == 0) cargarGastos();
    if (_pestana == 2) _cargarInversiones();
    await super.cargar();
  }

  @override
  Widget build(BuildContext context) {
    return pantalla('Finca', botonFlotante: botonReporte(), alFinal: () {
      if (_pestana == 0) masGastos();
      if (_pestana == 1) masProveedores();
      if (_pestana == 2) _masInversiones();
    }, (d) {
      return [
        // Sin datos arriba (General Manager, 4 nov 2026): la tarjeta de Procesos ya los muestra.
        _Acciones(acciones: [
          (
            Icons.receipt_long,
            _titulos['gasto']!, // el mismo nombre en cada proceso; el área va fija (General Manager, 3 nov 2026)
            () => formulario('gasto', fijos: const {'area': 'farm'}, subtitulo: 'Área: Finca')
          ),
          // Registrar proveedor (General Manager, 16 nov 2026: "similar to Entel, I need to pay services of luz"): queda en
          // el área Finca y empieza en Proveedor de servicios, con su Nº de servicio; se puede elegir otro tipo.
          (
            Icons.person_add_alt_1,
            _titulos['proveedor']!,
            () => formulario('proveedor', fijos: const {'area': 'farm'}, subtitulo: 'Área: Finca', iniciales: const {'rol': 'service'})
          ),
          // Sólo dueños: el dinero es de los dueños (General Manager, 14 nov 2026).
          if (widget.esDueno) (Icons.savings_outlined, _titulos['inversion']!, () => formulario('inversion')),
        ]),
        _Pestanas(
          nombres: [
            'Gastos',
            'Proveedores',
            if (widget.esDueno) 'Inversiones',
          ],
          anchoPorNombre: true,
          elegida: _pestana,
          onElegir: (i) {
            setState(() => _pestana = i);
            if (i == 0) cargarGastos();
            if (i == 1) abrirProveedores();
            if (i == 2) _cargarInversiones();
          },
        ),
        if (_pestana == 1) ..._listaProveedores() else if (_pestana == 2) ..._listaInversiones() else ...listaGastos(),
      ];
    });
  }
}

/// Botón flotante de reporte en PDF de un proceso (General Manager, 4 nov 2026: Compras, luego Producción): abre
/// Generar reporte (Mensual con fecha de inicio y de fin, o Anual), pide el reporte recién entonces y muestra el PDF
/// para compartir. Cada proceso dice su nombre, cómo pedir su reporte y cómo armar su PDF.
/// Generar reporte con el mismo formulario de Administración (Mensual o Anual, Desde y Hasta; como máximo 12 meses) y
/// el PDF en pantalla, para compartir. Lo usan los procesos y, desde el 5 nov 2026, el detalle de un cliente.
/// [alGenerar] avisa cuándo empieza (true) y termina (false), para mostrar la carga en el botón.
Future<void> generarReportePdf(
  BuildContext context, {
  required String nombre,
  required Future<ApiResponse<Map<String, dynamic>>> Function(DateTime desde, DateTime hasta) pedir,
  required Future<Uint8List> Function(Map<String, dynamic> reporte) armar,
  ValueChanged<bool>? alGenerar,
  List<ReporteOpcion> opciones = const [],
}) async {
  final rango = await _abrirPantalla<(DateTime, DateTime, ReporteOpcion?)>(context, _ReporteComprasForm(opciones: opciones));
  if (rango == null || !context.mounted) return;
  final (desde, hasta, opcion) = rango;
  alGenerar?.call(true);
  try {
    final r = await (opcion?.pedir ?? pedir)(desde, hasta);
    if (!context.mounted) return;
    if (!r.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'No se pudo generar el reporte')));
      return;
    }
    final bytes = await (opcion?.armar ?? armar)(_mapa(r.data!['reporte']));
    if (!context.mounted) return;
    String m(DateTime d) => '${d.year}_${d.month.toString().padLeft(2, '0')}';
    final base = '$nombre${opcion == null ? '' : ' ${opcion.texto}'}'.toLowerCase().replaceAll('ó', 'o').replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final archivo = desde == hasta ? '${base}_${m(desde)}.pdf' : '${base}_${m(desde)}_a_${m(hasta)}.pdf';
    await _abrirPantalla<void>(context,
        _ReportePdfScreen(bytes: bytes, archivo: archivo, titulo: '${opcion?.texto ?? nombre} · ${ComprasPdfService.periodo(desde, hasta)}'));
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo generar el PDF: revisa la señal.')));
    }
  } finally {
    alGenerar?.call(false);
  }
}

mixin _ReporteDelProceso<T extends StatefulWidget> on State<T> {
  String get nombreReporte;
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta);
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte);
  /// Otros reportes que se eligen en el mismo formulario, además del completo (Finanzas: lo que falta conciliar).
  List<ReporteOpcion> get opcionesReporte => const [];
  bool _generando = false;

  Widget botonReporte() => FloatingActionButton(
        tooltip: 'Generar reporte',
        onPressed: _generando ? null : _elegirReporte,
        child: _generando
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            : const Icon(Icons.picture_as_pdf_outlined),
      );

  Future<void> _elegirReporte() => generarReportePdf(context,
      nombre: nombreReporte,
      pedir: pedirReporte,
      armar: armarPdf,
      opciones: opcionesReporte,
      alGenerar: (g) {
        if (mounted) setState(() => _generando = g);
      });
}

/// Pestaña Gastos de un proceso (General Manager, 4 nov 2026: Compras, luego Producción): los gastos de su área con su
/// estado, los últimos 30 (de Mi área, que ya respeta las áreas de la persona); el monto lo dice la base.
mixin _GastosDelArea<T extends StatefulWidget> on State<T> {
  String get areaGastos; // 'sourcing', 'production', 'fulfillment', 'farm'
  String get vacioGastos;
  bool get duenoGastos => false; // los dueños ven y suben la evidencia en el detalle
  // De 20 en 20 desde el servidor al llegar al final, lo más nuevo primero (4 nov 2026); cada gasto abre su detalle.
  final List<Map<String, dynamic>> _gastos = [];
  bool _cargandoGastos = false;
  bool _hayMasGastos = true;
  bool _gastosPedidos = false;
  String? _errorGastos;
  int _vueltaGastos = 0;

  /// Vuelve a empezar la lista (al abrir la pestaña).
  Future<void> cargarGastos() async {
    _vueltaGastos++;
    _gastos.clear();
    _cargandoGastos = false;
    _hayMasGastos = true;
    _errorGastos = null;
    _gastosPedidos = true;
    await masGastos();
  }

  Future<void> masGastos() async {
    if (_cargandoGastos || !_hayMasGastos) return;
    final vuelta = _vueltaGastos;
    setState(() => _cargandoGastos = true);
    final r = await AdministracionService.gastosArea(areaGastos, desde: _gastos.length);
    if (!mounted || vuelta != _vueltaGastos) return;
    setState(() {
      _cargandoGastos = false;
      if (r.isSuccess) {
        _gastos.addAll(_lista(r.data!['gastos']));
        _hayMasGastos = r.data!['hayMas'] == true;
      } else {
        _errorGastos = r.error ?? 'No se pudo cargar';
        _hayMasGastos = false;
      }
    });
  }

  List<Widget> listaGastos() {
    if (_errorGastos != null && _gastos.isEmpty) return [Padding(padding: const EdgeInsets.all(16), child: Text(_errorGastos!, textAlign: TextAlign.center))];
    return [
      const SizedBox(height: 8),
      if (_gastos.isEmpty && !_cargandoGastos && _gastosPedidos) _vacio(vacioGastos),
      for (final g in _gastos)
        _Ficha(
          inicio: _Insignia(_fechaCorta(g['expense_date']), tono: Colors.orange),
          titulo: '${g['category'] ?? 'Gasto'}',
          detalle: [
            _soles(g['amount']),
            if ((g['description'] ?? '').toString().isNotEmpty) '${g['description']}',
          ].join(' · '),
          // La base dice "Pagado" o "Pendiente de pago"; el mismo naranja que lo que espera en Finanzas.
          // A crédito (19 nov 2026): azul hasta que alguien solicita el pago.
          fin: g['status'] == 'Pagado'
              ? const _Pildora('Pagado', Colors.green)
              : g['credito'] == true && g['pago_solicitado'] == null
                  ? const _Pildora('A crédito', Colors.blue)
                  : const _Pildora('Pendiente', Colors.orange),
          // Editado o anulado en su detalle (19 nov 2026): la lista se vuelve a pedir.
          onTap: () async {
            if (await _abrirPantalla<bool>(context, _GastoDetalleScreen(gasto: g, esDueno: duenoGastos)) == true && mounted) cargarGastos();
          },
        ),
      // Sin texto al final de la lista: sólo la carga mientras llega la siguiente página.
      if (_cargandoGastos || !_gastosPedidos) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
    ];
  }
}

/// Detalle de un gasto de un área (4 nov 2026): sus datos y, para los dueños, su evidencia. Sólo Finanzas paga: aquí no
/// hay botón de pagar (General Manager, 3 nov 2026).
class _GastoDetalleScreen extends StatefulWidget {
  const _GastoDetalleScreen({required this.gasto, required this.esDueno});
  final Map<String, dynamic> gasto;
  final bool esDueno;

  @override
  State<_GastoDetalleScreen> createState() => _GastoDetalleScreenState();
}

class _GastoDetalleScreenState extends State<_GastoDetalleScreen> {
  bool _solicitado = false;
  int _fotos = 0; // al subir una, la evidencia se vuelve a leer
  bool _guardando = false;

  /// Solicitar pago de un gasto a crédito (19 nov 2026): desde ahora espera en Finanzas → Pendientes.
  Future<void> _solicitarPago() async {
    setState(() => _guardando = true);
    final r = await AdministracionService.registrar('solicitarPagoGasto', {'gastoId': widget.gasto['id']},
        clave: AdministracionService.nuevaClave('solicitarPagoGasto'));
    if (!mounted) return;
    setState(() {
      _guardando = false;
      if (r.isSuccess) _solicitado = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(r.isSuccess ? 'Pago solicitado ✓ Finanzas lo pagará' : (r.error ?? 'No se guardó'))));
  }

  /// Solicitar pago del resto (21 nov 2026): lo que falta de un gasto pagado en parte espera en su área hasta pedirlo.
  bool _restoPedido = false;
  Future<void> _solicitarResto() async {
    setState(() => _guardando = true);
    final r = await AdministracionService.registrar('solicitarRestoGasto', {'gastoId': widget.gasto['id']},
        clave: AdministracionService.nuevaClave('solicitarRestoGasto'));
    if (!mounted) return;
    setState(() {
      _guardando = false;
      if (r.isSuccess) _restoPedido = true;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Pago del resto solicitado ✓ Finanzas lo pagará' : (r.error ?? 'No se guardó'))));
  }

  /// Editar el gasto (19 nov 2026): el mismo formulario con lo que tiene hoy; al guardar, vuelve a la lista.
  Future<void> _editar() async {
    final g = widget.gasto;
    final fecha = DateTime.tryParse('${g['expense_date'] ?? ''}');
    if (await _abrirFormulario(context, 'editarGasto',
            fijos: {'gastoId': g['id']},
            iniciales: {
              if (g['category'] != null) 'categoria': '${g['category']}',
              if (g['amount'] != null) 'monto': g['amount'],
              if ((g['description'] ?? '').toString().isNotEmpty) 'descripcion': '${g['description']}',
              if (fecha != null) 'fecha': fecha,
              'pago': g['credito'] == true && g['pago_solicitado'] == null && !_solicitado ? 'credito' : 'ahora',
              // Abre con su proveedor (General Manager, 25 nov 2026: "I can't see that name").
              if (g['proveedor_id'] != null) 'proveedorId': '${g['proveedor_id']}',
            },
            nombres: {if (g['proveedor_id'] != null && g['proveedor'] != null) 'proveedorId': '${g['proveedor']}'},
            subtitulo: '${g['category'] ?? 'Gasto'} · ${g['id']}') &&
        mounted) {
      Navigator.of(context).pop(true);
    }
  }

  /// Anular el gasto (19 nov 2026): no se borra; queda anulado, con el motivo, y deja de contar.
  Future<void> _anular() async {
    final motivo = TextEditingController();
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Anular el gasto?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.gasto['category'] ?? 'Gasto'} · ${_soles(widget.gasto['amount'])}. Deja de contar y no se paga. No se borra.'),
          const SizedBox(height: 16),
          TextField(
            controller: motivo,
            decoration: const InputDecoration(labelText: 'Motivo (opcional)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular gasto')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _guardando = true);
    final r = await AdministracionService.registrar('anularGasto', {'gastoId': widget.gasto['id'], if (motivo.text.trim().isNotEmpty) 'motivo': motivo.text.trim()},
        clave: AdministracionService.nuevaClave('anularGasto'));
    if (!mounted) return;
    setState(() => _guardando = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Gasto anulado ✓' : (r.error ?? 'No se guardó'))));
    if (r.isSuccess) Navigator.of(context).pop(true);
  }

  /// Agregar fotos al gasto (19 nov 2026), por ejemplo la factura o la guía del proveedor.
  Future<void> _agregarFoto() async {
    if (await _subirEvidencia(context, 'expense', '${widget.gasto['id']}') && mounted) setState(() => _fotos++);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.gasto;
    final esDueno = widget.esDueno;
    final aCredito = g['credito'] == true && g['pago_solicitado'] == null && !_solicitado;
    final pagado = g['status'] == 'Pagado';
    final restoEspera = !pagado && g['falta'] != null && g['resto_solicitado'] != true && !_restoPedido;
    // El diseño de la General Manager (19 nov 2026, con una imagen): encabezado con el ícono de la categoría y su estado,
    // los datos en una tarjeta blanca con íconos, una nota azul, la acción principal llena y las demás en azul claro, y
    // la Evidencia con un recuadro vacío que invita a agregar la foto.
    Widget dato(IconData icono, String nombre, String? valor, {bool resaltado = false}) => valor == null || valor.isEmpty || valor == 'null'
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              Icon(icono, size: 22, color: Colors.grey.shade600),
              const SizedBox(width: 14),
              SizedBox(width: 120, child: Text(nombre, style: TextStyle(fontSize: 15, color: Colors.grey.shade700))),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: resaltado
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(color: _azulSuave, borderRadius: BorderRadius.circular(20)),
                          child: Text(valor, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        )
                      : Text(valor, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ),
            ]),
          );
    final datos = [
      dato(Icons.payments_outlined, 'Monto', g['amount'] == null ? null : _soles(g['amount']), resaltado: true),
      // Pagado en parte (General Manager, 21 nov 2026).
      dato(Icons.hourglass_bottom_outlined, 'Falta pagar', g['falta'] == null ? null : _soles(g['falta'])),
      dato(Icons.check_circle_outline, 'Ya pagado', g['falta'] == null || g['pagado'] == null ? null : _soles(g['pagado'])),
      dato(Icons.calendar_today_outlined, 'Fecha', g['expense_date'] == null ? null : _fechaLarga(g['expense_date'])),
      // Su proveedor (General Manager, 25 nov 2026: "I can't see that name"; fincas 0105).
      dato(Icons.store_outlined, 'Proveedor', g['proveedor']?.toString()),
      dato(Icons.notes_outlined, 'Descripción', g['description']?.toString()),
      dato(Icons.description_outlined, 'Gasto', g['id']?.toString()),
      dato(Icons.person_outline, 'Registrado por', g['created_by']?.toString()),
      // Con el pago conciliado con el banco, su número de operación (General Manager, 10 nov 2026).
      dato(Icons.tag, 'Nº de operación', g['operacion']?.toString()),
    ].where((w) => w is! SizedBox).toList();
    final acciones = <(IconData, String, VoidCallback, bool)>[
      // Mientras no se paga: Solicitar pago (a crédito), Editar y Anular (General Manager, 19 nov 2026); la base decide quién.
      if (!pagado && aCredito && g['id'] != null) (Icons.request_quote_outlined, 'Solicitar pago', _solicitarPago, true),
      if (!pagado && g['falta'] != null && g['resto_solicitado'] != true && !_restoPedido && g['id'] != null)
        (Icons.request_quote_outlined, 'Solicitar pago del resto', _solicitarResto, true),
      if (esDueno && g['id'] != null) (Icons.add_a_photo_outlined, 'Agregar foto', _agregarFoto, false),
    ];
    return Scaffold(
      // Editar y Anular van en los tres puntos (General Manager, 19 nov 2026); sólo mientras no se paga.
      appBar: AppBar(title: const Text('Gasto'), centerTitle: true, actions: [
        if (!pagado && g['falta'] == null && g['id'] != null)
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz),
            tooltip: 'Más opciones',
            enabled: !_guardando,
            onSelected: (v) => v == 'editar' ? _editar() : _anular(),
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'editar', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Editar gasto'))),
              PopupMenuItem(
                value: 'anular',
                child: ListTile(
                    leading: Icon(Icons.block_outlined, color: Colors.red.shade700),
                    title: Text('Anular gasto', style: TextStyle(color: Colors.red.shade700))),
              ),
            ],
          ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: _azulSuave, borderRadius: BorderRadius.circular(14)),
            child: Icon(_iconoCategoria('${g['category'] ?? ''}'), color: _azul, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text('${g['category'] ?? 'Gasto'}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold))),
          pagado
              ? const _Pildora('Pagado', Colors.green)
              : aCredito
                  ? const _Pildora('A crédito', Colors.blue)
                  : const _Pildora('Pendiente', Colors.orange),
        ]),
        const SizedBox(height: 20),
        // Los datos: información, no botones (una tarjeta blanca, sin flecha).
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 3))],
          ),
          child: Column(children: [
            for (var i = 0; i < datos.length; i++) ...[
              if (i > 0) Divider(height: 1, color: Colors.grey.shade200),
              datos[i],
            ],
          ]),
        ),
        if (!pagado) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: _azulSuave, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.info_outline, color: _azul),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: restoEspera ? 'Pagado en parte: ' : (aCredito ? 'A crédito: ' : 'Pendiente: '),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: _azul)),
                  TextSpan(
                      text: restoEspera
                          ? 'lo que falta queda aquí; Finanzas lo paga cuando se solicite el pago del resto.'
                          : (aCredito ? 'Finanzas lo paga cuando se solicite el pago.' : 'Finanzas lo pagará.')),
                ])),
              ),
            ]),
          ),
        ],
        for (final a in acciones) ...[
          const SizedBox(height: 12),
          _BotonDetalle(icono: a.$1, texto: a.$2, principal: a.$4, onTap: _guardando ? null : a.$3),
        ],
        // La imagen en el detalle, sin botón Ver evidencia (General Manager, 18 nov 2026); los dueños agregan fotos.
        if (esDueno && g['id'] != null) ...[
          const SizedBox(height: 28),
          const Text('Evidencia', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          _EvidenciaEnDetalle(key: ValueKey('gasto-fotos-$_fotos'), tipo: 'expense', id: '${g['id']}', conTitulo: false, onAgregar: _agregarFoto),
        ],
      ]),
    );
  }
}

const _azul = Color(0xFF1A56C9), _azulSuave = Color(0xFFE6EEFB);

/// El ícono de cada categoría de gasto, para el encabezado del detalle.
IconData _iconoCategoria(String c) => switch (c) {
      'Insumos' => Icons.shopping_bag_outlined,
      'Combustible' => Icons.local_gas_station_outlined,
      'Mano de obra' => Icons.engineering_outlined,
      'Transporte' => Icons.local_shipping_outlined,
      'Servicios' => Icons.bolt_outlined,
      'Servicios profesionales' => Icons.work_outline,
      'Mantenimiento' => Icons.build_outlined,
      'Construcción' => Icons.construction_outlined,
      'Empaque' => Icons.inventory_2_outlined,
      'Personal' => Icons.badge_outlined,
      'Finca' => Icons.agriculture_outlined,
      _ => Icons.receipt_long_outlined,
    };

/// Un botón del detalle (diseño de la General Manager, 19 nov 2026): la acción principal azul llena; las demás en azul
/// claro; todas con su ícono y la flecha.
class _BotonDetalle extends StatelessWidget {
  const _BotonDetalle({required this.icono, required this.texto, required this.onTap, this.principal = false});
  final IconData icono;
  final String texto;
  final VoidCallback? onTap;
  final bool principal;

  @override
  Widget build(BuildContext context) {
    final color = principal ? Colors.white : const Color(0xFF1F2328);
    return Material(
      color: principal ? _azul : _azulSuave,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 18, vertical: principal ? 20 : 16),
          child: Row(children: [
            Icon(icono, color: principal ? Colors.white : _azul, size: 26),
            const SizedBox(width: 18),
            Expanded(child: Text(texto, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: color))),
            Icon(Icons.chevron_right, color: principal ? Colors.white : Colors.grey.shade700),
          ]),
        ),
      ),
    );
  }
}

// ─── Compras ─────────────────────────────────────────────────────────────────

class _ComprasScreen extends StatefulWidget {
  const _ComprasScreen({required this.esDueno});
  final bool esDueno;

  @override
  State<_ComprasScreen> createState() => _ComprasScreenState();
}

class _ComprasScreenState extends _ProcesoState<_ComprasScreen> with _ProveedoresDelProceso, _GastosDelArea, _ReporteDelProceso {
  int _pestana = 0; // 0 Compras, 1 Adelantos, 2 Proveedores, 3 Gastos

  // Pestaña Compras: todas las compras, de 20 en 20 desde el servidor al llegar al final; cada una abre su detalle.
  final List<Map<String, dynamic>> _compras = [];
  bool _cargandoCompras = false;
  bool _hayMasCompras = true;
  String? _errorCompras;

  @override
  void initState() {
    super.initState();
    _masCompras();
  }

  Future<void> _masCompras() async {
    if (_cargandoCompras || !_hayMasCompras) return;
    setState(() => _cargandoCompras = true);
    final r = await AdministracionService.compras(offset: _compras.length);
    if (!mounted) return;
    setState(() {
      _cargandoCompras = false;
      if (r.isSuccess) {
        _compras.addAll(_lista(r.data!['compras']));
        _hayMasCompras = r.data!['hayMas'] == true;
      } else {
        _errorCompras = r.error;
        _hayMasCompras = false;
      }
    });
  }

  /// Después de registrar o pagar, la lista vuelve a empezar para mostrar lo nuevo.
  Future<void> _recargarCompras() async {
    setState(() {
      _compras.clear();
      _hayMasCompras = true;
      _errorCompras = null;
    });
    await _masCompras();
  }

  Future<void> _abrirCompra(Map<String, dynamic> c) async {
    var cambio = false;
    await _abrirPantalla<void>(context, _CompraDetalleScreen(id: '${c['id']}', esDueno: widget.esDueno, onCambio: () => cambio = true));
    if (cambio && mounted) {
      cargar();
      _recargarCompras();
    }
  }

  @override
  Future<void> formulario(String form, {Map<String, dynamic> fijos = const {}, String? subtitulo, Map<String, dynamic> iniciales = const {}}) async {
    if (await _abrirFormulario(context, form, fijos: fijos, subtitulo: subtitulo, iniciales: iniciales)) {
      cargar();
      if (form == 'entrega') _recargarCompras();
    }
  }

  static const _colorSituacion = _coloresCompra;

  // Pestaña Adelantos: los pedidos que esperan a Finanzas y los adelantos, de 20 en 20.
  final List<Map<String, dynamic>> _adelantos = [];
  List<Map<String, dynamic>> _porAprobar = [];
  bool _cargandoAdelantos = false;
  bool _hayMasAdelantos = true;
  String? _errorAdelantos;

  Future<void> _masAdelantos() async {
    if (_cargandoAdelantos || !_hayMasAdelantos) return;
    setState(() => _cargandoAdelantos = true);
    final r = await AdministracionService.adelantos(offset: _adelantos.length);
    if (!mounted) return;
    setState(() {
      _cargandoAdelantos = false;
      if (r.isSuccess) {
        if (_adelantos.isEmpty) _porAprobar = _lista(r.data!['porAprobar']);
        _adelantos.addAll(_lista(r.data!['adelantos']));
        _hayMasAdelantos = r.data!['hayMas'] == true;
      } else {
        _errorAdelantos = r.error;
        _hayMasAdelantos = false;
      }
    });
  }

  static const _estadosAdelanto = {'open': 'Abierto', 'partly_used': 'Usado en parte', 'settled': 'Liquidado'};

  List<Widget> _listaAdelantos() => [
        if (_porAprobar.isNotEmpty) ...[
          _encabezado('Esperan a Finanzas', '${_porAprobar.length}'),
          for (final q in _porAprobar)
            _Ficha(
              inicio: _Insignia(_fechaCorta(q['request_date']), tono: Colors.purple),
              titulo: '${q['party'] ?? 'Sin nombre'}',
              detalle: [if ((q['reason'] ?? '').toString().isNotEmpty) '${q['reason']}', 'pidió ${q['created_by'] ?? ''}'].join(' · '),
              fin: _Pildora('${_soles(q['amount'])} · por aprobar', Colors.purple),
            ),
        ],
        _encabezado('Adelantos', ''),
        for (final a in _adelantos)
          _Ficha(
            // Cada adelanto abre su detalle y su evidencia (General Manager, 10 nov 2026).
            onTap: () => _abrirPantalla<void>(context, _AdelantoDetalleScreen(id: '${a['id']}', esDueno: widget.esDueno)),
            inicio: _Insignia(_fechaCorta(a['advance_date']), tono: ((a['open_balance'] as num?) ?? 0) > 0 ? Colors.blue : Colors.green),
            titulo: '${a['nombre'] ?? a['party_id'] ?? 'Sin nombre'}',
            detalle: [
              '${a['id']} · ${_soles(a['amount'])}',
              if (((a['used_in_coffee'] as num?) ?? 0) > 0) 'usado en café ${_soles(a['used_in_coffee'])}',
              if (((a['returned_in_money'] as num?) ?? 0) > 0) 'devuelto ${_soles(a['returned_in_money'])}',
              _estadosAdelanto[a['status']] ?? '${a['status'] ?? ''}',
              if (a['operacion'] != null) 'Nº de operación ${a['operacion']}',
            ].join(' · '),
            fin: ((a['open_balance'] as num?) ?? 0) > 0
                ? _Pildora('queda ${_soles(a['open_balance'])}', Colors.blue)
                : const _Pildora('Liquidado', Colors.green),
          ),
        if (_errorAdelantos != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_errorAdelantos!, textAlign: TextAlign.center))
        else if (_cargandoAdelantos || _hayMasAdelantos)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_adelantos.isEmpty)
          _vacio('Todavía no hay adelantos.'),
      ];

  List<Widget> _listaCompras() => [
        const SizedBox(height: 12),
        for (final c in _compras)
          _Ficha(
            inicio: _Insignia(_fechaCorta(c['fecha']), tono: Colors.green),
            titulo: '${c['agricultor'] ?? 'Sin nombre'}',
            detalle: [
              '${_estadosCafe[c['estado']] ?? c['estado']} · ${_kg(c['kg'])}',
              if (c['precio'] != null) '${_soles(c['precio'])}/kg', // dueños
              if (c['situacion'] == 'Pagado en parte' && c['debe'] != null) 'falta ${_soles(c['debe'])}',
              if (c['producto'] != null) '${c['producto']}',
              if (c['descuento'] == true) 'Con descuento',
            ].join(' · '),
            // El café de la compra en sacos de 69 kg dibujados, pergamino o cereza (General Manager, 6 nov 2026).
            debajo: _SacosCompra(kg: (c['kg'] as num?)?.toDouble() ?? 0),
            // Cada compra lleva su marca de pago a la derecha (General Manager, 3 nov 2026): Sin precio, Por pagar,
            // Pago solicitado, Pagado en parte, Pagado o Rechazado. El precio va en la línea de abajo.
            fin: _Pildora('${c['situacion'] ?? ''}', _colorSituacion[c['situacion']] ?? Colors.grey),
            onTap: () => _abrirCompra(c),
          ),
        if (_errorCompras != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_errorCompras!, textAlign: TextAlign.center))
        else if (_cargandoCompras || _hayMasCompras)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_compras.isEmpty)
          _vacio('Todavía no hay compras.')
      ];

  @override
  String get clave => 'compras';

  @override
  String get areaGastos => 'sourcing';
  @override
  String get vacioGastos => 'Todavía no hay gastos de Compras.';
  @override
  bool get duenoGastos => widget.esDueno;

  @override
  String? get rolProveedores => 'agricultor'; // en Compras, sólo quienes nos venden café
  @override
  String get vacioProveedores => 'Todavía no hay agricultores.';

  @override
  Widget build(BuildContext context) {
    return pantalla('Compras', (d) {
      return [
        // Sin resumen arriba (General Manager, 3 nov 2026): la tarjeta de Procesos ya lo muestra.
        // Todas del mismo tamaño; las de dinero sólo para dueños.
        _Acciones(acciones: [
          (Icons.move_to_inbox, _titulos['entrega']!, () => formulario('entrega')),
          (Icons.handshake, _titulos['adelanto']!, () => formulario('adelanto')),
          (Icons.person_add_alt_1, _titulos['proveedor']!, () => formulario('proveedor')),
          (Icons.receipt_long, _titulos['gasto']!, () => formulario('gasto', fijos: const {'area': 'sourcing'}, subtitulo: 'Área: Compras')),
        ]),
        _Pestanas(
          // Adelantos en lugar de En almacén (General Manager, 3 nov 2026).
          nombres: const ['Compras', 'Adelantos', 'Proveedores', 'Gastos'], // Gastos: General Manager, 4 nov 2026
          elegida: _pestana,
          onElegir: (i) {
            setState(() => _pestana = i);
            if (i == 2) abrirProveedores();
            if (i == 3) cargarGastos();
            if (i == 1 && _adelantos.isEmpty && _hayMasAdelantos) _masAdelantos();
          },
        ),
        if (_pestana == 3)
          ...listaGastos()
        else if (_pestana == 2)
          ..._listaProveedores()
        else if (_pestana == 0)
          ..._listaCompras()
        else
          ..._listaAdelantos(),
      ];
    },
        alFinal: _pestana == 3 ? masGastos : (_pestana == 2 ? masProveedores : (_pestana == 0 ? _masCompras : _masAdelantos)),
        // Reporte en PDF, mensual o anual (General Manager, 4 nov 2026); el contenido lo decidió el área de Compras.
        botonFlotante: botonReporte());
  }

  @override
  String get nombreReporte => 'Compras';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) => AdministracionService.reporteCompras(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => ComprasPdfService.generarBytes(reporte);
}

/// Detalle de un proveedor: quién es, qué vende, sus procesos y lo que le compramos. DNI o RUC, teléfono, cuentas
/// y dinero sólo para dueños (lo decide la base). Sólo información; cada compra reciente abre su detalle.
class _ProveedorDetalleScreen extends StatefulWidget {
  const _ProveedorDetalleScreen({required this.id});
  final String id;

  @override
  State<_ProveedorDetalleScreen> createState() => _ProveedorDetalleScreenState();
}

class _ProveedorDetalleScreenState extends State<_ProveedorDetalleScreen> {
  Map<String, dynamic>? _p;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  // Las compras con su precio, total, lo que falta y su estado, como en el reporte (General Manager, 18 nov 2026: "the
  // easy way to watch the detail of compras and adelantos is like in the report").
  List<Map<String, dynamic>>? _comprasReporte;

  // Por defecto sólo lo activo: compras por pagar y adelantos con saldo (General Manager, 18 nov 2026); el chip muestra
  // también lo cerrado (pagado, liquidado).
  // Un proveedor que no es agricultor ni comprador abre con todo (General Manager, 17 dic 2026: "I can't see all the
  // insumos"): lo que se le compra son gastos, casi siempre ya pagados. El chip manda cuando se toca.
  bool? _cerradasElegido;
  bool get _verCerradas => _cerradasElegido ?? (_p != null && ProveedorPdfService.abreConTodo(_p!));

  static num _suma(List<Map<String, dynamic>> filas, String campo) =>
      filas.fold<num>(0, (s, f) => s + ((f[campo] as num?) ?? num.tryParse('${f[campo]}') ?? 0));

  Future<void> _cargar() async {
    final pedidos = await Future.wait([AdministracionService.proveedor(widget.id), AdministracionService.reporteProveedor(widget.id)]);
    final r = pedidos[0], rep = pedidos[1];
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) _p = _mapa(r.data!['proveedor']);
      // Sin el reporte (sin señal), las últimas compras del detalle.
      final lista = rep.isSuccess ? _lista(_mapa(rep.data!['reporte'])['compras_lista']) : const <Map<String, dynamic>>[];
      _comprasReporte = lista.isEmpty ? null : lista;
    });
  }

  bool _generando = false;

  Future<void> _formulario(String form, {Map<String, dynamic> fijos = const {}, Map<String, dynamic> iniciales = const {}, String? subtitulo}) async {
    if (await _abrirFormulario(context, form, fijos: {'proveedorId': widget.id, ...fijos}, iniciales: iniciales, subtitulo: subtitulo)) _cargar();
  }

  /// Cerrar cuentas: primero dice lo que pasará (lo que se paga con adelantos, lo que se pide a Finanzas y lo que queda en
  /// los adelantos) y, si se confirma, lo hace la base de datos en un solo paso.
  Future<void> _cerrarCuentas(Map<String, dynamic> p) async {
    final r = await AdministracionService.cierreProveedor(widget.id);
    if (!mounted) return;
    if (!r.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'No se pudo revisar: revisa la señal.')));
      return;
    }
    final c = _mapa(r.data!['cierre']);
    num n(String k) => (c[k] as num?) ?? num.tryParse('${c[k]}') ?? 0;
    if (n('compras') == 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(n('ya_solicitadas') > 0
              ? 'No hay nada más que cerrar: ${_soles(n('ya_solicitado'))} ya espera en Finanzas.'
              : 'No hay compras por pagar.')));
      return;
    }
    // Lo que se pide ahora (General Manager, 18 nov 2026: "the farmer just request 10k ... it will keep a saldo"): por
    // defecto todo lo que falta; con menos, el resto queda por pagar y se pide otro día con Cerrar cuentas.
    final maximo = n('solicitar');
    final montoCtl = TextEditingController(text: maximo > 0 ? maximo.toStringAsFixed(maximo % 1 == 0 ? 0 : 2) : '');
    num? leer() => num.tryParse(montoCtl.text.trim().replaceAll(' ', '').replaceAll(',', montoCtl.text.contains('.') ? '' : '.'));
    Widget linea(String nombre, String valor) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            const SizedBox(width: 8),
            Flexible(child: Text(valor, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );
    final monto = await showDialog<num>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, refrescar) {
        final pedido = leer();
        final valido = maximo <= 0 || (pedido != null && pedido > 0 && pedido <= maximo);
        return AlertDialog(
          title: Text('Cerrar cuentas · ${p['nombre'] ?? ''}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              linea('Por pagar', '${_soles(n('debe'))} · ${n('compras')} ${n('compras') == 1 ? 'compra' : 'compras'}'),
              linea('Adelantos abiertos', _soles(n('adelantos'))),
              if (n('con_adelantos') > 0) linea('Se paga con adelantos', _soles(n('con_adelantos'))),
              if (n('queda_adelanto') > 0) linea('Queda en adelantos', '${_soles(n('queda_adelanto'))} (lo devuelve en café o dinero)'),
              if (n('ya_solicitadas') > 0) linea('Ya espera en Finanzas', _soles(n('ya_solicitado'))),
              if (maximo > 0) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: montoCtl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => refrescar(() {}),
                  decoration: InputDecoration(
                    labelText: 'Monto a pedir ahora (S/)',
                    helperText: 'Falta ${_soles(maximo)}: pide todo o solo lo que pide el agricultor',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                if (valido && pedido != null && pedido < maximo) linea('Queda por pagar', _soles(maximo - pedido)),
                if (!valido)
                  Text('Escribe un monto de más de 0 y hasta ${_soles(maximo)}.',
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(onPressed: valido ? () => Navigator.pop(ctx, maximo > 0 ? pedido : 0) : null, child: const Text('Cerrar cuentas')),
          ],
        );
      }),
    );
    // Sin dispose aquí: la animación de cierre del diálogo todavía lo usa; es sólo de este diálogo y se libera solo.
    if (monto == null || !mounted) return;
    final g = await AdministracionService.registrar('cerrarCuentas', {'proveedorId': widget.id, if (monto > 0) 'monto': monto},
        clave: AdministracionService.nuevaClave('cerrarCuentas'));
    if (!mounted) return;
    final res = g.data ?? const {};
    num v(String k) => (res[k] as num?) ?? num.tryParse('${res[k]}') ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(!g.isSuccess
            ? (g.error ?? 'No se guardó')
            : [
                'Cuentas cerradas ✓',
                if (v('con_adelantos') > 0) '${_soles(v('con_adelantos'))} con adelantos',
                if (v('solicitado') > 0) '${_soles(v('solicitado'))} pedido a Finanzas',
                if (v('queda_debiendo') > 0) 'quedan ${_soles(v('queda_debiendo'))} por pagar',
                if (v('queda_adelanto') > 0) 'quedan ${_soles(v('queda_adelanto'))} en adelantos',
              ].join(' · '))));
    if (g.isSuccess) _cargar();
  }

  /// Pago mensual: marcarlo (qué es y el día) o, si ya lo tiene, cambiarlo o quitarlo (deja de aparecer cada mes).
  Future<void> _pagoMensual(Map<String, dynamic> p) async {
    final actual = p['pago_mensual'] == null ? null : _mapa(p['pago_mensual']);
    if (actual == null) {
      await _formulario('servicioMensual', subtitulo: '${p['nombre'] ?? ''}');
      return;
    }
    final eleccion = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Cambiar pago mensual'), onTap: () => Navigator.pop(ctx, 'cambiar')),
          ListTile(
              leading: Icon(Icons.remove_circle_outline, color: Colors.red.shade700),
              title: Text('Quitar pago mensual', style: TextStyle(color: Colors.red.shade700)),
              onTap: () => Navigator.pop(ctx, 'quitar')),
        ]),
      ),
    );
    if (!mounted || eleccion == null) return;
    if (eleccion == 'cambiar') {
      await _formulario('servicioMensual',
          iniciales: {'nombre': '${actual['nombre']}', 'dia': '${actual['dia']}', if (actual['monto'] != null) 'monto': actual['monto']},
          subtitulo: '${p['nombre'] ?? ''}');
      return;
    }
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar pago mensual'),
        content: Text('${actual['nombre']} dejará de aparecer cada mes en Finanzas. Lo ya pagado se queda.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar pago mensual')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    final r = await AdministracionService.registrar('quitarMensual', {'proveedorId': widget.id}, clave: AdministracionService.nuevaClave('quitarMensual'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Pago mensual quitado' : (r.error ?? 'No se pudo quitar'))));
    if (r.isSuccess) _cargar();
  }

  void _editarDatos(Map<String, dynamic> p) => _formulario('editarProveedor',
      iniciales: {
        for (final (k, v) in [
          ('nombre', p['nombre']),
          ('documento', p['documento']),
          ('telefono', p['telefono']),
          ('comunidad', p['comunidad']),
          ('notas', p['notas'])
        ])
          if (v != null) k: '$v',
      },
      subtitulo: '${p['nombre'] ?? ''}');

  /// Una cuenta: editarla (la anterior queda archivada) o quitarla (se archiva, nunca se borra).
  Future<void> _cuenta(Map<String, dynamic> c) async {
    final eleccion = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar cuenta'), onTap: () => Navigator.pop(ctx, 'editar')),
          ListTile(
              leading: Icon(Icons.remove_circle_outline, color: Colors.red.shade700),
              title: Text('Quitar cuenta', style: TextStyle(color: Colors.red.shade700)),
              onTap: () => Navigator.pop(ctx, 'quitar')),
        ]),
      ),
    );
    if (!mounted || eleccion == null) return;
    if (eleccion == 'editar') {
      await _formulario('cuentaProveedor',
          fijos: {'reemplazaId': c['id']},
          iniciales: {
            for (final (k, v) in [('tipo', c['tipo']), ('banco', c['banco']), ('numero', c['numero']), ('titular', c['titular'])])
              if (v != null) k: '$v',
          },
          subtitulo: 'La cuenta anterior queda guardada como archivada');
      return;
    }
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar cuenta'),
        content: Text('${c['numero'] ?? ''} dejará de aparecer. Queda guardada como archivada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar cuenta')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    final r = await AdministracionService.registrar('quitarCuenta', {'cuentaId': c['id']}, clave: AdministracionService.nuevaClave('quitarCuenta'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Cuenta quitada ✓' : (r.error ?? 'No se pudo quitar'))));
    if (r.isSuccess) _cargar();
  }

  /// Generar reporte: el reporte se pide recién ahora (no al abrir el detalle) y se muestra el PDF para compartir.
  Future<void> _generarReporte() async {
    if (_generando) return;
    setState(() => _generando = true);
    final r = await AdministracionService.reporteProveedor(widget.id);
    if (!mounted) return;
    if (!r.isSuccess) {
      setState(() => _generando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.error ?? 'No se pudo generar el reporte')));
      return;
    }
    try {
      final reporte = _mapa(r.data!['reporte']);
      final bytes = await ProveedorPdfService.generarBytes(reporte);
      if (!mounted) return;
      await _abrirPantalla<void>(
          context,
          _ReportePdfScreen(
            bytes: bytes,
            archivo: 'proveedor_${widget.id}.pdf',
            // Después de generarlo, Generar con evidencias (General Manager, 10 nov 2026): sólo dueños, que ven la evidencia.
            conEvidencias: reporte['puede_editar'] == true ? () => _reporteConEvidencias(reporte) : null,
          ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo generar el PDF: revisa la señal.')));
      }
    } finally {
      if (mounted) setState(() => _generando = false);
    }
  }

  /// El mismo reporte y, después, una página por cada adelanto, compra o gasto con evidencia, con todas sus fotos juntas
  /// (de un PDF, cada página como imagen, hasta 10). null si el proveedor todavía no tiene evidencia; un error se
  /// muestra como texto.
  Future<Uint8List?> _reporteConEvidencias(Map<String, dynamic> reporte) async {
    final r = await AdministracionService.evidenciasProveedor(widget.id);
    if (!r.isSuccess) throw r.error ?? 'No se pudo traer la evidencia.';
    final lista = _lista(r.data!['evidencias']);
    if (lista.isEmpty) return null;
    // Agrupadas por registro, todas juntas en la misma página (10 nov 2026), de la más nueva a la más antigua (12 nov 2026).
    final evidencias = <EvidenciaPdf>[];
    for (final grupo in ProveedorPdfService.agruparEvidencias(lista)) {
      final imagenes = <Uint8List>[];
      var faltan = 0;
      for (final e in grupo) {
        final antes = imagenes.length;
        try {
          final res = e['url'] == null ? null : await http.get(Uri.parse('${e['url']}'));
          if (res != null && res.statusCode == 200) {
            if (e['tipo'] == 'application/pdf') {
              var paginas = 0;
              await for (final pagina in Printing.raster(res.bodyBytes, dpi: 110)) {
                imagenes.add(await pagina.toPng());
                if (++paginas >= 10) break; // de un PDF, hasta 10 páginas
              }
            } else {
              imagenes.add(res.bodyBytes);
            }
          }
        } catch (_) {
          // Sin esa evidencia: la página dice cuántas no se pudieron descargar.
        }
        if (imagenes.length == antes) faltan++;
      }
      final notas = grupo.map((e) => '${e['nota'] ?? ''}'.trim()).where((n) => n.isNotEmpty).toSet().join(' · ');
      evidencias.add(EvidenciaPdf(
          que: '${grupo.first['que'] ?? 'Evidencia'}',
          fecha: grupo.first['fecha']?.toString(),
          nota: notas.isEmpty ? null : notas,
          imagenes: imagenes,
          archivos: grupo.length,
          faltan: faltan));
    }
    return ProveedorPdfService.generarBytes(reporte, evidencias: evidencias);
  }

  static const _vende = {'cherry': 'Cereza', 'parchment': 'Pergamino', 'both': 'Cereza y pergamino'};

  Widget _dato(String nombre, String? valor) => valor == null || valor.isEmpty || valor == 'null'
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 130, child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  Widget _panel(String titulo, List<Widget> filas) {
    final visibles = filas.where((w) => w is! SizedBox).toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
        child: Column(children: visibles),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final compras = p == null ? const <String, dynamic>{} : _mapa(p['compras']);
    final dinero = p == null || p['dinero'] == null ? null : _mapa(p['dinero']);
    final adelantos = p == null || p['adelantos'] == null ? null : _mapa(p['adelantos']);
    final cuentas = p == null ? const <Map<String, dynamic>>[] : _lista(p['cuentas']);
    final recientes = p == null ? const <Map<String, dynamic>>[] : _lista(p['recientes']);
    final listaAdelantos = p == null ? const <Map<String, dynamic>>[] : _lista(p['adelantos_lista']);
    // Lo activo, o todo con "Ver también lo cerrado". Sin estado (las últimas compras sin el reporte) cuenta como activo.
    final comprasVer = [
      for (final c in _comprasReporte ?? recientes)
        if (_verCerradas || c['situacion'] == null || ProveedorPdfService.compraActiva(c)) c
    ];
    final adelantosVer = [for (final a in listaAdelantos) if (_verCerradas || ProveedorPdfService.adelantoActivo(a)) a];
    // Sus gastos (insumos, servicios...), sólo para dueños: los manda el servidor con su estado y lo que falta pagar.
    final gastos = p == null ? const <Map<String, dynamic>>[] : _lista(p['gastos_lista']);
    final gastosVer = [for (final g in gastos) if (_verCerradas || ProveedorPdfService.gastoActivo(g)) g];
    final totalGastos = p == null || p['gastos'] == null ? const <String, dynamic>{} : _mapa(p['gastos']);
    final gastosSinCargar = p != null && p.containsKey('gastos_lista') && p['gastos_lista'] == null;
    // Con sólo gastos, el resumen habla sólo de gastos.
    final soloGastos = gastos.isNotEmpty && (_comprasReporte ?? recientes).isEmpty && listaAdelantos.isEmpty;
    final puedeEditar = p != null && p['puede_editar'] == true;
    final procesos = p == null ? const <String>[] : [for (final a in (p['procesos'] as List? ?? const [])) _areas['$a'] ?? '$a'];
    final es = p == null
        ? ''
        : [
            if (p['agricultor'] == true) 'Agricultor',
            if (p['comprador'] == true) 'Comprador',
            // Con Nº de servicio es un proveedor de servicios (Entel, la luz; las cuentas sólo llegan a los dueños).
            if (p['agricultor'] != true && p['comprador'] != true)
              cuentas.any((c) => c['tipo'] == 'service_number') ? 'Proveedor de servicios' : 'Proveedor',
          ].join(' y ');
    return Scaffold(
      appBar: AppBar(title: const Text('Proveedor')),
      // Generar reporte es el botón flotante del PDF, como en los procesos (General Manager, 6 nov 2026).
      floatingActionButton: p == null
          ? null
          : FloatingActionButton(
              tooltip: 'Generar reporte',
              onPressed: _generando ? null : _generarReporte,
              child: _generando
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.picture_as_pdf_outlined),
            ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: p == null
            ? ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                ),
              ])
            // Espacio al final para que el botón flotante no tape la última fila.
            : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 88), children: [
                Row(children: [
                  Expanded(child: Text('${p['nombre'] ?? ''}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                  _Pildora(es, p['agricultor'] == true ? Colors.green : Colors.blue),
                ]),
                Text('${p['id']}${p['tipo'] == 'business' ? ' · Empresa' : ' · Persona'}', style: TextStyle(color: Colors.grey.shade700)),
                // Lo que estaba en "Lo que le compramos", en una línea como la franja del reporte.
                if ((compras['n'] ?? 0) != 0)
                  Text(
                      [
                        '${compras['n']} ${compras['n'] == 1 ? 'compra' : 'compras'}',
                        _kg(compras['kg']),
                        if (compras['ultima'] != null) 'última el ${_fechaCorta(compras['ultima'])}',
                      ].join(' · '),
                      style: TextStyle(color: Colors.grey.shade700)),
                const SizedBox(height: 12),
                if (puedeEditar)
                  _Acciones(acciones: [
                    (Icons.edit_outlined, 'Editar datos', () => _editarDatos(p)),
                    (Icons.add_card_outlined, 'Agregar cuenta', () => _formulario('cuentaProveedor', subtitulo: '${p['nombre'] ?? ''}')),
                    // Cerrar cuentas con un agricultor (General Manager, 18 nov 2026): los adelantos pagan sus compras y lo que
                    // falta se pide a Finanzas.
                    if (p['agricultor'] == true) (Icons.task_alt, 'Cerrar cuentas', () => _cerrarCuentas(p)),
                    // Pago mensual (General Manager, 16 nov 2026): se paga cada mes, el monto llega con el recibo. No para un
                    // agricultor ni un comprador (General Manager, 18 nov 2026: "inside Tito shouldn't exist the option Pago mensual").
                    if (p['agricultor'] != true && p['comprador'] != true)
                      (Icons.event_repeat, p['pago_mensual'] == null ? 'Pago mensual' : 'Cambiar pago mensual', () => _pagoMensual(p)),
                  ]),
                // Primero lo que se mira: sus adelantos y sus últimas compras (General Manager, 18 nov 2026: "the first thing I
                // want to see is adelantos and últimas compras"); cada compra abre el mismo detalle de la compra, con Marcar
                // como pagado desde adelantos para los dueños. Datos va al final.
                // Como el reporte del proveedor (General Manager, 18 nov 2026): COMPRAS y ADELANTOS en tablas y el resumen con
                // LE DEBEMOS. Cada fila abre su detalle; la compra, con Marcar como pagado desde adelantos (dueños).
                if ((_comprasReporte ?? recientes).isNotEmpty || listaAdelantos.isNotEmpty || gastos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: const Text('Ver también lo cerrado'),
                        selected: _verCerradas,
                        onSelected: (v) => setState(() => _cerradasElegido = v),
                      ),
                    ),
                  ),
                if (comprasVer.isEmpty && (_comprasReporte ?? recientes).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Sin compras por pagar.', style: TextStyle(color: Colors.grey.shade700)),
                  ),
                if (comprasVer.isNotEmpty)
                  _TablaReporte(
                    titulo: 'COMPRAS',
                    columnas: puedeEditar
                        // Sin Falta pagar (General Manager, 18 nov 2026): LE DEBEMOS lo dice abajo.
                        ? const [('Fecha', 3, false), ('Kilos', 3, true), ('Total', 3, true), ('Estado', 4, false)]
                        : const [('Fecha', 3, false), ('Café', 3, false), ('Kilos', 3, true), ('Estado', 4, false)],
                    filas: [
                      for (final c in comprasVer)
                        (
                          puedeEditar
                              ? [
                                  _fechaCorta(c['fecha']),
                                  _kg(c['kg']),
                                  c['total'] == null ? '—' : _soles(c['total']),
                                  '${c['situacion'] ?? ''}',
                                ]
                              : [_fechaCorta(c['fecha']), _estadosCafe[c['estado']] ?? '${c['estado'] ?? ''}', _kg(c['kg']), '${c['situacion'] ?? ''}'],
                          () => _abrirPantalla<void>(context, _CompraDetalleScreen(id: '${c['id']}', esDueno: puedeEditar, onCambio: _cargar)),
                        ),
                    ],
                  ),
                if (adelantosVer.isNotEmpty)
                  _TablaReporte(
                    titulo: 'ADELANTOS',
                    // Sin Nº de operación (General Manager, 18 nov 2026): está en el detalle del adelanto.
                    columnas: const [('Fecha', 3, false), ('Monto', 3, true), ('Usado en café', 3, true), ('Saldo', 3, true)],
                    filas: [
                      for (final a in adelantosVer)
                        (
                          [_fechaCorta(a['fecha']), _soles(a['monto']), _soles(a['usado']), _soles(a['saldo'])],
                          () => _abrirPantalla<void>(context, _AdelantoDetalleScreen(id: '${a['id']}', esDueno: puedeEditar)),
                        ),
                    ],
                  ),
                if (gastosSinCargar)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text('No se pudieron cargar sus gastos. Desliza hacia abajo para intentarlo de nuevo.',
                        style: TextStyle(color: Colors.grey.shade700)),
                  ),
                if (gastosVer.isEmpty && gastos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Sin gastos por pagar.', style: TextStyle(color: Colors.grey.shade700)),
                  ),
                if (gastosVer.isNotEmpty)
                  _TablaReporte(
                    titulo: 'GASTOS',
                    columnas: const [('Fecha', 3, false), ('Gasto', 4, false), ('Total', 3, true), ('Estado', 4, false)],
                    filas: [
                      for (final g in gastosVer)
                        (
                          [
                            _fechaCorta(g['expense_date']),
                            ProveedorPdfService.nombreGasto(g),
                            _soles(g['amount']),
                            // Pagado en parte dice cuánto falta.
                            g['situacion'] == 'Pagado en parte' ? 'Falta ${_soles(g['debe'])}' : '${g['situacion'] ?? ''}',
                          ],
                          // El mismo detalle de la pestaña Gastos; si se edita o se anula, se vuelve a pedir todo.
                          () async {
                            if (await _abrirPantalla<bool>(context, _GastoDetalleScreen(gasto: g, esDueno: puedeEditar)) == true && mounted) _cargar();
                          },
                        ),
                    ],
                  ),
                if (soloGastos)
                  _ResumenReporte(
                    lineas: [
                      ('Gastos:', _soles(totalGastos['total'])),
                      ('Ya pagado:', '− ${_soles(totalGastos['pagado'])}'),
                    ],
                    debe: _soles(p['le_debemos']),
                  )
                else if (dinero != null)
                  _ResumenReporte(
                    // Sólo lo pendiente (General Manager, 18 nov 2026: "Comprado pendiente de pago"): el total de las compras
                    // que faltan pagar y lo que ya se les pagó; con "Ver también lo cerrado", todo lo comprado.
                    lineas: !_verCerradas && _comprasReporte != null
                        ? [
                            ('Comprado pendiente de pago:', _soles(_suma(comprasVer, 'total'))),
                            if (_suma(comprasVer, 'total') - _suma(comprasVer, 'debe') > 0)
                              ('Ya pagado de esas compras:', '− ${_soles(_suma(comprasVer, 'total') - _suma(comprasVer, 'debe'))}'),
                            ('Adelantos abiertos:', _soles(adelantos == null ? 0 : (adelantos['saldo'] ?? 0))),
                            if (gastos.isNotEmpty) ('Gastos por pagar:', _soles(totalGastos['debe'])),
                          ]
                        : [
                            ('Comprado:', _soles(dinero['comprado'])),
                            ('Adelantos abiertos:', _soles(adelantos == null ? 0 : (adelantos['saldo'] ?? 0))),
                            if (gastos.isNotEmpty) ('Gastos por pagar:', _soles(totalGastos['debe'])),
                          ],
                    // Con los gastos que faltan pagar; sin ellos (sin señal o servidor anterior), sólo el café.
                    debe: _soles(p['le_debemos'] ?? dinero['debe']),
                  ),
                // Dueños: cada cuenta se toca para editarla o quitarla; sin dueño no llegan cuentas.
                if (puedeEditar) ...[
                  _encabezado('Cuentas para pagarle', ''),
                  for (final c in cuentas)
                    _Ficha(
                      inicio: const _InsigniaIcono(Icons.account_balance_outlined, tono: Colors.blue),
                      titulo: '${c['numero'] ?? ''}',
                      detalle: [
                        _tiposCuenta[c['tipo']] ?? '${c['tipo']}',
                        if (c['banco'] != null) '${c['banco']}',
                        if (c['titular'] != null) '${c['titular']}'
                      ].join(' · '),
                      onTap: () => _cuenta(c),
                    ),
                  if (cuentas.isEmpty) _vacio('Sin cuentas todavía.'),
                ],
                _panel('Datos', [
                  _dato('Vende', _vende[p['vende']] ?? p['vende']?.toString()),
                  _dato('Lo recoge', p['recoge']?.toString()),
                  _dato('Comunidad', p['comunidad']?.toString()),
                  _dato('Procesos', procesos.isEmpty ? null : procesos.join(', ')),
                  _dato('DNI o RUC', p['documento']?.toString()),
                  _dato('Teléfono', p['telefono']?.toString()),
                  _dato('Notas', p['notas']?.toString()),
                  _dato('Pago mensual',
                      p['pago_mensual'] == null
                          ? null
                          : [
                              '${_mapa(p['pago_mensual'])['nombre']} · cada día ${_mapa(p['pago_mensual'])['dia']}',
                              if (_mapa(p['pago_mensual'])['monto'] != null) _soles(_mapa(p['pago_mensual'])['monto']),
                            ].join(' · ')),
                ]),
              ]),
      ),
    );
  }
}

const _cafeReporte = Color(0xFF5C3317), _fondoReporte = Color(0xFFF9F5F1), _bordeReporte = Color(0xFFE8DDD5), _grisReporte = Color(0xFF7A6A5E);

/// Una tabla con el diseño del reporte del proveedor (título café en mayúsculas, cabecera crema, líneas finas). Cada fila
/// abre su detalle: lleva una flecha pequeña al final (General Manager, 18 nov 2026).
class _TablaReporte extends StatelessWidget {
  const _TablaReporte({required this.titulo, required this.columnas, required this.filas});
  final String titulo;
  final List<(String, int, bool)> columnas; // nombre, ancho relativo, a la derecha
  final List<(List<String>, VoidCallback?)> filas;

  Widget _fila(List<String> celdas, {bool cabecera = false, VoidCallback? onTap}) {
    final estilo = TextStyle(
        fontSize: 12.5, fontWeight: cabecera ? FontWeight.w700 : FontWeight.w400, color: cabecera ? _grisReporte : const Color(0xFF1F2328));
    final fila = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: cabecera ? _fondoReporte : null,
        border: const Border(bottom: BorderSide(color: _bordeReporte, width: 0.8)),
      ),
      child: Row(children: [
        for (var i = 0; i < columnas.length; i++) ...[
          if (i > 0) const SizedBox(width: 8), // un monto a la derecha no toca el texto que sigue
          Expanded(
            flex: columnas[i].$2,
            child: Text(i < celdas.length ? celdas[i] : '',
                textAlign: columnas[i].$3 ? TextAlign.right : TextAlign.left, style: estilo, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ],
        SizedBox(width: 18, child: onTap == null ? null : const Icon(Icons.chevron_right, size: 16, color: _grisReporte)),
      ]),
    );
    return onTap == null ? fila : InkWell(onTap: onTap, child: fila);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.only(bottom: 6),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _cafeReporte, width: 1.5))),
            child: Text(titulo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _cafeReporte, letterSpacing: 1.5)),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: _bordeReporte), right: BorderSide(color: _bordeReporte))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _fila([for (final c in columnas) c.$1], cabecera: true),
              for (final f in filas) _fila(f.$1, onTap: f.$2),
            ]),
          ),
        ]),
      );
}

/// El resumen del reporte: Comprado, Adelantos abiertos y LE DEBEMOS en la franja café. Es información, no un botón.
class _ResumenReporte extends StatelessWidget {
  const _ResumenReporte({required this.lineas, required this.debe});
  final List<(String, String)> lineas;
  final String debe;

  Widget _linea(String nombre, String valor) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(children: [
          Expanded(child: Text(nombre, style: const TextStyle(fontSize: 13, color: _grisReporte))),
          Text(valor, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: _bordeReporte), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < lineas.length; i++) ...[
              if (i > 0) const Divider(height: 1, thickness: 0.6, color: _bordeReporte),
              _linea(lineas[i].$1, lineas[i].$2),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: const BoxDecoration(color: _cafeReporte, borderRadius: BorderRadius.vertical(bottom: Radius.circular(7))),
              child: Row(children: [
                const Expanded(
                    child: Text('LE DEBEMOS:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 1))),
                Text(debe, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
              ]),
            ),
          ]),
        ),
      );
}

/// El reporte de un proveedor en PDF, con el botón de compartir (como el PDF del detalle de pedido).
/// Generar reporte (General Manager, 4 nov 2026; reunión con Compras, Finanzas y Tecnología; diseño de la General
/// Manager): Mensual con fecha de inicio y de fin (un mes, o un rango de hasta 12 meses, como la cosecha de mayo a
/// septiembre) o Anual (el año). Lo que se toca parece botón: Mensual | Anual, los dos campos de fecha (con flecha; se
/// abren aquí mismo con el año y los 12 meses) y Generar PDF. El período elegido es información: texto con una línea
/// fina, sin caja de color. Los meses futuros no se eligen; el aviso va justo encima del botón.
/// Un reporte más que se elige en Generar reporte, en lugar del completo: su nombre, una línea que dice qué trae, cómo
/// pedirlo y cómo armar su PDF.
class ReporteOpcion {
  const ReporteOpcion({required this.texto, required this.ayuda, required this.pedir, required this.armar});
  final String texto;
  final String ayuda;
  final Future<ApiResponse<Map<String, dynamic>>> Function(DateTime desde, DateTime hasta) pedir;
  final Future<Uint8List> Function(Map<String, dynamic> reporte) armar;
}

class _ReporteComprasForm extends StatefulWidget {
  const _ReporteComprasForm({this.opciones = const []});

  /// Con opciones (Finanzas), "Qué incluir": Todo o una de ellas, con chips.
  final List<ReporteOpcion> opciones;

  @override
  State<_ReporteComprasForm> createState() => _ReporteComprasFormState();
}

class _ReporteComprasFormState extends State<_ReporteComprasForm> {
  static final _hoy = DateTime(DateTime.now().year, DateTime.now().month);
  bool _anual = false;
  late DateTime _desde = _hoy;
  late DateTime _hasta = _hoy;
  late int _anio = _hoy.year;
  int? _abierto; // 0 fecha de inicio, 1 fecha de fin: se abre uno a la vez
  ReporteOpcion? _opcion; // null: el reporte completo

  int get _meses => (_hasta.year * 12 + _hasta.month) - (_desde.year * 12 + _desde.month) + 1;

  String? get _aviso {
    if (_anual) return null;
    if (_hasta.isBefore(_desde)) return 'La fecha de fin no puede ser antes de la fecha de inicio.';
    if (_meses > 12) return 'Un reporte cubre como máximo 12 meses.';
    return null;
  }

  static String _mesLargo(DateTime m) => '${ComprasPdfService.nombreMes(m.month)} ${m.year}';

  @override
  Widget build(BuildContext context) {
    final aviso = _aviso;
    const etiqueta = TextStyle(fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: FincasColors.textMuted);
    return Scaffold(
      backgroundColor: FincasColors.background,
      appBar: AppBar(
        backgroundColor: FincasColors.background,
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cancelar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('Generar reporte'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Mensual | Anual: dos botones, el elegido relleno y con check.
          Row(children: [
            for (final (anual, texto) in [(false, 'Mensual'), (true, 'Anual')]) ...[
              if (anual) const SizedBox(width: 12),
              Expanded(child: _BotonTipo(texto: texto, elegido: _anual == anual, onTap: () => setState(() => _anual = anual))),
            ],
          ]),
          const SizedBox(height: 10),
          Text(_anual ? 'Genera el reporte de un año completo.' : 'Genera un reporte por rango de meses.',
              style: const TextStyle(color: FincasColors.textSecondary)),
          const SizedBox(height: 16),
          const Divider(height: 1, color: FincasColors.divider),
          const SizedBox(height: 20),
          Text(_anual ? 'Selecciona el año' : 'Selecciona el período', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (_anual)
            _CampoPeriodo(
              etiqueta: 'AÑO',
              valor: '$_anio',
              // El año se cambia con las flechas, aquí mismo; no se pasa del año actual.
              fin: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Año anterior', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _anio--)),
                IconButton(
                    tooltip: 'Año siguiente',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _anio >= _hoy.year ? null : () => setState(() => _anio++)),
              ]),
            )
          else ...[
            _CampoPeriodo(
              etiqueta: 'FECHA DE INICIO',
              valor: _mesLargo(_desde),
              abierto: _abierto == 0,
              onTap: () => setState(() => _abierto = _abierto == 0 ? null : 0),
              panel: _SelectorMes(
                valor: _desde,
                maximo: _hoy,
                onCambio: (m) => setState(() {
                  _desde = m;
                  if (_hasta.isBefore(m)) _hasta = m; // la fecha de fin sigue a la de inicio
                  _abierto = null;
                }),
              ),
            ),
            const SizedBox(height: 12),
            _CampoPeriodo(
              etiqueta: 'FECHA DE FIN',
              valor: _mesLargo(_hasta),
              abierto: _abierto == 1,
              onTap: () => setState(() => _abierto = _abierto == 1 ? null : 1),
              panel: _SelectorMes(
                valor: _hasta,
                maximo: _hoy,
                onCambio: (m) => setState(() {
                  _hasta = m;
                  _abierto = null;
                }),
              ),
            ),
          ],
          if (widget.opciones.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Text('Qué incluir', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            // Chips: tocar uno lo elige (nunca abre otra pantalla).
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in <ReporteOpcion?>[null, ...widget.opciones])
                ChoiceChip(
                  label: Text(o?.texto ?? 'Todo'),
                  selected: _opcion == o,
                  onSelected: (_) => setState(() => _opcion = o),
                ),
            ]),
            const SizedBox(height: 8),
            Text(_opcion?.ayuda ?? 'El reporte completo de Finanzas.', style: const TextStyle(color: FincasColors.textSecondary)),
          ],
          // El período: información, sin caja ni sombra (no se toca).
          const SizedBox(height: 24),
          const Divider(height: 1, color: FincasColors.divider),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(top: 2), child: const Icon(Icons.calendar_month_outlined, color: FincasColors.textMuted)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('PERÍODO DEL REPORTE', style: etiqueta),
                const SizedBox(height: 4),
                Text(_anual ? 'Año $_anio' : ComprasPdfService.periodo(_desde, _hasta),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                if (!_anual && aviso == null) ...[
                  const SizedBox(height: 2),
                  Text(_meses == 1 ? '1 mes seleccionado' : '$_meses meses seleccionados', style: const TextStyle(color: FincasColors.textSecondary)),
                ],
              ]),
            ),
          ]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (aviso != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(aviso, style: const TextStyle(color: FincasColors.error, fontWeight: FontWeight.w600)),
              ),
            FilledButton.icon(
              onPressed: aviso != null
                  ? null
                  : () => Navigator.of(context)
                      .pop(_anual ? (DateTime(_anio, 1), DateTime(_anio, 12), _opcion) : (_desde, _hasta, _opcion)),
              style: FilledButton.styleFrom(
                backgroundColor: FincasColors.actionPrimary,
                foregroundColor: FincasColors.actionPrimaryText,
                disabledBackgroundColor: FincasColors.disabledBg,
                disabledForegroundColor: FincasColors.disabledText,
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Generar PDF'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Uno de los dos botones Mensual | Anual: el elegido relleno con check, el otro con borde.
class _BotonTipo extends StatelessWidget {
  const _BotonTipo({required this.texto, required this.elegido, required this.onTap});
  final String texto;
  final bool elegido;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: elegido ? FincasColors.sand : FincasColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12), side: BorderSide(color: elegido ? FincasColors.sand : FincasColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (elegido) ...[const Icon(Icons.check, size: 20, color: FincasColors.espresso), const SizedBox(width: 8)],
            Text(texto,
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w600, color: elegido ? FincasColors.espresso : FincasColors.textSecondary)),
          ]),
        ),
      ),
    );
  }
}

/// Un campo de fecha que se toca: etiqueta, el mes elegido y una flecha; al tocarlo se abre aquí mismo [panel].
/// Con [fin] (el año del reporte anual) las flechas van dentro y el campo no se abre.
class _CampoPeriodo extends StatelessWidget {
  const _CampoPeriodo({required this.etiqueta, required this.valor, this.abierto = false, this.onTap, this.panel, this.fin});
  final String etiqueta;
  final String valor;
  final bool abierto;
  final VoidCallback? onTap;
  final Widget? panel;
  final Widget? fin;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: FincasColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: FincasColors.borderStrong)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 12, fin == null ? 16 : 4, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(etiqueta,
                      style: const TextStyle(fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: FincasColors.textMuted)),
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.calendar_today_outlined, size: 22, color: FincasColors.textSecondary),
                    const SizedBox(width: 12),
                    // Si un mes largo no cabe (Septiembre 2026 con letra grande), se achica en vez de cortarse.
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ]),
                ]),
              ),
              fin ?? Icon(abierto ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: FincasColors.textSecondary),
            ]),
          ),
        ),
        if (abierto && panel != null) ...[
          const Divider(height: 1, color: FincasColors.divider),
          Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), child: panel!),
        ],
      ]),
    );
  }
}

/// Elegir un mes con un toque: el año con flechas y los 12 meses debajo; los meses después de [maximo] no se eligen.
class _SelectorMes extends StatefulWidget {
  const _SelectorMes({required this.valor, required this.maximo, required this.onCambio});
  final DateTime valor;
  final DateTime maximo;
  final ValueChanged<DateTime> onCambio;

  @override
  State<_SelectorMes> createState() => _SelectorMesState();
}

class _SelectorMesState extends State<_SelectorMes> {
  late int _anio = widget.valor.year;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        IconButton(tooltip: 'Año anterior', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _anio--)),
        Expanded(child: Text('$_anio', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
        IconButton(
            tooltip: 'Año siguiente',
            icon: const Icon(Icons.chevron_right),
            onPressed: _anio >= widget.maximo.year ? null : () => setState(() => _anio++)),
      ]),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (var m = 1; m <= 12; m++)
          ChoiceChip(
            label: SizedBox(width: 34, child: Text(ComprasPdfService.mesCorto(m), textAlign: TextAlign.center)),
            selected: widget.valor.year == _anio && widget.valor.month == m,
            onSelected: DateTime(_anio, m).isAfter(widget.maximo) ? null : (_) => widget.onCambio(DateTime(_anio, m)),
          ),
      ]),
    ]);
  }
}

class _ReportePdfScreen extends StatefulWidget {
  const _ReportePdfScreen({required this.bytes, required this.archivo, this.titulo = 'Reporte del proveedor', this.conEvidencias});
  final Uint8List bytes;
  final String archivo;
  final String titulo;

  /// Si está, debajo del PDF: Generar con evidencias (el mismo reporte con la evidencia al final; null si no hay).
  final Future<Uint8List?> Function()? conEvidencias;

  @override
  State<_ReportePdfScreen> createState() => _ReportePdfScreenState();
}

class _ReportePdfScreenState extends State<_ReportePdfScreen> {
  bool _generando = false;

  Future<void> _generarConEvidencias() async {
    if (_generando) return;
    setState(() => _generando = true);
    final mensajes = ScaffoldMessenger.of(context);
    try {
      final bytes = await widget.conEvidencias!();
      if (!mounted) return;
      if (bytes == null) {
        mensajes.showSnackBar(const SnackBar(content: Text('Este proveedor todavía no tiene evidencia.')));
        return;
      }
      await _abrirPantalla<void>(
          context,
          _ReportePdfScreen(
              bytes: bytes, archivo: widget.archivo.replaceFirst('.pdf', '_evidencias.pdf'), titulo: 'Reporte con evidencias'));
    } catch (e) {
      if (mounted) mensajes.showSnackBar(SnackBar(content: Text(e is String ? e : 'No se pudo generar con evidencias: revisa la señal.')));
    } finally {
      if (mounted) setState(() => _generando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = widget.bytes;
    final archivo = widget.archivo;
    final titulo = widget.titulo;
    return Scaffold(
      bottomNavigationBar: widget.conEvidencias == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _generando ? null : _generarConEvidencias,
                    icon: _generando
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.photo_library_outlined),
                    label: Text(_generando ? 'Generando con evidencias…' : 'Generar con evidencias'),
                  ),
                ),
              ),
            ),
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: Text(titulo),
        actions: [
          IconButton(
            tooltip: 'Compartir',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => Printing.sharePdf(bytes: bytes, filename: archivo),
          ),
        ],
      ),
      body: PdfPreview(
        build: (_) => Future.value(bytes),
        allowSharing: false,
        allowPrinting: false,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
      ),
    );
  }
}

/// Detalle de una compra: sólo información (sin cajas que parezcan botones) y, abajo, lo que se puede hacer:
/// poner el precio si no tiene, o pagarla (dueños) si se debe.
class _CompraDetalleScreen extends StatefulWidget {
  const _CompraDetalleScreen({required this.id, required this.esDueno, required this.onCambio});
  final String id;
  final bool esDueno;
  final VoidCallback onCambio; // se puso precio o se pagó: la lista se recarga al volver

  @override
  State<_CompraDetalleScreen> createState() => _CompraDetalleScreenState();
}

class _CompraDetalleScreenState extends State<_CompraDetalleScreen> {
  Map<String, dynamic>? _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.compra(widget.id);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) _c = _mapa(r.data!['compra']);
    });
  }

  Future<void> _formulario(String form, Map<String, dynamic> fijos, String subtitulo) async {
    if (await _abrirFormulario(context, form, fijos: fijos, subtitulo: subtitulo)) {
      widget.onCambio();
      _cargar();
    }
  }

  /// Una pregunta antes de guardar; true si dijo que sí.
  Future<bool> _confirmar(String titulo, String texto, String si) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(si)),
          ],
        ),
      ) ==
      true;

  Future<void> _guardar(String form, Map<String, dynamic> datos, String Function(Map<String, dynamic>) hecho) async {
    final r = await AdministracionService.registrar(form, datos, clave: AdministracionService.nuevaClave(form));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isSuccess ? hecho(r.data ?? const {}) : (r.error ?? 'No se guardó'))));
    if (r.isSuccess) {
      widget.onCambio();
      _cargar();
    }
  }

  /// Solicitar pago (General Manager, 23 nov 2026; antes "Solicitar pago completo"): abre el formulario con todo lo que
  /// se debe, y se puede cambiar el monto. Por transferencia; Finanzas lo paga.
  Future<void> _solicitarPago(Map<String, dynamic> c) async {
    final debe = num.tryParse('${c['debe'] ?? ''}');
    if (await _abrirFormulario(context, 'solicitarPago',
        fijos: {'compraId': c['compra_id'], 'metodo': 'transfer'},
        iniciales: {if (debe != null && debe > 0) 'monto': debe},
        subtitulo: '${c['agricultor'] ?? ''} · debe ${_soles(c['debe'])}')) {
      widget.onCambio();
      _cargar();
    }
  }

  /// Marcar como pagado desde adelantos (dueños): los adelantos abiertos del mismo agricultor, el más antiguo primero,
  /// hasta lo que se debe. Nunca es automático. No sale dinero del banco.
  Future<void> _pagarDesdeAdelantos(Map<String, dynamic> c, List<Map<String, dynamic>> adelantos) async {
    final lista = adelantos.map((a) => '${a['id']} (queda ${_soles(a['saldo'])})').join(', ');
    if (!await _confirmar('¿Marcar como pagado desde adelantos?',
        '${c['agricultor'] ?? ''} debe ${_soles(c['debe'])}. Se usa: $lista. No sale dinero del banco.', 'Marcar como pagado')) {
      return;
    }
    await _guardar('pagoDesdeAdelantos', {'compraId': c['compra_id']}, (res) {
      final falta = num.tryParse('${res['still_owed'] ?? 0}') ?? 0;
      return 'Pagado desde adelantos ✓ ${_soles(res['from_advances'])}${falta > 0 ? ' · falta ${_soles(falta)}' : ''}';
    });
  }

  Widget _dato(String nombre, String? valor) => valor == null || valor.isEmpty || valor == 'null'
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 140, child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  Widget _panel(String titulo, List<Widget> filas) {
    final visibles = filas.where((w) => w is! SizedBox).toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
        child: Column(children: visibles),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final compra = c == null || c['compra'] == null ? null : _mapa(c['compra']);
    final revision = c == null || c['revision'] == null ? null : _mapa(c['revision']);
    final lote = c == null || c['lote'] == null ? null : _mapa(c['lote']);
    final pagos = c == null ? const <Map<String, dynamic>>[] : _lista(c['pagos']);
    final situacion = '${c?['situacion'] ?? ''}';
    return Scaffold(
      appBar: AppBar(title: const Text('Compra')),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: c == null
            ? ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                ),
              ])
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  Expanded(child: Text('${c['agricultor'] ?? 'Sin nombre'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                  _Pildora(situacion, _coloresCompra[situacion] ?? Colors.grey),
                ]),
                Text('${c['id']} · ${_fechaCorta(c['fecha'])}', style: TextStyle(color: Colors.grey.shade700)),
                _panel('Café', [
                  _dato('Café', _estadosCafe[c['estado']] ?? '${c['estado']}'),
                  _dato('Kilos', _kg(c['kg'])),
                  _dato('Producto vinculado', c['producto']?.toString()),
                  _dato('Lote', lote == null ? null : '${lote['id']} · calidad ${lote['calidad'] == 'pending' ? 'por revisar' : lote['calidad']}'),
                  _dato('Notas', c['notas']?.toString()),
                  _dato('Registrado por', c['registrado_por']?.toString()),
                ]),
                // La revisión al llegar, como la registró Calidad (aquí sólo se muestra; sólo Calidad la registra).
                _panel('Revisión de calidad', [
                  _dato('Decisión',
                      revision == null ? 'Sin revisión todavía' : (_decisiones[revision['decision']] ?? revision['decision']?.toString())),
                  _dato('Humedad', revision?['humedad'] == null ? null : '${revision!['humedad']} %'),
                  _dato('Cereza madura', revision?['maduro'] == null ? null : '${revision!['maduro']} %'),
                  _dato('Factor de rendimiento', revision?['rendimiento']?.toString()),
                  _dato('Defectos', revision?['defectos']?.toString()),
                  _dato('Olor', revision?['olor']?.toString()),
                  _dato('Muestra guardada', revision?['muestra'] == null ? null : (revision!['muestra'] == true ? 'Sí' : 'No')),
                  _dato('Revisado por', revision?['por']?.toString()),
                ]),
                if (compra != null)
                  _panel('Dinero', [
                    _dato('Precio por kilo', compra['precio'] == null ? null : _soles(compra['precio'])),
                    _dato('Total', compra['total'] == null ? null : _soles(compra['total'])),
                    _dato('De adelantos', compra['de_adelantos'] == null ? null : _soles(compra['de_adelantos'])),
                    _dato('Pagado', compra['pagado'] == null ? null : _soles(compra['pagado'])),
                    _dato('Falta pagar', compra['debe'] == null ? null : _soles(compra['debe'])),
                    _dato('Adelanto usado', c['adelanto']?.toString()),
                    _dato('Nº de operación', c['operacion']?.toString()),
                  ]),
                if (pagos.isNotEmpty) _panel('Pagos', [for (final p in pagos) _dato(_fechaCorta(p['fecha']), '${_soles(p['monto'])} · ${p['de']}')]),
                // Dueños: la evidencia del pago se carga recién al tocar (General Manager, 3 nov 2026).
                if (compra != null && c['compra_id'] != null) ...[
                  const SizedBox(height: 12),
                  _Ficha(
                    inicio: const _InsigniaIcono(Icons.photo_library_outlined, tono: Colors.indigo),
                    titulo: 'Evidencia',
                    detalle: 'Vouchers y recibos de esta compra',
                    onTap: () => _abrirPantalla<void>(
                        context, _EvidenciasScreen(tipo: 'purchase', id: '${c['compra_id']}', titulo: '${c['agricultor'] ?? ''} · ${c['id']}')),
                  ),
                ],
                const SizedBox(height: 20),
                // Lo que se puede hacer con esta compra (botones de verdad).
                if (situacion == 'Sin precio')
                  _Acciones(acciones: [
                    (Icons.sell_outlined, 'Poner precio', () => _formulario('precio', {'entregaId': c['id']}, '${c['id']} · ${_kg(c['kg'])}')),
                  ])
                else if (c['solicitado'] != null && (situacion == 'Pago solicitado' || situacion == 'Pagado en parte'))
                  // Ya se pidió: Finanzas lo paga (General Manager, 3 nov 2026). Sólo información, no un botón.
                  Row(children: [
                    Icon(Icons.schedule_send, color: Colors.indigo.shade700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pago solicitado a Finanzas el ${_fechaCorta(_mapa(c['solicitado'])['fecha'])}: '
                        '${_soles(_mapa(c['solicitado'])['monto'])} '
                        '${_mapa(c['solicitado'])['metodo'] == 'advance' ? 'con el adelanto ${_mapa(c['solicitado'])['adelanto']}' : 'por transferencia'}',
                        style: TextStyle(color: Colors.indigo.shade800, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ])
                else if ((situacion == 'Por pagar' || situacion == 'Pagado en parte') && c['compra_id'] != null)
                  // Compras no paga: pide el pago (todo o una parte) y Finanzas lo hace, o (dueños) lo marca pagado desde los
                  // adelantos del agricultor. Nunca es automático (General Manager, 3 nov 2026).
                  _Acciones(acciones: [
                    (Icons.schedule_send, 'Solicitar pago', () => _solicitarPago(c)),
                    if (widget.esDueno && _lista(c['adelantos']).isNotEmpty)
                      (Icons.savings_outlined, 'Marcar como pagado desde adelantos', () => _pagarDesdeAdelantos(c, _lista(c['adelantos']))),
                  ]),
              ]),
      ),
    );
  }
}

/// Detalle de un adelanto (General Manager, 10 nov 2026): quién, cuánto, lo que queda, cómo lo devuelve, las partes
/// entregadas con su número de operación y las compras que lo usaron. Sólo información; los dueños tienen además su
/// evidencia (fotos y documentos PDF).
class _AdelantoDetalleScreen extends StatefulWidget {
  const _AdelantoDetalleScreen({required this.id, required this.esDueno});
  final String id;
  final bool esDueno;

  @override
  State<_AdelantoDetalleScreen> createState() => _AdelantoDetalleScreenState();
}

class _AdelantoDetalleScreenState extends State<_AdelantoDetalleScreen> {
  static const _estados = {'open': 'Abierto', 'partly_used': 'Usado en parte', 'settled': 'Liquidado', 'cancelled': 'Cancelado'};
  static const _colores = {'open': Colors.blue, 'partly_used': Colors.teal, 'settled': Colors.green, 'cancelled': Colors.red};
  Map<String, dynamic>? _a;
  String? _error;
  List<Map<String, dynamic>>? _evidencias; // dueños: se ve aquí mismo, sin otro toque (General Manager, 10 nov 2026)

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final pedidos = await Future.wait([
      AdministracionService.adelanto(widget.id),
      if (widget.esDueno) AdministracionService.evidencias('advance', widget.id),
    ]);
    if (!mounted) return;
    final r = pedidos.first;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) _a = _mapa(r.data!['adelanto']);
      if (pedidos.length > 1 && pedidos[1].isSuccess) _evidencias = _lista(pedidos[1].data!['evidencias']);
    });
  }

  Future<void> _cargarEvidencias() async {
    final r = await AdministracionService.evidencias('advance', widget.id);
    if (mounted && r.isSuccess) setState(() => _evidencias = _lista(r.data!['evidencias']));
  }

  Widget _dato(String nombre, String? valor) => valor == null || valor.isEmpty || valor == 'null'
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 140, child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  Widget _panel(String titulo, List<Widget> filas) {
    final visibles = filas.where((w) => w is! SizedBox).toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
        child: Column(children: visibles),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final partes = a == null ? const <Map<String, dynamic>>[] : _lista(a['partes']);
    final compras = a == null ? const <Map<String, dynamic>>[] : _lista(a['compras']);
    final estado = '${a?['estado'] ?? ''}';
    return Scaffold(
      appBar: AppBar(title: const Text('Adelanto')),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: a == null
            ? ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                ),
              ])
            : ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  Expanded(child: Text('${a['nombre'] ?? 'Sin nombre'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                  _Pildora(_estados[estado] ?? estado, _colores[estado] ?? Colors.grey),
                ]),
                Text('${a['id']} · ${_fechaLarga(a['fecha'])}', style: TextStyle(color: Colors.grey.shade700)),
                _panel('Dinero', [
                  _dato('Monto', _soles(a['monto'])),
                  _dato('Usado en café', ((a['usado'] as num?) ?? 0) > 0 ? _soles(a['usado']) : null),
                  _dato('Devuelto', ((a['devuelto'] as num?) ?? 0) > 0 ? _soles(a['devuelto']) : null),
                  _dato('Queda', a['saldo'] == null ? null : _soles(a['saldo'])),
                  _dato('Nº de operación', a['operacion']?.toString()),
                ]),
                _panel('Acuerdo', [
                  _dato('Devuelve en', a['devuelve'] == null ? null : (_devuelveEn[a['devuelve']] ?? '${a['devuelve']}')),
                  _dato('Café', a['cafe'] == null ? null : (_estadosCafe[a['cafe']] ?? '${a['cafe']}')),
                  _dato('Precio fijo', a['precio'] == null ? null : '${_soles(a['precio'])}/kg'),
                  _dato('Entregar hasta', a['entregar_hasta'] == null ? null : _fechaLarga(a['entregar_hasta'])),
                  _dato('Por medio de', a['via']?.toString()),
                  _dato('Nota', a['nota']?.toString()),
                  _dato('Registrado por', a['por']?.toString()),
                ]),
                if (partes.length > 1 || partes.any((p) => p['operacion'] != null))
                  _panel('Entregado', [
                    for (final p in partes)
                      _dato(_fechaCorta(p['fecha']), '${_soles(p['monto'])}${p['operacion'] != null ? ' · Nº de operación ${p['operacion']}' : ''}'),
                  ]),
                if (compras.isNotEmpty)
                  _panel('Usado en compras', [
                    for (final c in compras)
                      _dato(_fechaCorta(c['fecha']), '${_soles(c['monto'])} · ${c['compra'] ?? ''}${c['kg'] != null ? ' · ${_kg(c['kg'])}' : ''}'),
                  ]),
                // Dueños: la evidencia (fotos y documentos) se ve aquí mismo, sin tocar otro botón (General Manager,
                // 10 nov 2026: "i don't want to first touch the button of evidencia"); debajo, Subir evidencia.
                if (widget.esDueno) ...[
                  if ((_evidencias ?? const []).isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text('Evidencia', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    KeyedSubtree(
                      key: const ValueKey('evidencias-adelanto'),
                      child: _cuadriculaEvidencias(context, _evidencias!, (e) async {
                        if (await _abrirEvidencia(context, e)) _cargarEvidencias();
                      }),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _Acciones(acciones: [
                    (
                      Icons.add_a_photo_outlined,
                      'Subir evidencia',
                      () async {
                        if (await _subirEvidencia(context, 'advance', '${a['id']}')) _cargarEvidencias();
                      }
                    ),
                  ]),
                ],
              ]),
      ),
    );
  }
}

// ─── Evidencia ───────────────────────────────────────────────────────────────

/// Subir evidencia (General Manager, 3 nov 2026): una foto del voucher o del recibo, con la cámara o de la galería, o
/// un documento PDF de Archivos (General Manager, 10 nov 2026: "I need to upload some documents").
/// Sólo dueños (lo decide la base). true si se subió.
Future<bool> _subirEvidencia(BuildContext context, String tipo, String id) async {
  final fuente = await showModalBottomSheet<Object>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('Subir evidencia', style: TextStyle(fontWeight: FontWeight.w600))),
        ListTile(
            leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar foto'), onTap: () => Navigator.pop(ctx, ImageSource.camera)),
        ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Elegir documento (PDF)'),
            onTap: () => Navigator.pop(ctx, 'documento')),
      ]),
    ),
  );
  if (fuente == null || !context.mounted) return false;
  final Uint8List bytes;
  if (fuente is ImageSource) {
    final foto = await ImagePicker().pickImage(source: fuente, maxWidth: 2000, imageQuality: 80); // siempre JPG
    if (foto == null || !context.mounted) return false;
    bytes = await foto.readAsBytes();
  } else {
    // El servidor revisa el contenido: sólo PDF, JPG o PNG, hasta 8 MB.
    final doc = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png']);
    if (doc == null || !context.mounted) return false;
    bytes = await doc.readAsBytes();
  }
  if (!context.mounted) return false;
  final mensajes = ScaffoldMessenger.of(context);
  mensajes.showSnackBar(const SnackBar(content: Text('Subiendo evidencia…'), duration: Duration(seconds: 30)));
  final r = await AdministracionService.subirEvidencia(tipo: tipo, id: id, bytes: bytes);
  mensajes.hideCurrentSnackBar();
  mensajes.showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Evidencia subida ✓' : (r.error ?? 'No se subió'))));
  return r.isSuccess;
}

/// Sube como evidencia el comprobante compartido desde WhatsApp, sin preguntar de dónde (ya se eligió al compartir).
/// [pagado]: se acaba de pagar con él. true si se subió.
Future<bool> _subirComprobanteCompartido(BuildContext context, String tipo, String id, String ruta, {bool pagado = false}) async {
  final mensajes = ScaffoldMessenger.of(context);
  final archivo = File(ruta);
  if (!archivo.existsSync()) {
    mensajes.showSnackBar(const SnackBar(content: Text('No se encontró el comprobante: compártelo otra vez desde WhatsApp.')));
    return false;
  }
  mensajes.showSnackBar(const SnackBar(content: Text('Subiendo el comprobante…'), duration: Duration(seconds: 30)));
  final r = await AdministracionService.subirEvidencia(tipo: tipo, id: id, bytes: archivo.readAsBytesSync());
  mensajes.hideCurrentSnackBar();
  mensajes.showSnackBar(SnackBar(
      content: Text(r.isSuccess
          ? (pagado ? 'Pago y comprobante guardados ✓' : 'Comprobante subido ✓')
          : (pagado ? 'Pago guardado. El comprobante no se subió: súbelo desde el detalle.' : (r.error ?? 'No se subió')))));
  return r.isSuccess;
}

/// La evidencia de una compra, un gasto o un adelanto: fotos en cuadrícula; tocar una la abre en grande.
class _EvidenciasScreen extends StatefulWidget {
  const _EvidenciasScreen({required this.tipo, required this.id, required this.titulo});
  final String tipo;
  final String id;
  final String titulo;

  @override
  State<_EvidenciasScreen> createState() => _EvidenciasScreenState();
}

class _EvidenciasScreenState extends State<_EvidenciasScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.evidencias(widget.tipo, widget.id);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) _items = _lista(r.data!['evidencias']);
    });
  }

  Future<void> _abrir(Map<String, dynamic> e) async {
    if (await _abrirEvidencia(context, e)) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final lista = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Evidencia')),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(widget.titulo, style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          _Acciones(acciones: [
            (
              Icons.add_a_photo_outlined,
              'Subir evidencia',
              () async {
                if (await _subirEvidencia(context, widget.tipo, widget.id)) _cargar();
              }
            ),
          ]),
          const SizedBox(height: 16),
          if (lista == null)
            Padding(
              padding: const EdgeInsets.all(32),
              child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
            )
          else if (lista.isEmpty)
            _vacio('Todavía no hay evidencia.')
          else
            _cuadriculaEvidencias(context, lista, _abrir),
        ]),
      ),
    );
  }
}

/// La evidencia dentro del detalle (General Manager, 18 nov 2026: "avoid the button VER EVIDENCIA ... just put the
/// image"): una foto se ve entera a lo ancho; varias, en cuadrícula. Tocarla la abre en grande (acercar, quitar).
/// Sin evidencia lo dice en gris. Es información: no parece botón.
class _EvidenciaEnDetalle extends StatefulWidget {
  const _EvidenciaEnDetalle({super.key, required this.tipo, required this.id, this.onQuitada, this.conTitulo = true, this.onAgregar});
  final String tipo;
  final String id;

  /// Sin título propio (el detalle pone el suyo) y, sin fotos, un recuadro que invita a agregar una (19 nov 2026).
  final bool conTitulo;
  final VoidCallback? onAgregar;

  /// Se quitó una: cuántas quedan.
  final void Function(int n)? onQuitada;

  @override
  State<_EvidenciaEnDetalle> createState() => _EvidenciaEnDetalleState();
}

class _EvidenciaEnDetalleState extends State<_EvidenciaEnDetalle> {
  List<Map<String, dynamic>>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.evidencias(widget.tipo, widget.id);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : (r.error ?? 'No se pudo cargar la evidencia.');
      if (r.isSuccess) _items = _lista(r.data!['evidencias']);
    });
  }

  Future<void> _abrir(Map<String, dynamic> e) async {
    if (!await _abrirEvidencia(context, e)) return;
    await _cargar();
    widget.onQuitada?.call(_items?.length ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final lista = _items;
    final gris = TextStyle(color: Colors.grey.shade700);
    if (lista == null) {
      return _error != null
          ? Text(_error!, style: gris)
          : const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    if (lista.isEmpty) {
      if (widget.onAgregar == null) return Text('Sin evidencia', style: gris);
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade300)),
        child: Column(children: [
          Icon(Icons.image_outlined, size: 44, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Text('Sin evidencia', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.grey.shade800)),
          const SizedBox(height: 6),
          Text('Agrega una foto del comprobante, factura o nota de compra.', textAlign: TextAlign.center, style: gris),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: widget.onAgregar,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Agregar foto'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _azul,
              side: const BorderSide(color: _azul),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            ),
          ),
        ]),
      );
    }
    final e = lista.first;
    final unaFoto = lista.length == 1 && e['url'] != null && e['tipo'] != 'application/pdf';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.conTitulo) ...[Text('Evidencia', style: gris), const SizedBox(height: 8)],
      if (unaFoto)
        GestureDetector(
          onTap: () => _abrir(e),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Image.network('${e['url']}',
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Container(height: 160, color: Colors.grey.shade200, child: const Center(child: Icon(Icons.broken_image_outlined)))),
            ),
          ),
        )
      else
        _cuadriculaEvidencias(context, lista, _abrir),
    ]);
  }
}

/// Anular un gasto que espera pago (General Manager, 19 nov 2026): con motivo opcional; no se borra. true si se anuló.
Future<bool> _anularGasto(BuildContext context, String id, String titulo) async {
  final motivo = TextEditingController();
  final si = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('¿Anular el gasto?'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$titulo. Deja de contar y no se paga. No se borra.'),
        const SizedBox(height: 16),
        TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (opcional)', border: OutlineInputBorder())),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Anular gasto')),
      ],
    ),
  );
  if (si != true || !context.mounted) return false;
  final r = await AdministracionService.registrar('anularGasto', {'gastoId': id, if (motivo.text.trim().isNotEmpty) 'motivo': motivo.text.trim()},
      clave: AdministracionService.nuevaClave('anularGasto'));
  if (!context.mounted) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Gasto anulado ✓' : (r.error ?? 'No se guardó'))));
  return r.isSuccess;
}

/// Abre una evidencia: un PDF en su app, una foto en grande (donde se puede quitar). true si se quitó.
Future<bool> _abrirEvidencia(BuildContext context, Map<String, dynamic> e) async {
  final url = e['url'] as String?;
  if (url == null) return false;
  if (e['tipo'] == 'application/pdf') {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return false;
  }
  return await _abrirPantalla<bool>(context, _EvidenciaVista(evidencia: e)) == true;
}

/// Las evidencias en cuadrícula de 3, con su fecha; tocar una la abre.
Widget _cuadriculaEvidencias(BuildContext context, List<Map<String, dynamic>> lista, void Function(Map<String, dynamic>) abrir) =>
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [
                for (final e in lista)
                  InkWell(
                    onTap: () => abrir(e),
                    borderRadius: BorderRadius.circular(10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(fit: StackFit.expand, children: [
                        e['tipo'] == 'application/pdf' || e['url'] == null
                            ? Container(
                                color: Colors.grey.shade200, child: Icon(Icons.picture_as_pdf_outlined, size: 36, color: Colors.grey.shade700))
                            : Image.network('${e['url']}',
                                fit: BoxFit.cover,
                                cacheWidth: _anchoMiniatura(context, 3),
                                errorBuilder: (_, __, ___) => Container(color: Colors.grey.shade200, child: const Icon(Icons.broken_image_outlined))),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: Colors.black54,
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child:
                                Text(_fechaCorta(e['fecha']), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12)),
                          ),
                        ),
                      ]),
                    ),
                  ),
              ],
            );

/// Una evidencia en grande (se puede acercar con los dedos) y Quitar evidencia (se archiva, nunca se borra).
class _EvidenciaVista extends StatelessWidget {
  const _EvidenciaVista({required this.evidencia});
  final Map<String, dynamic> evidencia;

  Future<void> _quitar(BuildContext context) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar evidencia'),
        content: const Text('Dejará de aparecer. Queda guardada como archivada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar evidencia')),
        ],
      ),
    );
    if (si != true || !context.mounted) return;
    final r = await AdministracionService.registrar('quitarEvidencia', {'evidenciaId': evidencia['id']},
        clave: AdministracionService.nuevaClave('quitarEvidencia'));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isSuccess ? 'Evidencia quitada ✓' : (r.error ?? 'No se pudo quitar'))));
    if (r.isSuccess) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text([_fechaCorta(evidencia['fecha']), if (evidencia['por'] != null) '${evidencia['por']}'].join(' · '),
            style: const TextStyle(fontSize: 15)),
        actions: [IconButton(tooltip: 'Quitar evidencia', icon: const Icon(Icons.delete_outline), onPressed: () => _quitar(context))],
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.network('${evidencia['url']}',
              errorBuilder: (_, __, ___) => const Text('No se pudo abrir. Vuelve a entrar.', style: TextStyle(color: Colors.white))),
        ),
      ),
    );
  }
}

// ─── Comercialización ───────────────────────────────────────────────────────

/// Los 4 datos de ventas arriba y, debajo, el reporte de ventas de siempre (antes en Resumen).
class _ComercialScreen extends StatefulWidget {
  const _ComercialScreen({this.esDueno = false});
  final bool esDueno;

  @override
  State<_ComercialScreen> createState() => _ComercialScreenState();
}

/// Comercialización como los demás procesos (General Manager, 4 nov 2026; lo propuso el área Comercial y la General
/// Manager lo ajustó el mismo día): sin datos arriba, Registrar gasto, pestañas Clientes | Proveedores | Gastos |
/// Últimos pagos (de 20 en 20) y el reporte en PDF. Sin pestañas Pedidos ni Productos, ni Registrar pedido. Sin "Por
/// cobrar": el estado de pago de los pedidos todavía no cuadra.
class _ComercialScreenState extends _ProcesoState<_ComercialScreen> with _ProveedoresDelProceso, _GastosDelArea, _ReporteDelProceso {
  // Primero Clientes, luego Gastos y al final Últimos pagos (General Manager, 4 nov 2026); Proveedores después de
  // Clientes, como en los demás procesos (General Manager, 6 nov 2026).
  // Por identificar en lugar de Vendedores (General Manager, 15 dic 2026): el dinero que entró al banco sin conciliar,
  // porque algunos clientes transfieren y no avisan. Es dinero del banco: sólo dueños, los demás empiezan en
  // Proveedores. Los vendedores están en el botón Ver vendedores.
  late int _pestana = widget.esDueno ? 0 : 1; // 0 Por identificar, 1 Proveedores, 2 Gastos, 3 Últimos pagos

  /// La lista de cada pestaña que viene de a 20: Últimos pagos (0) y Por identificar (1); las demás tienen la suya.
  static int? _listaDe(int pestana) => switch (pestana) { 0 => 1, 3 => 0, _ => null };

  @override
  String get clave => 'comercial';
  @override
  String? get areaProveedores => 'commercial';
  @override
  String get vacioProveedores => 'Todavía no hay proveedores de Comercialización.';
  @override
  String get areaGastos => 'commercial';
  @override
  String get vacioGastos => 'Todavía no hay gastos de Comercialización.';
  @override
  bool get duenoGastos => widget.esDueno;

  @override
  String get nombreReporte => 'Comercialización';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) => AdministracionService.reporteComercial(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => ComercialPdfService.generarBytes(reporte);

  // Últimos pagos y Por identificar: de 20 en 20 desde el servidor, al llegar al final.
  final _filas = [<Map<String, dynamic>>[], <Map<String, dynamic>>[]];
  final _cargandoFilas = [false, false];
  final _hayMasFilas = [true, true];
  final _erroresFilas = <String?>[null, null];
  int _vuelta = 0;

  @override
  Future<void> cargar() async {
    _vuelta++;
    for (var i = 0; i < 2; i++) {
      _filas[i].clear();
      _cargandoFilas[i] = false;
      _hayMasFilas[i] = true;
      _erroresFilas[i] = null;
    }
    final l = _listaDe(_pestana);
    if (_pestana == 1) recargarProveedores();
    if (_pestana == 2) cargarGastos();
    await Future.wait([super.cargar(), if (l != null) _mas(l)]);
  }

  Future<void> _mas(int i) async {
    if (_cargandoFilas[i] || !_hayMasFilas[i]) return;
    final vuelta = _vuelta;
    setState(() => _cargandoFilas[i] = true);
    final r = i == 1
        ? await AdministracionService.porIdentificar(desde: _filas[1].length)
        : await AdministracionService.pagosComercial(desde: _filas[0].length);
    if (!mounted || vuelta != _vuelta) return;
    setState(() {
      _cargandoFilas[i] = false;
      if (r.isSuccess) {
        _filas[i].addAll(_lista(r.data![i == 1 ? 'filas' : 'pagos']));
        _hayMasFilas[i] = r.data![i == 1 ? 'hayMas' : 'hay_mas'] == true;
      } else {
        _erroresFilas[i] = r.error ?? 'No se pudo cargar.';
        _hayMasFilas[i] = false;
      }
    });
  }

  /// Un pago registrado en un pedido: cuándo, el cliente, el pedido y el monto (dueños); si tiene comprobante
  /// verificado. Abre el pedido completo, el mismo detalle que la pestaña Pedidos.
  Widget _filaPago(Map<String, dynamic> p) {
    final verificado = p['verificado'] == true;
    final comprobantes = (p['comprobantes'] as num?)?.toInt() ?? 0;
    final pedido = p['pedido'] is Map ? Map<String, dynamic>.from(p['pedido'] as Map) : null;
    return _Ficha(
      inicio: _Insignia(_fechaCorta(p['fecha']), tono: Colors.green),
      titulo: '${p['cliente'] ?? 'Sin nombre'}',
      detalle: ['Pedido ${p['numero'] ?? ''}', if (p['monto'] != null) _soles(p['monto'])].join(' · '),
      fin: verificado
          ? const _Pildora('Verificado', Colors.green)
          : comprobantes > 0
              ? const _Pildora('Por verificar', Colors.orange)
              : const _Pildora('Sin comprobante', Colors.grey),
      onTap: pedido == null
          ? null
          : () => showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => DetallePedidoSheet(pedido: pedido, onActualizado: cargar),
              ),
    );
  }

  /// Un ingreso del banco que nadie concilió: cuándo, el texto del banco, cuántos días espera y el monto. Abre el mismo
  /// detalle que Movimientos (los pedidos que pueden ser y Conciliar); conciliado, sale de la lista.
  Widget _filaIngreso(Map<String, dynamic> f) {
    final dias = (f['dias'] as num?)?.toInt() ?? 0;
    return _Ficha(
      inicio: _Insignia(_fechaCorta(f['fecha']), tono: Colors.green),
      titulo: '${f['banco'] ?? ''}',
      detalle: [
        dias == 0 ? 'Hoy' : 'Hace $dias ${dias == 1 ? 'día' : 'días'}',
        if (f['operacion'] != null) 'operación ${f['operacion']}',
        if (f['cuenta'] != null) '${f['cuenta']}',
      ].join(' · '),
      fin: Text('+ ${_solesBanco(f['monto'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.green.shade800)),
      onTap: () async {
        final ok = await _abrirPantalla<bool>(context, _MovimientoDetalleScreen(id: (f['movimiento'] as num).toInt()));
        if (ok == true && mounted) cargar();
      },
    );
  }

  List<Widget> _listaComercial(int i) {
    final filas = _filas[i];
    return [
      const SizedBox(height: 8),
      if (filas.isEmpty && !_cargandoFilas[i])
        _vacio(_erroresFilas[i] ?? (i == 1 ? 'Todo el dinero que entró está identificado.' : 'Todavía no hay pagos registrados.')),
      for (final f in filas) i == 1 ? _filaIngreso(f) : _filaPago(f),
      if (_cargandoFilas[i]) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return pantalla('Comercialización', botonFlotante: botonReporte(), alFinal: () {
      final l = _listaDe(_pestana);
      if (l != null) _mas(l);
      if (_pestana == 1) masProveedores();
      if (_pestana == 2) masGastos();
    }, (d) {
      return [
        // Sin datos arriba (General Manager, 4 nov 2026): la tarjeta de Procesos ya los muestra.
        _Acciones(acciones: [
          (
            Icons.receipt_long,
            _titulos['gasto']!, // el mismo nombre en cada proceso; el área va fija (General Manager, 3 nov 2026)
            () => formulario('gasto', fijos: const {'area': 'commercial'}, subtitulo: 'Área: Comercial')
          ),
          // Registrar proveedor (General Manager, 6 nov 2026): el proveedor queda en Comercialización (su pestaña
          // Proveedores); el área va fija y "Proveedor de insumos" ya viene elegido.
          (
            Icons.person_add_alt_1,
            _titulos['proveedor']!,
            () => formulario('proveedor', fijos: const {'area': 'commercial'}, subtitulo: 'Área: Comercial', iniciales: const {'rol': 'supplier'})
          ),
          // Los vendedores, sus comisiones y Registrar vendedor (antes la primera pestaña, hasta el 15 dic 2026).
          (Icons.storefront_outlined, 'Ver vendedores', () => _abrirPantalla<void>(context, _VendedoresScreen(esDueno: widget.esDueno))),
        ]),
        _Pestanas(
          nombres: [if (widget.esDueno) 'Por identificar', 'Proveedores', 'Gastos', 'Últimos pagos'],
          anchoPorNombre: true,
          elegida: _pestana - (widget.esDueno ? 0 : 1),
          onElegir: (n) {
            final i = n + (widget.esDueno ? 0 : 1);
            setState(() => _pestana = i);
            final l = _listaDe(i);
            if (l != null && _filas[l].isEmpty) _mas(l);
            if (i == 1) abrirProveedores();
            if (i == 2) cargarGastos();
          },
        ),
        if (_pestana == 1)
          ..._listaProveedores()
        else if (_pestana == 2)
          ...listaGastos()
        else
          ..._listaComercial(_listaDe(_pestana)!),
      ];
    });
  }
}

/// Comercialización → Ver vendedores (antes la primera pestaña; General Manager, 15 dic 2026): el equipo que vende, con
/// su %, sus clientes y su comisión del mes; los dueños además registran vendedores y abren cada uno.
class _VendedoresScreen extends StatefulWidget {
  const _VendedoresScreen({required this.esDueno});
  final bool esDueno;

  @override
  State<_VendedoresScreen> createState() => _VendedoresScreenState();
}

class _VendedoresScreenState extends State<_VendedoresScreen> {
  // Vendedores: el equipo con quién vende, su %, sus clientes y su comisión del mes (dueños y Comercial).
  List<Map<String, dynamic>> _equipo = const [];
  bool _puedeEditarVendedores = false;
  bool _cargandoVendedores = false;
  bool _vendedoresPedidos = false;
  String? _errorVendedores;

  Future<void> _cargarVendedores() async {
    setState(() {
      _cargandoVendedores = true;
      _vendedoresPedidos = true;
    });
    final r = await AdministracionService.vendedores();
    if (!mounted) return;
    setState(() {
      _cargandoVendedores = false;
      _errorVendedores = r.isSuccess ? null : (r.error ?? 'No se pudo cargar.');
      if (r.isSuccess) {
        _equipo = _lista(r.data!['equipo']);
        _puedeEditarVendedores = r.data!['puede_editar'] == true;
      }
    });
  }

  /// Registrar vendedor (dueños, 17 nov 2026): primero Crear enlace de invitación, para quien todavía no tiene cuenta
  /// (General Manager, 17 nov 2026: "the seller not necessary should have an account"); luego alguien del equipo que
  /// todavía no vende. Con el enlace, la persona crea su cuenta o ingresa y queda como vendedor con el %.
  Future<void> _registrarVendedor() async {
    if (!_vendedoresPedidos || _equipo.isEmpty) await _cargarVendedores();
    if (!mounted) return;
    final libres = _equipo.where((p) => p['vendedor'] != true).toList();
    final elegido = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('¿Quién va a vender?', style: TextStyle(fontWeight: FontWeight.w600))),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Crear enlace de invitación'),
            subtitle: const Text('Para quien todavía no tiene cuenta'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(ctx, const {'invitar': true}),
          ),
          if (libres.isNotEmpty) const Divider(height: 1),
          for (final p in libres)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text('${p['nombre'] ?? ''}'),
              subtitle: Text(p['rol'] == 'owner' ? 'Dueño' : 'Equipo'),
              onTap: () => Navigator.pop(ctx, p),
            ),
        ]),
      ),
    );
    if (elegido == null || !mounted) return;
    if (elegido['invitar'] == true) return _invitarVendedor();
    if (await _abrirFormulario(context, 'vendedor', fijos: {'perfilId': elegido['perfil']}, subtitulo: 'Registrar vendedor: ${elegido['nombre']}')) {
      _cargarVendedores();
    }
  }

  /// El enlace de invitación de un vendedor: la comisión y luego compartirlo por WhatsApp (o copiarlo).
  Future<void> _invitarVendedor() async {
    final porcentaje = await _abrirPantalla<num>(context, const _InvitarVendedorScreen());
    if (porcentaje == null || !mounted) return;
    try {
      final data = await AuthService.createJoinCode(ApiService.businessId, porcentajeVendedor: porcentaje);
      if (!mounted) return;
      final code = '${data['code']}';
      final negocio = ApiService.businessName.isEmpty ? 'Finca Rosal' : ApiService.businessName;
      final texto = 'Te invito a vender con $negocio en la app Fincas. Abre este enlace, crea tu cuenta o ingresa, '
          'y quedas como vendedor: ${InviteLink.paginaWeb(code)} · Código: $code (sirve una vez, vence en 48 horas).';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enlace de invitación'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: SelectableText(code, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 3))),
            const SizedBox(height: 12),
            Text('Quien lo abra crea su cuenta o ingresa y queda como vendedor con $porcentaje% de comisión. '
                'Sirve una vez y vence en 48 horas.'),
            const SizedBox(height: 8),
            const Text('Envíalo solo por chat privado.'),
          ]),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
            ElevatedButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('Compartir invitación'),
              onPressed: () async {
                final wa = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(texto)}');
                final abierto = await launchUrl(wa, mode: LaunchMode.externalApplication).catchError((_) => false);
                if (!abierto) {
                  await Clipboard.setData(ClipboardData(text: texto));
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Mensaje copiado. Pégalo en el chat de la persona.')));
                  }
                }
              },
            ),
          ],
        ),
      );
    } on AuthException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se creó: revisa la señal e inténtalo de nuevo.')));
      }
    }
  }

  // Cada vendedor: su %, cuántos clientes y su comisión del mes; los dueños lo tocan para ver sus comisiones.
  List<Widget> _listaVendedores() {
    final vendedores = _equipo.where((p) => p['vendedor'] == true).toList();
    if (_errorVendedores != null && vendedores.isEmpty) {
      return [Padding(padding: const EdgeInsets.all(16), child: Text(_errorVendedores!, textAlign: TextAlign.center))];
    }
    return [
      const SizedBox(height: 8),
      if (vendedores.isEmpty && !_cargandoVendedores && _vendedoresPedidos) _vacio('Todavía no hay vendedores.'),
      for (final p in vendedores)
        _Ficha(
          inicio: const _InsigniaIcono(Icons.storefront_outlined, tono: Colors.indigo),
          titulo: '${p['nombre'] ?? ''}',
          detalle: [
            'Comisión ${p['porcentaje']}%',
            '${p['clientes'] ?? 0} ${p['clientes'] == 1 ? 'cliente' : 'clientes'}',
            'este mes ${_soles(p['comision_mes'] ?? 0)}',
          ].join(' · '),
          onTap: _puedeEditarVendedores
              ? () async {
                  await _abrirPantalla<void>(context, _VendedorDetalleScreen(perfil: '${p['perfil']}', nombre: '${p['nombre']}'));
                  _cargarVendedores();
                }
              : null,
        ),
      if (_cargandoVendedores || !_vendedoresPedidos) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
    ];
  }

  @override
  void initState() {
    super.initState();
    _cargarVendedores();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vendedores')),
      body: RefreshIndicator(
        onRefresh: _cargarVendedores,
        child: ListView(padding: const EdgeInsets.all(16), physics: const AlwaysScrollableScrollPhysics(), children: [
          if (widget.esDueno) _Acciones(acciones: [(Icons.person_add_alt, 'Registrar vendedor', _registrarVendedor)]),
          ..._listaVendedores(),
        ]),
      ),
    );
  }
}

/// Un vendedor (dueños): su %, sus comisiones mes por mes (lo que pagaron sus clientes y la comisión) y, para un mes ya
/// terminado, Enviar a Finanzas: queda como gasto Personal del área Comercial que Finanzas paga.
/// Crear enlace de invitación de un vendedor (17 nov 2026): sólo la comisión; quien abra el enlace crea su cuenta o
/// ingresa y queda como vendedor. Devuelve el % elegido.
class _InvitarVendedorScreen extends StatefulWidget {
  const _InvitarVendedorScreen();

  @override
  State<_InvitarVendedorScreen> createState() => _InvitarVendedorScreenState();
}

class _InvitarVendedorScreenState extends State<_InvitarVendedorScreen> {
  final _pct = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pct.dispose();
    super.dispose();
  }

  void _crear() {
    final n = num.tryParse(_pct.text.trim().replaceAll(',', '.'));
    if (n == null || n < 0 || n > 50) {
      setState(() => _error = 'Escribe la comisión, de 0 a 50.');
      return;
    }
    Navigator.of(context).pop<num>(n);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
          title: const Text('Crear enlace de invitación'),
        ),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text('Para quien todavía no tiene cuenta. Al abrir el enlace crea su cuenta o ingresa, entra al equipo '
                'y queda como vendedor.'),
            const SizedBox(height: 16),
            TextField(
              controller: _pct,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Comisión (%)',
                helperText: 'De lo que pagan sus clientes, de 0 a 50',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _crear(),
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 8),
            ],
            FilledButton(onPressed: _crear, child: const Text('Crear enlace')),
          ]),
        ),
      ),
    );
  }
}

class _VendedorDetalleScreen extends StatefulWidget {
  const _VendedorDetalleScreen({required this.perfil, required this.nombre});
  final String perfil;
  final String nombre;

  @override
  State<_VendedorDetalleScreen> createState() => _VendedorDetalleScreenState();
}

class _VendedorDetalleScreenState extends State<_VendedorDetalleScreen> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.comisionesVendedor(widget.perfil);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : r.error;
      if (r.isSuccess) _d = r.data;
    });
  }

  Future<bool> _confirmar(String titulo, String texto, String si) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(si)),
          ],
        ),
      ) ==
      true;

  Future<void> _guardar(String form, Map<String, dynamic> datos, String hecho) async {
    final r = await AdministracionService.registrar(form, datos, clave: AdministracionService.nuevaClave(form));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isSuccess ? hecho : (r.error ?? 'No se guardó'))));
    if (r.isSuccess) _cargar();
  }

  Future<void> _enviar(Map<String, dynamic> m) async {
    if (!await _confirmar('¿Enviar a Finanzas?',
        'La comisión de ${m['nombre_mes']} de ${widget.nombre}, ${_soles(m['comision'])}, queda como gasto que Finanzas paga.', 'Enviar')) {
      return;
    }
    await _guardar('pagarComision', {'perfilId': widget.perfil, 'mes': m['mes']}, 'Comisión enviada a Finanzas ✓');
  }

  Future<void> _quitar() async {
    if (!await _confirmar('Quitar vendedor', '${widget.nombre} deja de vender. Sus clientes y sus comisiones ya ganadas se quedan.', 'Quitar')) return;
    await _guardar('quitarVendedor', {'perfilId': widget.perfil}, 'Ya no es vendedor');
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final meses = d == null ? const <Map<String, dynamic>>[] : _lista(d['meses']);
    final mesActual = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}';
    return Scaffold(
      appBar: AppBar(title: const Text('Vendedor')),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(widget.nombre, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          if (d?['porcentaje'] != null) Text('Comisión ${d!['porcentaje']}% de lo que pagan sus clientes', style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          _Acciones(acciones: [
            (
              Icons.percent,
              'Cambiar comisión',
              () async {
                if (await _abrirFormulario(context, 'vendedor',
                    fijos: {'perfilId': widget.perfil}, iniciales: {if (d?['porcentaje'] != null) 'porcentaje': '${d!['porcentaje']}'}, subtitulo: widget.nombre)) {
                  _cargar();
                }
              }
            ),
            (Icons.person_off_outlined, 'Quitar vendedor', _quitar),
          ]),
          const SizedBox(height: 8),
          if (d == null)
            Padding(
              padding: const EdgeInsets.all(32),
              child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
            )
          else if (meses.isEmpty)
            _vacio('Todavía no hay pagos de sus clientes.')
          else
            for (final m in meses)
              _Ficha(
                inicio: const _InsigniaIcono(Icons.calendar_month_outlined, tono: Colors.indigo),
                titulo: '${m['nombre_mes'] ?? m['mes']}',
                detalle: [
                  '${m['pedidos']} ${m['pedidos'] == 1 ? 'pedido' : 'pedidos'}',
                  'cobrado ${_soles(m['cobrado'])}',
                  'comisión ${_soles(m['comision'])}',
                ].join(' · '),
                fin: m['enviado'] != null
                    ? const _Pildora('Enviado a Finanzas', Colors.green)
                    : (m['mes'] == mesActual ? const _Pildora('En curso', Colors.grey) : const _Pildora('Por enviar', Colors.orange)),
                // Sólo un mes terminado y no enviado se puede enviar a Finanzas.
                onTap: m['enviado'] == null && m['mes'] != mesActual ? () => _enviar(m) : null,
              ),
        ]),
      ),
    );
  }
}

/// Un pedido de la tienda en una lista (Logística, Comercialización): fecha, cliente, número y estado; abre el mismo
/// detalle que la pestaña Pedidos.
const _estadosPedido = {
  'PENDIENTE': 'Pendiente',
  'CONFIRMADO': 'Confirmado',
  'EN_PREPARACION': 'Preparando',
  'LISTO': 'Listo',
  'ENVIADO': 'En camino',
  'ENTREGADO': 'Entregado',
  'COMPLETADO': 'Completado',
  'CANCELADO': 'Cancelado',
};

String _fechaPedidoCorta(dynamic f) {
  final p = '${f ?? ''}'.split('/');
  if (p.length != 3) return '${f ?? ''}';
  final d = DateTime.tryParse('${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}');
  return d == null ? '${f ?? ''}' : _fechaCorta(d.toIso8601String());
}

Widget _fichaPedido(BuildContext context, Map<String, dynamic> p, {required VoidCallback onActualizado}) {
  final estado = '${p['estado'] ?? ''}';
  final color = estado == 'ENTREGADO' || estado == 'COMPLETADO'
      ? Colors.green
      : estado == 'CANCELADO'
          ? Colors.grey
          : estado == 'ENVIADO'
              ? Colors.blue
              : Colors.orange;
  return _Ficha(
    inicio: _Insignia(_fechaPedidoCorta(p['fecha']), tono: color),
    titulo: '${(p['cliente'] ?? '').toString().isEmpty ? 'Sin nombre' : p['cliente']}',
    detalle: 'Pedido ${p['id'] ?? ''}',
    fin: _Pildora(_estadosPedido[estado] ?? estado, color),
    onTap: () => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DetallePedidoSheet(pedido: p, onActualizado: onActualizado),
    ),
  );
}

/// Un pedido en el detalle de un cliente (General Manager, 5 nov 2026, en lugar de Estadísticas): la fecha, el número,
/// el total y si está pagado, en parte o sin pagar (por los pagos registrados), y su estado; abre el mismo detalle que
/// la pestaña Pedidos.
Widget fichaPedidoCliente(BuildContext context, Map<String, dynamic> p, {required VoidCallback onActualizado}) {
  final estado = '${p['estado'] ?? ''}';
  final color = estado == 'ENTREGADO' || estado == 'COMPLETADO'
      ? Colors.green
      : estado == 'CANCELADO'
          ? Colors.grey
          : estado == 'ENVIADO'
              ? Colors.blue
              : Colors.orange;
  final total = num.tryParse('${p['total']}') ?? 0;
  final pagado = num.tryParse('${p['montoPagado']}') ?? 0;
  final pago = estado == 'CANCELADO'
      ? null
      : pagado >= total && total > 0
          ? 'Pagado'
          : pagado > 0
              ? 'Parcial · debe ${_soles(total - pagado)}'
              : 'Sin pagar';
  return _Ficha(
    inicio: _Insignia(_fechaPedidoCorta(p['fecha']), tono: color),
    titulo: 'Pedido ${p['id'] ?? ''}',
    detalle: [_soles(total), if (pago != null) pago].join(' · '),
    fin: _Pildora(_estadosPedido[estado] ?? estado, color),
    onTap: () => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DetallePedidoSheet(pedido: p, onActualizado: onActualizado),
    ),
  );
}

class _ProduccionScreen extends StatefulWidget {
  const _ProduccionScreen({this.esDueno = false});
  final bool esDueno; // Cerrar lote y Agregar café al lote: sólo dueños (la base de datos también lo revisa)

  @override
  State<_ProduccionScreen> createState() => _ProduccionScreenState();
}

class _ProduccionScreenState extends _ProcesoState<_ProduccionScreen> with _ProveedoresDelProceso, _GastosDelArea, _ReporteDelProceso {
  int? _pestana; // 0 Café verde, 1 Tostado, 2 Proveedores, 3 Gastos; abre en Café verde (General Manager, 4 nov 2026)

  @override
  String get nombreReporte => 'Producción';
  @override
  Future<ApiResponse<Map<String, dynamic>>> pedirReporte(DateTime desde, DateTime hasta) =>
      AdministracionService.reporteProduccion(desde, hasta);
  @override
  Future<Uint8List> armarPdf(Map<String, dynamic> reporte) => ProduccionPdfService.generarBytes(reporte);

  @override
  String get areaGastos => 'production';
  @override
  String get vacioGastos => 'Todavía no hay gastos de Producción.';
  @override
  bool get duenoGastos => widget.esDueno;

  @override
  String? get areaProveedores => 'production';

  @override
  String get clave => 'produccion';

  /// Tostar café: se elige el producto (el café que sale del tueste) y se abre el formulario para empezar a tostar, con
  /// el lote del producto ya elegido; el evento se crea por dentro y se inicia en el mismo paso (General Manager, 5 nov
  /// 2026).
  Future<void> _tostar() async {
    final producto = await _abrirPantalla<Map<String, dynamic>>(context, const _ElegirProducto());
    if (producto == null || !mounted) return;
    final r = await AdministracionService.loteDelProducto('${producto['codigo'] ?? ''}');
    if (!mounted) return;
    final lote = r.isSuccess ? _mapa(r.data!['lote']) : const <String, dynamic>{};
    await abrirProgramarTueste(context, producto,
        onCreado: cargar, iniciarAhora: true, loteId: lote['id']?.toString(), loteCodigo: lote['codigo']?.toString());
    cargar();
  }

  Future<void> _iniciar(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Iniciar tueste?'),
        content: Text('Lote ${t['lote'] ?? ''} · ${_kg(t['kg_verde'])} de café verde'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Iniciar tueste')),
        ],
      ),
    );
    if (ok != true) return;
    final r = await ApiService.iniciarTueste('${t['id']}');
    _aviso(r.isSuccess ? 'Tueste iniciado ✓' : 'No se inició: ${r.error}');
    cargar();
  }

  Future<void> _finalizar(Map<String, dynamic> t) async {
    final resultado = await showDialog<(double, String)>(context: context, builder: (_) => _FinalizarTueste(tueste: t));
    if (resultado == null) return;
    final r = await ApiService.finalizarTueste('${t['id']}', resultado.$1, notas: resultado.$2);
    _aviso(r.isSuccess ? 'Tueste finalizado ✓ ${_kg(resultado.$1)} de café tostado' : 'No se finalizó: ${r.error}');
    cargar();
  }

  Future<void> _abrirLote(Map<String, dynamic> lote) async {
    final cambio = await _abrirPantalla<bool>(context, _LoteVerdeDetalleScreen(id: '${lote['id']}', esDueno: widget.esDueno));
    if (cambio == true) cargar();
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  /// Un tueste en curso o programado, con Iniciar o Finalizar. Bajo su producto no repite el nombre.
  /// Un producto en su ficha, como un lote de Café verde: el nombre, las bolsas en dibujo y sus kilos; debajo, cada lote
  /// tostado (su código, la fecha, el lote verde y sus bolsas) que abre su detalle, y los tuestes programados o en marcha.
  Widget _fichaProducto(Map<String, dynamic> p) {
    final lotes = _lista(p['lotes']);
    final tuestes = _lista(p['tuestes']);
    final kg = (p['kg_tostado'] as num?)?.toDouble() ?? 0;
    Widget linea() => Divider(height: 1, color: Colors.grey.shade200);
    Widget filaLote(Map<String, dynamic> l) {
      final kgLote = (l['kg'] as num?)?.toDouble() ?? 0;
      final fila = Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          _Insignia('${l['lote'] ?? '—'}', tono: Colors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Sólo la fecha, sin "Tostado el": en esta pestaña todo es tostado (General Manager, 4 nov 2026).
              Text(_fechaLarga(l['fecha']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
              // El lote verde del que salió y sus bolsas (General Manager, 7 nov 2026).
              Text([if (l['verde'] != null) 'Café verde ${l['verde']}', _textoBolsas(kgLote), _kg(kgLote)].join(' · '),
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700), maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (l['id'] != null) Icon(Icons.chevron_right, color: Colors.grey.shade600),
        ]),
      );
      // Cada lote tostado abre su detalle (General Manager, 4 nov 2026).
      return l['id'] == null
          ? fila
          : InkWell(
              onTap: () => _abrirPantalla<void>(
                  context, _TostadoDetalleScreen(id: '${l['id']}', producto: '${p['nombre'] ?? ''}', productoId: p['id']?.toString())),
              child: fila,
            );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade300)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${p['nombre'] ?? 'Producto'}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 2),
          if (lotes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(lotes.length == 1 ? '1 lote tostado' : '${lotes.length} lotes tostados', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
            ),
          // Las bolsas de 12 kg en dibujo, como los sacos de un lote verde (General Manager, 6 nov 2026).
          if (kg > 0) ...[const SizedBox(height: 8), _BolsasTostado(kg: kg)],
          const SizedBox(height: 8),
          if (lotes.isEmpty && tuestes.isEmpty) ...[linea(), _vacio('Sin lotes tostados disponibles.')],
          for (final l in lotes) ...[linea(), filaLote(l)],
          for (final t in tuestes) ...[linea(), _filaTueste(t, conProducto: true)],
        ]),
      ),
    );
  }

  Widget _filaTueste(Map<String, dynamic> t, {bool conProducto = false}) {
    final tostando = t['estado'] == 'in_progress';
    final estado = tostando ? 'Tostando' : 'Programado';
    return _Ficha(
      inicio: _Insignia('${t['lote'] ?? '—'}', tono: tostando ? Colors.deepOrange : Colors.blue),
      titulo: conProducto ? estado : '${t['producto'] ?? 'Lote ${t['lote'] ?? ''}'}',
      detalle: '${conProducto ? '' : '$estado · '}${_kg(t['kg_verde'])} verde · ${_fechaCorta(t['fecha'])}',
      fin: tostando
          ? ElevatedButton(onPressed: () => _finalizar(t), child: const Text('Finalizar'))
          : OutlinedButton(onPressed: () => _iniciar(t), child: const Text('Iniciar')),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Reporte en PDF como Compras (General Manager, 4 nov 2026); el contenido lo decidió el área de Producción.
    return pantalla('Producción', botonFlotante: botonReporte(), alFinal: () {
      if (_pestana == 2) masProveedores();
      if (_pestana == 3) masGastos();
    }, (d) {
      final lotes = _lista(d['lotes_verdes']);
      final tuestes = _lista(d['tuestes']);
      // El café tostado se maneja por producto, como en la pantalla del producto (General Manager, 4 nov 2026):
      // cada producto con su tostado disponible, sus lotes y sus tuestes (production_summary_v2).
      final productos = _lista(d['productos']);
      final conProducto = {for (final p in productos) for (final t in _lista(p['tuestes'])) '${t['id']}'};
      final sinProducto = tuestes.where((t) => !conProducto.contains('${t['id']}')).toList();
      final pestana = _pestana ?? 0;
      return [
        // Sin resumen arriba, como Compras (General Manager, 4 nov 2026): la tarjeta de Procesos ya lo muestra.
        _Acciones(acciones: [
          (Icons.local_fire_department, 'Tostar café', _tostar),
          (
            Icons.receipt_long,
            _titulos['gasto']!, // el mismo nombre en cada proceso; el área va fija (General Manager, 3 nov 2026)
            () => formulario('gasto', fijos: const {'area': 'production'}, subtitulo: 'Área: Producción')
          ),
          // Registrar proveedor (General Manager, 1 dic 2026), como en Finca y Comercialización: queda en el área
          // Producción (su pestaña Proveedores), con "Proveedor de insumos" ya elegido.
          (
            Icons.person_add_alt_1,
            _titulos['proveedor']!,
            () async {
              if (await _abrirFormulario(context, 'proveedor',
                      fijos: const {'area': 'production'}, subtitulo: 'Área: Producción', iniciales: const {'rol': 'supplier'}) &&
                  mounted) {
                cargar();
                recargarProveedores();
              }
            }
          ),
        ]),
        // Lo que se está tostando, con su contador, debajo de los dos botones y en cualquier pestaña: al iniciar un
        // tueste la persona se queda en Producción y lo ve en marcha (General Manager, 5 nov 2026).
        for (final t in tuestes.where((t) => t['estado'] == 'in_progress'))
          Padding(padding: const EdgeInsets.only(top: 10), child: _ContadorTueste(tueste: t, onFinalizar: () => _finalizar(t))),
        _Pestanas(
          // Gastos, y "Lotes de tostado" y "Café verde" en vez de Tuestes y Lotes: General Manager, 4 nov 2026
          // Café verde antes que Tostado (antes "Lotes de tostado"; General Manager, 4 nov 2026).
          nombres: const ['Café verde', 'Tostado', 'Proveedores', 'Gastos'],
          anchoPorNombre: true,
          elegida: pestana,
          onElegir: (i) {
            setState(() => _pestana = i);
            if (i == 2) abrirProveedores();
            if (i == 3) cargarGastos();
          },
        ),
        if (pestana == 3)
          ...listaGastos()
        else if (pestana == 2)
          ..._listaProveedores()
        else if (pestana == 1) ...[
          // Sin título ni total arriba (General Manager, 4 nov 2026): los productos en el orden de la pestaña Productos.
          if (productos.isEmpty && sinProducto.isEmpty) _vacio('No hay café tostado ni lotes de tostado programados. Toca "Tostar café".'),
          // Qué es una bolsa, como en Café verde (General Manager, 6 nov 2026).
          if (productos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('1 bolsa = 12 kg de café tostado · según la app, sin contar', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ),
          // Una ficha por producto, como cada lote en Café verde, con sus lotes tostados dentro (General Manager, 7 nov 2026:
          // "try to group by product and inside put the values or lotes").
          for (final p in productos) _fichaProducto(p),
          // Un tueste sin producto (no debería pasar) se ve igual, para poder iniciarlo o finalizarlo.
          if (sinProducto.isNotEmpty) ...[
            const _NombreProducto(nombre: 'Sin producto'),
            for (final t in sinProducto) _filaTueste(t),
          ],
        ] else ...[
          _encabezado('Lotes de café verde', '${lotes.length} ${lotes.length == 1 ? 'lote' : 'lotes'}'),
          // Qué es un saco y que el dibujo sale de la app, no de un conteo (Producción y Logística, 6 nov 2026).
          if (lotes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('1 saco = 69 kg de café verde · según la app, sin contar', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ),
          if (lotes.isEmpty) _vacio('No hay lotes de café verde con stock.'),
          // Cada lote abre su detalle, y las acciones están adentro (General Manager, 4 nov 2026).
          for (final l in lotes)
            _FilaLote(lote: l, onTap: () => _abrirLote(l)),
          // Sin "Café comprado por procesar" (General Manager, 4 nov 2026).
        ],
      ];
    });
  }
}

/// Detalle de un lote de tostado (General Manager, 4 nov 2026): qué entró y salió, la merma, para cada producto lo
/// asignado, vendido y disponible, los datos del tueste que se registraron, el lote verde, las notas y las fotos.
/// Sólo lectura: todo es información (roast_lot_detail).
class _TostadoDetalleScreen extends StatefulWidget {
  const _TostadoDetalleScreen({required this.id, required this.producto, this.productoId});
  final String id;
  final String producto;
  final String? productoId; // para su Estado de lote: lo que se tostó para este producto y lo que se vendió

  @override
  State<_TostadoDetalleScreen> createState() => _TostadoDetalleScreenState();
}

class _TostadoDetalleScreenState extends State<_TostadoDetalleScreen> {
  Map<String, dynamic>? _t;
  String? _error;
  // Estado de lote (General Manager, 4 nov 2026): el tueste suma y cada venta resta; del servidor de 20 en 20.
  final _lineas = <Map<String, dynamic>>[];
  Map<String, dynamic> _cuenta = const {};
  bool _hayMas = false;
  bool _cargandoMas = false;
  int _pedido = 0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _cargar();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _masLineas();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _masLineas({bool desdeCero = false}) async {
    if (widget.productoId == null) return;
    if (!desdeCero && (_cargandoMas || !_hayMas)) return;
    final pedido = desdeCero ? ++_pedido : _pedido;
    setState(() => _cargandoMas = true);
    final r = await AdministracionService.cuentaTostado(widget.id, widget.productoId!, desde: desdeCero ? 0 : _lineas.length);
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _cargandoMas = false;
      if (!r.isSuccess) {
        _hayMas = false;
        return;
      }
      final c = _mapa(r.data!['cuenta']);
      if (desdeCero) _lineas.clear();
      _lineas.addAll(_lista(c['lineas']));
      _cuenta = c;
      _hayMas = c['hay_mas'] == true;
    });
  }

  Future<void> _cargar() async {
    _masLineas(desdeCero: true);
    final r = await AdministracionService.tostado(widget.id);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : (r.error ?? 'No se pudo cargar el lote de tostado.');
      if (r.isSuccess) _t = _mapa(r.data!['tostado']);
    });
  }

  static String? _minutos(dynamic s) {
    final n = num.tryParse('${s ?? ''}');
    if (n == null) return null;
    final m = n ~/ 60, r = (n % 60).round();
    return '$m:${r.toString().padLeft(2, '0')} min';
  }

  static String? _fechaHora(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (d == null) return null;
    return '${_fechaCorta(iso)} ${d.year}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Widget _dato(String nombre, String? valor) => valor == null || valor.isEmpty || valor == 'null'
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 150, child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  Widget _panel(String titulo, List<Widget> filas) {
    final visibles = filas.where((w) => w is! SizedBox).toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
        child: Column(children: visibles),
      ),
    ]);
  }

  String? _num(dynamic v, String unidad) => v == null ? null : '$v $unidad';

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final verde = t == null ? const <String, dynamic>{} : _mapa(t['verde']);
    final productos = t == null ? const <Map<String, dynamic>>[] : _lista(t['productos']);
    final media = t == null ? const <dynamic>[] : (t['media'] is List ? t['media'] as List : const <dynamic>[]);
    final sensoriales = t == null || t['notas_sensoriales'] is! List ? null : (t['notas_sensoriales'] as List).join(', ');
    return Scaffold(
      appBar: AppBar(title: const Text('Lote de tostado')),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: t == null
            ? ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                ),
              ])
            : ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
                Row(children: [
                  Expanded(child: Text(widget.producto, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                  _Insignia('${t['lote'] ?? '—'}', tono: Colors.orange),
                ]),
                const SizedBox(height: 4),
                Text('Tostado el ${_fechaCorta(t['tostado_el'])}', style: TextStyle(color: Colors.grey.shade700)),
                _panel('Café', [
                  _dato('Café verde que entró', t['kg_verde'] == null ? null : _kg(t['kg_verde'])),
                  _dato('Café tostado que salió', t['kg_tostado'] == null ? null : _kg(t['kg_tostado'])),
                  _dato('Merma', t['merma_pct'] == null ? null : '${t['merma_pct']}%'),
                ]),
                for (final p in productos) ...[
                  _panel(productos.length > 1 ? '${p['nombre'] ?? 'Producto'}' : 'Para el producto', [
                    _dato('Asignado', _kg(p['asignado'])),
                    _dato('Vendido', _kg(p['vendido'])),
                    _dato('Disponible', _kg(p['disponible'])),
                  ]),
                  // Lo disponible en bolsas de 12 kg dibujadas (General Manager, 6 nov 2026).
                  Padding(
                    padding: const EdgeInsets.only(top: 10, left: 4),
                    child: _BolsasTostado(kg: num.tryParse('${p['disponible']}')?.toDouble() ?? 0),
                  ),
                ],
                _panel('Tueste', [
                  _dato('Empezó', _fechaHora(t['tostado_el'])),
                  _dato('Terminó', _fechaHora(t['terminado_el'])),
                  _dato('Tostadora', t['tostadora']?.toString()),
                  _dato('Nivel de tueste', t['nivel']?.toString()),
                  _dato('Temperatura de carga', _num(t['temp_carga'], '°C')),
                  _dato('Temperatura de salida', _num(t['temp_salida'], '°C')),
                  _dato('Tiempo total', _minutos(t['tiempo_s'])),
                  _dato('Primer crack', _minutos(t['primer_crack_s'])),
                  _dato('Notas sensoriales', sensoriales),
                ]),
                _panel('Lote verde', [
                  _dato('Lote', verde['lote']?.toString()),
                  _dato('Variedad', verde['variedad']?.toString()),
                  _dato('Cosecha', verde['cosecha']?.toString()),
                  _dato('Origen', verde['origen']?.toString()),
                ]),
                if (t['notas'] != null)
                  _panel('Notas', [
                    Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: SizedBox(width: double.infinity, child: Text('${t['notas']}'))),
                  ]),
                if (media.isNotEmpty) ...[
                  const Padding(
                      padding: EdgeInsets.fromLTRB(4, 16, 4, 6),
                      child: Text('Fotos y videos', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    children: [
                      for (final u in media.map((e) => '$e'))
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: RegExp(r'\.(mp4|mov)$', caseSensitive: false).hasMatch(u)
                              ? Container(
                                  color: Colors.orange.shade50,
                                  child: Icon(Icons.videocam_outlined, color: Colors.orange.shade700, size: 32))
                              : Image.network(u,
                                  fit: BoxFit.cover,
                                  cacheWidth: _anchoMiniatura(context, 3),
                                  errorBuilder: (_, __, ___) =>
                                      Container(color: Colors.grey.shade200, child: Icon(Icons.broken_image_outlined, color: Colors.grey.shade500))),
                        ),
                    ],
                  ),
                ],
                // Estado de lote al final, porque se carga de 20 en 20 al llegar abajo (General Manager, 4 nov 2026).
                if (widget.productoId != null) ...[
                  _encabezado('Estado de lote', _cuenta['total'] == null ? '' : '${_cuenta['total']}'),
                  // Sin panel de saldo: "Para el producto" ya muestra asignado, vendido y disponible (los kilos una sola vez).
                  for (final m in _lineas) _LineaCuenta(linea: m, bolsas: true),
                  if (_lineas.isEmpty && !_cargandoMas) _vacio('Este lote todavía no tiene movimientos.'),
                  if (_cargandoMas) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                ],
                const SizedBox(height: 24),
              ]),
      ),
    );
  }
}

/// Una línea del estado de cuenta de un lote verde: qué fue y cuándo a la izquierda; a la derecha los kilos con su signo
/// (+ entra en verde, − sale en naranja) y, debajo, el saldo después de esa línea. Sólo información: sin caja ni flecha.
class _LineaCuenta extends StatelessWidget {
  const _LineaCuenta({required this.linea, this.bolsas = false});
  final Map<String, dynamic> linea;
  final bool bolsas; // café tostado: el movimiento en bolsas de 12 kg; café verde: en sacos de 69 kg

  @override
  Widget build(BuildContext context) {
    final kg = num.tryParse('${linea['kg']}') ?? 0;
    final entra = kg > 0;
    final iconos = {
      'inicio': Icons.flag_outlined,
      'compra': Icons.add_shopping_cart,
      'anulada': Icons.remove_shopping_cart_outlined,
      'tueste': Icons.local_fire_department_outlined,
      'venta': Icons.storefront_outlined,
      'cierre': Icons.inventory_2_outlined,
      'diferencia': Icons.help_outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade200))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _InsigniaIcono(iconos[linea['tipo']] ?? Icons.circle_outlined, tono: entra ? Colors.green : Colors.orange),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${linea['titulo'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
            Text([_fechaLarga(linea['fecha']), if (linea['detalle'] != null) '${linea['detalle']}'].where((t) => t.isNotEmpty).join(' · '),
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700), maxLines: 2, overflow: TextOverflow.ellipsis),
            // Lo que entró o salió, en sacos o bolsas dibujados (General Manager, 6 nov 2026: "the same with the detail").
            if (kg != 0) ...[
              const SizedBox(height: 6),
              _Sacos(kg: kg.abs().toDouble(), bolsas: bolsas),
              Text(bolsas ? _textoBolsas(kg.abs().toDouble()) : _textoSacos(kg.abs().toDouble()),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            ],
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${entra ? '+' : '−'}${_kg(kg.abs())}',
              style: TextStyle(fontWeight: FontWeight.w700, color: entra ? Colors.green.shade800 : Colors.orange.shade800)), // lo que sale, en naranja (General Manager, 4 nov 2026)
          Text('Saldo ${_kg(linea['saldo'])}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ]),
      ]),
    );
  }
}

/// Soles siempre con céntimos, como el banco ("S/ 6,104.27"), para Movimientos.
String _solesBanco(dynamic v) {
  final n = (v is num) ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  return 'S/ ${n.toStringAsFixed(2).replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
}

/// Arriba de Movimientos (General Manager, 5 nov 2026, con una imagen): el saldo disponible de la cuenta, que se puede
/// ocultar con el ojo, y lo que entró y salió en el mes. Es información, no se toca (sólo el ojo).
class _TarjetaSaldo extends StatelessWidget {
  const _TarjetaSaldo({required this.cuenta, required this.resumen, required this.visible, required this.onVer});
  final Map<String, dynamic> cuenta;
  final Map<String, dynamic>? resumen;
  final bool visible;
  final VoidCallback onVer;

  @override
  Widget build(BuildContext context) {
    const meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    final r = resumen ?? const {};
    final mes = DateTime.tryParse('${r['mes'] ?? ''}');
    String oculto(String t) => visible ? t : 'S/ ••••';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('Saldo disponible', style: TextStyle(fontSize: 14, color: Colors.grey.shade700)),
              Row(children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(r['saldo'] == null ? '—' : oculto(_solesBanco(r['saldo'])),
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                  ),
                ),
                IconButton(
                  onPressed: onVer,
                  tooltip: visible ? 'Ocultar el saldo' : 'Mostrar el saldo',
                  icon: Icon(visible ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ]),
              if (cuenta['nombre'] != null)
                Text('Cuenta ${cuenta['nombre']}', style: TextStyle(fontSize: 13, color: Colors.grey.shade700), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          VerticalDivider(width: 24, color: Colors.grey.shade300),
          Expanded(
            flex: 2,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (mes != null) Text('En ${meses[mes.month - 1]}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              Text('Ingresos', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(oculto('+ ${_solesBanco(r['ingresos'])}'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.green.shade800)),
              ),
              const SizedBox(height: 6),
              Text('Gastos', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(oculto('− ${_solesBanco(r['gastos'])}'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.orange.shade800)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Buscar y Filtrar en Movimientos: acciones, por eso sí parecen botones.
class _BotonRedondo extends StatelessWidget {
  const _BotonRedondo({required this.icono, required this.ayuda, required this.onTap, this.activo = false});
  final IconData icono;
  final String ayuda;
  final VoidCallback onTap;
  final bool activo; // un filtro elegido

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: ayuda,
      child: Material(
        color: activo ? Colors.blue.shade50 : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: activo ? Colors.blue.shade200 : Colors.grey.shade300)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(width: 56, height: 44, child: Icon(icono, color: activo ? Colors.blue.shade700 : Colors.grey.shade800)),
        ),
      ),
    );
  }
}

/// El día de un grupo de movimientos: "Hoy · Jueves 5 de noviembre", "Ayer · …" o "Martes 3 de noviembre".
class _DiaMovimientos extends StatelessWidget {
  const _DiaMovimientos({required this.fecha});
  final String fecha;

  @override
  Widget build(BuildContext context) {
    final d = DateTime.tryParse(fecha);
    final hoy = DateTime.now();
    final dia = d == null ? null : DateTime(hoy.year, hoy.month, hoy.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    final cerca = dia == 0 ? 'Hoy' : (dia == 1 ? 'Ayer' : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text.rich(
        TextSpan(children: [
          if (cerca != null) TextSpan(text: '$cerca · ', style: const TextStyle(fontWeight: FontWeight.bold)),
          TextSpan(text: _fechaLarga(fecha), style: cerca != null ? TextStyle(color: Colors.grey.shade700) : const TextStyle(fontWeight: FontWeight.bold)),
        ]),
        style: const TextStyle(fontSize: 16),
      ),
    );
  }
}

/// La tarjeta blanca con los movimientos de un día, separados por una línea.
class _GrupoMovimientos extends StatelessWidget {
  const _GrupoMovimientos({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Column(children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 72, color: Colors.grey.shade200),
          c,
        ],
      ]),
    );
  }
}

/// El estado de una línea del banco, en una etiqueta de color (Conciliado con su check). Es información, no se toca.
class _EstadoMovimiento extends StatelessWidget {
  const _EstadoMovimiento(this.estado);
  final String estado;

  @override
  Widget build(BuildContext context) {
    final tono = switch (estado) {
      'Conciliado' => Colors.green,
      'Falta en la app' || 'No está en el banco' => Colors.orange,
      _ => Colors.grey,
    };
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: tono.shade50, borderRadius: BorderRadius.circular(6)),
      // Un solo texto (el check dentro): en una pantalla angosta se corta con "…" en vez de desbordar.
      child: Text.rich(
        TextSpan(children: [
          if (estado == 'Conciliado')
            WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.check, size: 14, color: tono.shade800))),
          TextSpan(text: estado),
        ]),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tono.shade800),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Una línea del estado de una cuenta (Finanzas → Movimientos), con el diseño de una app de banco (General Manager,
/// 5 nov 2026): el ícono de lo que fue, el nombre, cómo se pagó y su estado; a la derecha el monto (lo que entra en
/// verde, lo que sale en naranja) y el saldo después. La última es el saldo inicial.
/// En el banco cada línea dice si cruzó (General Manager, 5 nov 2026): Conciliado (está en el banco y en la app),
/// Falta en la app (está en el banco y nadie lo registró), No está en el banco (registrado en la app, el banco todavía
/// no lo trae: no mueve el saldo) o Ignorada. Los cargos del banco (Impuesto ITF, Comisión del banco) no llevan estado.
class _LineaMovimiento extends StatelessWidget {
  const _LineaMovimiento({required this.movimiento, this.onTap});
  final Map<String, dynamic> movimiento;
  final VoidCallback? onTap; // una línea del banco abre su detalle

  @override
  Widget build(BuildContext context) {
    final m = movimiento;
    final monto = num.tryParse('${m['monto']}');
    final entra = (monto ?? 0) > 0;
    final estado = m['estado']?.toString();
    final cargo = estado == 'Impuesto ITF' || estado == 'Comisión del banco';
    final inicial = m['tipo'] == 'Saldo inicial';
    final tipo = m['tipo']?.toString();
    final banco = m['banco']?.toString();
    final icono = inicial
        ? Icons.outlined_flag
        : cargo
            ? Icons.receipt_long_outlined
            : switch (tipo) {
                'Venta' => Icons.storefront_outlined,
                'Gasto' => m['categoria'] == 'Combustible' ? Icons.local_gas_station_outlined : Icons.receipt_long_outlined,
                'Compra' => Icons.add_shopping_cart,
                'Adelanto' || 'Devolución de adelanto' => Icons.savings_outlined,
                'Retiro' => Icons.account_balance_wallet_outlined,
                _ => entra ? Icons.arrow_downward : Icons.swap_horiz,
              };
    final quien = tipo == 'Gasto' ? m['categoria'] : (m['quien'] ?? m['otra_cuenta']);
    // Una línea del banco que nadie registró se nombra con el texto del banco.
    final titulo = inicial ? 'Saldo inicial' : (tipo == null && banco != null ? banco : [tipo ?? 'Movimiento', if (quien != null) quien].join(' · '));
    final como = inicial
        ? 'Apertura de cuenta'
        : cargo
            ? estado
            : tipo == 'Venta'
                ? 'Venta'
                : (m['metodo'] != null && m['metodo'] != 'withdrawal')
                    ? (_metodosPago[m['metodo']] ?? '${m['metodo']}')
                    : tipo == 'Retiro'
                        ? 'Retiro'
                        : (banco != null && banco.toUpperCase().startsWith('TRAN') ? 'Transferencia' : null);
    final linea = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: inicial ? Colors.blueGrey.shade50 : (entra ? Colors.green.shade50 : Colors.orange.shade50),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icono, color: inicial ? Colors.blueGrey.shade700 : (entra ? Colors.green.shade700 : Colors.orange.shade700)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
            if (como != null) Text(como, style: TextStyle(fontSize: 13, color: Colors.grey.shade700), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (estado != null && !cargo) _EstadoMovimiento(estado),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (monto != null) ...[
            Text('${entra ? '+' : '−'} ${_solesBanco(monto.abs())}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: entra ? Colors.green.shade800 : Colors.orange.shade800)),
            Text('Saldo: ${_solesBanco(m['saldo'])}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ] else
            Text(_solesBanco(m['saldo']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
        if (onTap != null) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.chevron_right, color: Colors.grey.shade600)),
      ]),
    );
    return onTap == null ? linea : InkWell(onTap: onTap, child: linea);
  }
}

/// El detalle de una línea del banco (General Manager, 5 nov 2026): sus datos y con qué se concilió; si no está
/// conciliada, los registros de la app del mismo monto que podrían ser, cada uno con Conciliar; si no hay ninguno, lo
/// dice. Un gasto o una compra se pagan con esta línea al conciliar. Vuelve con true si se concilió.
class _MovimientoDetalleScreen extends StatefulWidget {
  const _MovimientoDetalleScreen({required this.id});
  final int id;

  @override
  State<_MovimientoDetalleScreen> createState() => _MovimientoDetalleScreenState();
}

class _MovimientoDetalleScreenState extends State<_MovimientoDetalleScreen> {
  Map<String, dynamic>? _m;
  String? _error;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.movimiento(widget.id);
    if (!mounted) return;
    setState(() {
      if (r.isSuccess) {
        _m = _mapa(r.data!['movimiento']);
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _conciliar(Map<String, dynamic> s) async {
    final m = _m!;
    // Un pago mensual también se paga con esta línea, con el monto del banco (16 nov 2026).
    final paga = s['tipo'] == 'gasto' || s['tipo'] == 'compra' || s['tipo'] == 'mensual';
    final monto = _soles((num.tryParse('${m['monto']}') ?? 0).abs());
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Conciliar?'),
        content: Text(paga
            ? 'Se registra el pago de ${s['titulo']} por $monto con esta línea del banco (transferencia del '
                '${_fechaCorta(m['fecha'])}${m['operacion'] != null ? ', operación ${m['operacion']}' : ''}).'
            : 'Esta línea del banco y ${s['titulo']} quedan conciliadas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(d, true), child: const Text('Conciliar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _guardando = true);
    final r = await AdministracionService.conciliarMovimiento(widget.id, '${s['tipo']}', '${s['ref']}',
        clave: AdministracionService.nuevaClave('conciliar'));
    if (!mounted) return;
    // Un retiro en efectivo deja su constancia como evidencia de lo que pagó, si no tenía foto (18 nov 2026).
    String? constancia;
    if (r.isSuccess && ConstanciaRetiro.esRetiro(m['banco']?.toString())) {
      final ev = _mapa(s['evidencia']);
      final (tipo, id) = s['tipo'] == 'mensual' ? ('expense', r.data?['gasto']?.toString()) : (ev['tipo']?.toString(), ev['id']?.toString());
      if (tipo != null && id != null && ((ev['n'] as num?)?.toInt() ?? 0) == 0) {
        constancia = await _guardarConstancia(m, tipo, id, '${s['titulo'] ?? ''} · $id')
            ? ' · constancia del retiro guardada'
            : ' · la constancia del retiro no se pudo guardar';
      }
    }
    if (!mounted) return;
    setState(() => _guardando = false);
    // Un pedido conciliado deja su comprobante verificado (el sello verde del pedido, General Manager 5 nov 2026).
    final verificados = (r.data?['comprobantes_verificados'] as num?)?.toInt();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(!r.isSuccess
            ? (r.error ?? 'No se guardó')
            : verificados == null || verificados == 0
                ? 'Conciliado ✓${constancia ?? ''}'
                : verificados < 0
                    ? 'Conciliado ✓ · el comprobante no se pudo marcar como verificado'
                    : 'Conciliado ✓ · comprobante verificado')));
    if (r.isSuccess) Navigator.of(context).pop(true); // Movimientos se recarga
  }

  /// Conciliar manualmente (General Manager, 15 dic 2026): elegir la compra o el gasto y decidir la diferencia.
  Future<void> _manual() async {
    final m = _m!;
    final c = await _abrirPantalla<Map<String, dynamic>>(context, _ElegirParaConciliar(id: widget.id, monto: num.tryParse('${m['monto']}') ?? 0));
    if (c == null || !mounted) return;
    final ok = await _abrirPantalla<bool>(context, _ConciliarManualScreen(id: widget.id, movimiento: m, elegido: c));
    if (ok == true && mounted) Navigator.of(context).pop(true); // Movimientos se recarga
  }

  /// La constancia del retiro (una imagen con los datos del banco y lo que se pagó), subida como evidencia.
  Future<bool> _guardarConstancia(Map<String, dynamic> m, String tipo, String id, String pagoDe) async {
    try {
      final monto = (num.tryParse('${m['monto']}') ?? 0).abs();
      final filas = <(String, String?)>[
        ('Fecha del retiro', _fechaLarga(m['fecha'])),
        ('Monto', _soles(monto)),
        ('En el banco', m['banco']?.toString()),
        ('Nº de operación', m['operacion']?.toString()),
        ('Se pagó con este efectivo', pagoDe),
      ].where((f) => f.$2 != null && f.$2!.isNotEmpty && f.$2 != 'null').map((f) => (f.$1, f.$2!)).toList();
      final bytes = await ConstanciaRetiro.png(
          negocio: ApiService.businessName.isEmpty ? 'Finca Rosal' : ApiService.businessName, filas: filas, hecha: DateTime.now());
      final r = await AdministracionService.subirEvidencia(
          tipo: tipo, id: id, bytes: bytes, nota: 'Constancia automática del retiro${m['operacion'] != null ? ' (operación ${m['operacion']})' : ''}');
      return r.isSuccess;
    } catch (_) {
      return false;
    }
  }

  /// Un retiro ya conciliado sin foto: guardar su constancia ahora (para los de antes del 18 nov 2026).
  Future<void> _constanciaAhora(Map<String, dynamic> m, Map<String, dynamic> pago) async {
    final ev = _mapa(pago['evidencia']);
    setState(() => _guardando = true);
    // Un retiro pasado a Caja: lo que se pagó con ese efectivo (fincas 0088) dice qué fue y con qué pago.
    final pagoDe = ev['titulo'] != null
        ? '${ev['titulo']} · ${ev['id']}${ev['pago'] != null ? ' (pagado en efectivo, ${ev['pago']})' : ''}'
        : [pago['tipo'], pago['categoria'] ?? pago['quien'], ev['id'], pago['descripcion']].where((t) => t != null && '$t'.isNotEmpty).join(' · ');
    final ok = await _guardarConstancia(m, '${ev['tipo']}', '${ev['id']}', pagoDe);
    if (!mounted) return;
    setState(() => _guardando = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(ok ? 'Constancia guardada ✓' : 'No se guardó: revisa la señal e inténtalo de nuevo.')));
    if (ok) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Movimiento')),
        body: Center(
            child: _error != null
                ? Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center))
                : const CircularProgressIndicator()),
      );
    }
    final monto = num.tryParse('${m['monto']}') ?? 0;
    final pago = _mapa(m['pago']);
    final pedido = _mapa(m['pedido']);
    final datos = <(String, String?)>[
      ('Estado', m['estado']?.toString()),
      ('Monto', '${monto > 0 ? '+' : '−'}${_soles(monto.abs())}'),
      ('Fecha', _fechaLarga(m['fecha'])),
      ('En el banco', m['banco']?.toString()),
      ('Operación', m['operacion']?.toString()),
      ('Cuenta', m['cuenta']?.toString()),
      if (pago.isNotEmpty) ('Conciliado con', [pago['tipo'], pago['quien'] ?? pago['categoria'], pago['id']].where((t) => t != null).join(' · ')),
      if (pedido.isNotEmpty) ('Conciliado con', ['Pedido ${pedido['numero'] ?? ''}', pedido['cliente']].where((t) => t != null).join(' · ')),
      ('Cómo', m['como']?.toString()),
      ('Conciliado por', m['conciliado_por']?.toString()),
      ('Nota', m['nota']?.toString()),
    ].where((d) => d.$2 != null && d.$2!.isNotEmpty).toList();
    final sugerencias = _lista(m['sugerencias']);
    return Scaffold(
      appBar: AppBar(title: Text('${monto > 0 ? 'Ingreso' : 'Salida'} · ${_fechaCorta(m['fecha'])}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            for (final d in datos)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 120, child: Text(d.$1, style: TextStyle(color: Colors.grey.shade700))),
                  Expanded(child: Text(d.$2!, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
          ]),
        ),
        if (pago.isNotEmpty) _Evidencia(evidencia: _mapa(pago['evidencia']), titulo: datos.first.$2 ?? 'Movimiento'),
        if (pago.isNotEmpty &&
            ConstanciaRetiro.esRetiro(m['banco']?.toString()) &&
            _mapa(pago['evidencia'])['id'] != null &&
            ((_mapa(pago['evidencia'])['n'] as num?)?.toInt() ?? 0) == 0) ...[
          const SizedBox(height: 12),
          _Acciones(acciones: [
            (Icons.receipt_long_outlined, 'Guardar constancia del retiro', _guardando ? () {} : () => _constanciaAhora(m, pago)),
          ]),
        ],
        if (pedido.isNotEmpty) _PagoDelPedido(pedidoApp: _mapa(pedido['pedido_app']), seccion: _mapa(pedido['pago_pedido']), fechaBanco: m['fecha']),
        // Sin nada que se le parezca, se dice aquí (General Manager, 5 nov 2026).
        if (m['sin_coincidencias'] == true) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(12)),
            child: Text(
                'Sin coincidencias: no hay en la app ningún ${monto > 0 ? 'pago de un pedido' : 'gasto, compra o pago'} de '
                '${_soles(monto.abs())} cerca de esta fecha. ${m['manual'] == true ? 'Si está registrado con otro monto, usa Conciliar manualmente. Si no está, regístralo' : 'Regístralo'} '
                'en su proceso y vuelve a abrir esta línea.',
                style: TextStyle(color: Colors.orange.shade900)),
          ),
        ],
        if (sugerencias.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text('Puede ser', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final s in sugerencias)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration:
                  BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['titulo'] ?? ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(
                    [
                      if (s['detalle'] != null) '${s['detalle']}',
                      _fechaLarga(s['fecha']),
                      _soles(s['monto']),
                      if (s['tipo'] == 'gasto' || s['tipo'] == 'compra' || s['tipo'] == 'mensual') 'por pagar',
                    ].where((t) => t.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                // Lo que dice el comprobante del pedido (14 nov 2026): fecha, monto y Nº de operación leídos de la foto.
                if (s['comprobante'] != null)
                  Text('${s['comprobante']}', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                // Para conciliar bien, los datos y la foto del pago (General Manager, 5 nov 2026).
                if (s['por'] != null || s['nota'] != null)
                  Text([if (s['nota'] != null) '${s['nota']}', if (s['por'] != null) 'registró ${s['por']}'].join(' · '),
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                if (s['tipo'] == 'pedido')
                  _PagoDelPedido(pedidoApp: _mapa(s['pedido_app']), seccion: _mapa(s['pago_pedido']), fechaBanco: m['fecha'])
                else
                  _Evidencia(evidencia: _mapa(s['evidencia']), titulo: '${s['titulo'] ?? ''}'),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _guardando ? null : () => _conciliar(s),
                    icon: const Icon(Icons.link),
                    label: const Text('Conciliar'),
                  ),
                ),
              ]),
            ),
        ],
        if (m['manual'] == true) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _guardando ? null : _manual,
            icon: const Icon(Icons.search),
            label: const Text('Conciliar manualmente'),
          ),
        ],
      ]),
    );
  }
}

/// Las compras y gastos por pagar que pueden ser una línea del banco aunque el monto sea otro: primero el monto más
/// parecido, de 20 en 20, con búsqueda por persona, monto o fecha. Devuelve el elegido; cerrar no cambia nada.
class _ElegirParaConciliar extends StatefulWidget {
  const _ElegirParaConciliar({required this.id, required this.monto});
  final int id;
  final num monto;

  @override
  State<_ElegirParaConciliar> createState() => _ElegirParaConciliarState();
}

class _ElegirParaConciliarState extends State<_ElegirParaConciliar> {
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _filas = [];
  String _busqueda = '';
  bool _cargando = false;
  bool _hayMas = true;
  String? _error;
  int _pedido = 0; // descarta respuestas viejas si la búsqueda cambió
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _cargarMas();
    });
    _cargarMas();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _busqueda = texto.trim();
        _filas.clear();
        _hayMas = true;
        _error = null;
        _cargando = false;
        _pedido++;
      });
      _cargarMas();
    });
  }

  Future<void> _cargarMas() async {
    if (_cargando || !_hayMas) return;
    final pedido = _pedido;
    setState(() => _cargando = true);
    final r = await AdministracionService.candidatosConciliar(widget.id, q: _busqueda, offset: _filas.length);
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _cargando = false;
      if (r.isSuccess) {
        _filas.addAll(_lista(r.data!['candidatos']));
        _hayMas = r.data!['hayMas'] == true;
      } else {
        _error = r.error;
        _hayMas = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: Text('Conciliar ${_soles(widget.monto.abs())}'),
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Buscar por persona, monto o fecha', border: OutlineInputBorder()),
              textInputAction: TextInputAction.search,
              onChanged: _buscar,
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: _filas.length + 1,
              itemBuilder: (context, i) {
                if (i == _filas.length) {
                  if (_error != null) return Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center));
                  if (_cargando || _hayMas) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                  if (_filas.isNotEmpty) return const SizedBox.shrink(); // al final de la lista no va texto
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_busqueda.isEmpty ? 'No hay compras ni gastos por pagar.' : 'Ninguna compra o gasto por pagar con esa búsqueda.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
                  );
                }
                final c = _filas[i];
                return Card(
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: Text('${c['titulo'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text([
                      '${c['detalle'] ?? ''}',
                      _fechaLarga(c['fecha']),
                      if (c['en_parte'] == true) 'pagado en parte, total ${_soles(c['total'])}',
                    ].where((t) => t.isNotEmpty).join(' · ')),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_soles(c['debe']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Icon(Icons.chevron_right, color: Colors.grey.shade600),
                    ]),
                    onTap: () => Navigator.of(context).pop(c),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Conciliar manualmente, el último paso: lo que pagó el banco, lo que se debe y la diferencia, y qué pasa con ella.
/// Pagado va elegido (General Manager, 15 dic 2026: pagado sin importar la diferencia). Vuelve con true si se concilió.
class _ConciliarManualScreen extends StatefulWidget {
  const _ConciliarManualScreen({required this.id, required this.movimiento, required this.elegido});
  final int id;
  final Map<String, dynamic> movimiento;
  final Map<String, dynamic> elegido;

  @override
  State<_ConciliarManualScreen> createState() => _ConciliarManualScreenState();
}

class _ConciliarManualScreenState extends State<_ConciliarManualScreen> {
  late final List<String> _cierres = ((widget.elegido['cierres'] as List?) ?? const ['pagado']).map((e) => '$e').toList();
  late String _cierre = _cierres.first;
  // La misma clave en cada intento: si la señal se corta, no se paga dos veces.
  final _clave = AdministracionService.nuevaClave('conciliar');
  bool _guardando = false;
  String? _error;

  Future<void> _guardar() async {
    final c = widget.elegido;
    setState(() {
      _guardando = true;
      _error = null;
    });
    final r = await AdministracionService.conciliarManual(widget.id, '${c['tipo']}', '${c['ref']}',
        cierre: _cierre, debe: num.tryParse('${c['debe']}') ?? 0, clave: _clave);
    if (!mounted) return;
    if (!r.isSuccess) {
      setState(() {
        _guardando = false;
        _error = r.error ?? 'No se guardó';
      });
      return;
    }
    final pendiente = num.tryParse('${r.data?['pendiente']}') ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.data?['aviso'] != null
            ? '${r.data!['aviso']}'
            : pendiente > 0
                ? 'Conciliado ✓ ${_soles(pendiente)} quedan por pagar'
                : 'Conciliado ✓ Quedó pagado')));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.elegido;
    final compra = c['tipo'] == 'compra';
    final diferencia = num.tryParse('${c['diferencia']}') ?? 0;
    final dif = _soles(diferencia.abs());
    final datos = <(String, String)>[
      ('El banco pagó', _soles(c['banco'])),
      ('Fecha del banco', _fechaLarga(widget.movimiento['fecha'])),
      (compra ? 'Compra' : 'Gasto', ['${c['titulo']}'.replaceFirst(RegExp(r'^(Compra|Gasto) · '), ''), '${c['detalle']}'].join(' · ')),
      (c['en_parte'] == true ? 'Falta pagar' : 'Monto registrado', _soles(c['debe'])),
      ('Diferencia', diferencia == 0 ? 'Ninguna' : diferencia > 0 ? 'El banco pagó $dif menos' : 'El banco pagó $dif más'),
    ];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('Conciliar manualmente'),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (final d in datos)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 130, child: Text(d.$1, style: TextStyle(color: Colors.grey.shade700))),
              Expanded(child: Text(d.$2, style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
        if (_cierres.length > 1) ...[
          const SizedBox(height: 20),
          Text('¿Qué hacemos con $dif?', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final x in _cierres)
              ChoiceChip(
                label: Text(x == 'pagado' ? 'Marcar pagado' : 'Todavía se debe'),
                selected: _cierre == x,
                onSelected: _guardando ? null : (_) => setState(() => _cierre = x),
              ),
          ]),
        ],
        const SizedBox(height: 12),
        Text(
            _cierre == 'pendiente'
                ? '${compra ? 'La compra' : 'El gasto'} queda pagad${compra ? 'a' : 'o'} en parte: faltan $dif por pagar.'
                : diferencia == 0
                    ? '${compra ? 'La compra queda pagada' : 'El gasto queda pagado'}.'
                    : '${compra ? 'La compra queda pagada' : 'El gasto queda pagado'}. La diferencia se anota en el movimiento.',
            style: TextStyle(color: Colors.grey.shade700)),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: Colors.red.shade700))),
            ElevatedButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: const Icon(Icons.link),
              label: Text(_guardando ? 'Conciliando…' : 'Conciliar'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// La foto de un pago para conciliar (General Manager, 5 nov 2026): Ver evidencia (n) del gasto, compra o adelanto.
/// Sin foto lo dice, sin parecer botón. Los comprobantes de un pedido de la tienda se ven en _PagoPedido.
class _Evidencia extends StatelessWidget {
  const _Evidencia({required this.evidencia, required this.titulo});
  final Map<String, dynamic> evidencia;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final n = (evidencia['n'] as num?)?.toInt() ?? 0;
    final botones = <Widget>[
      if (n > 0)
        OutlinedButton.icon(
          onPressed: () => _abrirPantalla<void>(context, _EvidenciasScreen(tipo: '${evidencia['tipo']}', id: '${evidencia['id']}', titulo: titulo)),
          icon: const Icon(Icons.photo_library_outlined),
          label: Text('Ver evidencia ($n)'),
        ),
    ];
    if (botones.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('Sin foto del pago', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 8, children: botones));
  }
}

/// La parte de Pago de un pedido con el mismo diseño que el detalle del pedido (General Manager, 5 nov 2026: "just
/// re-use this design, it is more understandable"): SeccionPagoWidget sólo para ver, con el pedido como lo trae la
/// pestaña Pedidos. Si el servidor no pudo traerlo, el resumen de la base (_PagoPedido).
class _PagoDelPedido extends StatelessWidget {
  const _PagoDelPedido({required this.pedidoApp, required this.seccion, required this.fechaBanco});
  final Map<String, dynamic> pedidoApp;
  final Map<String, dynamic> seccion;
  final dynamic fechaBanco;

  @override
  Widget build(BuildContext context) {
    if (pedidoApp.isEmpty) return _PagoPedido(seccion: seccion, fechaBanco: fechaBanco);
    final vistas = <String>{};
    final evidencias = _lista(pedidoApp['evidencias']).where((e) => vistas.add('${e['url'] ?? ''}')).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SeccionPagoWidget(
        pedido: pedidoApp,
        estadoPago: EstadoPagoHelper.determinarEstadoPago(pedidoApp),
        montoPagado: ((pedidoApp['montoPagado'] ?? 0) as num).toDouble(),
        pagos: _lista(pedidoApp['pagos']),
        evidencias: evidencias,
        actualizando: false,
        subiendoEvidencia: false,
        onCambiarEstadoPago: (_, {monto, esNuevoPago}) {},
        onAgregarComprobante: (_, {paymentId}) async {},
        soloLectura: true,
      ),
    );
  }
}

/// La parte de Pago de un pedido de la tienda, dentro del detalle de la línea del banco (General Manager, 5 nov 2026:
/// "show the image of the comprobante, I don't want to go to another link", y luego toda la parte de Pago del pedido):
/// total, pagado y lo que debe; cada pago registrado con su monto y su día, y sus comprobantes como imagen, con el día
/// en que se subieron y si están verificados. El pago del mismo monto a 7 días del banco se marca "este pago".
class _PagoPedido extends StatelessWidget {
  const _PagoPedido({required this.seccion, required this.fechaBanco});
  final Map<String, dynamic> seccion;
  final dynamic fechaBanco;

  bool _esEste(Map<String, dynamic> p) {
    final a = DateTime.tryParse('${p['fecha'] ?? ''}');
    final b = DateTime.tryParse('${fechaBanco ?? ''}');
    return p['coincide'] == true && a != null && b != null && a.difference(b).inDays.abs() <= 7;
  }

  void _verImagen(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: Stack(children: [
          InteractiveViewer(child: Image.network(url, fit: BoxFit.contain)),
          Positioned(
            top: 4,
            right: 4,
            child: IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(d)),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pagos = _lista(seccion['pagos']);
    final gris = TextStyle(fontSize: 13, color: Colors.grey.shade700);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            [
              if (seccion['total'] != null) 'Total ${_soles(seccion['total'])}',
              'Pagado ${_soles(seccion['pagado'])}',
              if (seccion['debe'] != null) 'Debe ${_soles(seccion['debe'])}',
            ].join(' · '),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        if (pagos.isEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Sin pagos registrados en el pedido', style: gris)),
        for (final p in pagos) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('Pago de ${_soles(p['monto'])} · ${_fechaLarga(p['fecha'])}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            if (_esEste(p)) Text('este pago', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.green.shade700)),
          ]),
          if (_lista(p['comprobantes']).isEmpty) Text('Sin comprobante', style: gris),
          for (final c in _lista(p['comprobantes'])) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () => _verImagen(context, '${c['url']}'),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  '${c['url']}',
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  cacheWidth: _anchoMiniatura(context, 1),
                  loadingBuilder: (_, child, progreso) =>
                      progreso == null ? child : const SizedBox(height: 220, child: Center(child: CircularProgressIndicator())),
                  errorBuilder: (_, __, ___) => Container(
                    height: 60,
                    alignment: Alignment.center,
                    color: Colors.grey.shade100,
                    child: Text('No se pudo cargar la imagen', style: gris),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
                [
                  'Subido el ${_fechaLarga(c['subido'])}',
                  c['verificado'] == true
                      ? 'verificado${c['monto_verificado'] != null ? ' ${_soles(c['monto_verificado'])}' : ''}'
                      : 'sin verificar',
                  if (c['operacion'] != null) 'operación ${c['operacion']}',
                ].join(' · '),
                style: gris),
          ],
        ],
      ]),
    );
  }
}

/// Un pago de la app en Movimientos (General Manager, 5 nov 2026): sus datos, su estado frente al banco y su foto; si
/// el banco todavía no lo trae, Agregar número de operación (opcional: los formularios nunca lo piden), que lo cruza
/// con la línea del banco que tenga ese número. Avisa con onCambio si algo cambió (Movimientos se recarga al volver).
class _PagoDetalleScreen extends StatefulWidget {
  const _PagoDetalleScreen({required this.id, required this.onCambio});
  final String id;
  final VoidCallback onCambio;

  @override
  State<_PagoDetalleScreen> createState() => _PagoDetalleScreenState();
}

class _PagoDetalleScreenState extends State<_PagoDetalleScreen> {
  Map<String, dynamic>? _p;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final r = await AdministracionService.pago(widget.id);
    if (!mounted) return;
    setState(() {
      if (r.isSuccess) {
        _p = _mapa(r.data!['pago']);
      } else {
        _error = r.error;
      }
    });
  }

  Future<void> _agregarOperacion() async {
    final operacion = await showDialog<String>(context: context, builder: (_) => const _OperacionDialog());
    if (operacion == null || !mounted) return;
    final r = await AdministracionService.operacionPago(widget.id, operacion, clave: AdministracionService.nuevaClave('operacion'));
    if (!mounted) return;
    final conciliado = r.isSuccess && r.data!['conciliado'] == true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(!r.isSuccess
            ? (r.error ?? 'No se guardó')
            : conciliado
                ? 'Conciliado ✓ con la línea del banco de ese número'
                : 'Guardado ✓ se conciliará cuando el archivo del banco traiga ese número')));
    if (r.isSuccess) {
      widget.onCambio();
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
        appBar: AppBar(title: Text(p == null ? 'Pago' : '${p['tipo'] ?? 'Pago'} · ${_fechaCorta(p['fecha'])}')),
        body: p == null
            ? Center(
                child: _error != null
                    ? Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center))
                    : const CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    for (final d in <(String, String?)>[
                      ('Estado', p['estado']?.toString()),
                      ('Monto', '${(num.tryParse('${p['monto']}') ?? 0) > 0 ? '+' : '−'}${_soles((num.tryParse('${p['monto']}') ?? 0).abs())}'),
                      ('Fecha', _fechaLarga(p['fecha'])),
                      ('Para', (p['quien'] ?? p['categoria'])?.toString()),
                      ('Descripción', p['descripcion']?.toString()),
                      ('Cómo', p['metodo'] == null ? null : (_metodosPago[p['metodo']] ?? '${p['metodo']}')),
                      ('Cuenta', p['cuenta']?.toString()),
                      ('Operación', p['operacion']?.toString()),
                      ('Nota', p['nota']?.toString()),
                      ('Registró', p['por']?.toString()),
                      ('Código', '${p['id']}'),
                    ].where((d) => d.$2 != null && d.$2!.isNotEmpty))
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 120, child: Text(d.$1, style: TextStyle(color: Colors.grey.shade700))),
                          Expanded(child: Text(d.$2!, style: const TextStyle(fontWeight: FontWeight.w600))),
                        ]),
                      ),
                  ]),
                ),
                // Fotos del pago (General Manager, 19 nov 2026): se ven aquí y se agregan aquí, en lo que el pago pagó.
                if (_mapa(p['evidencia'])['id'] != null) ...[
                  const SizedBox(height: 16),
                  _Acciones(acciones: [
                    (
                      Icons.add_a_photo_outlined,
                      'Agregar foto',
                      () async {
                        final ev = _mapa(p['evidencia']);
                        if (await _subirEvidencia(context, '${ev['tipo']}', '${ev['id']}') && mounted) {
                          widget.onCambio();
                          _cargar();
                        }
                      }
                    ),
                  ]),
                  const SizedBox(height: 12),
                  _EvidenciaEnDetalle(
                      key: ValueKey('pago-fotos-${_mapa(p['evidencia'])['n']}'), tipo: '${_mapa(p['evidencia'])['tipo']}', id: '${_mapa(p['evidencia'])['id']}'),
                ] else
                  _Evidencia(evidencia: _mapa(p['evidencia']), titulo: '${p['tipo'] ?? 'Pago'} · ${p['id']}'),
                if (p['puede_operacion'] == true) ...[
                  const SizedBox(height: 20),
                  _Acciones(acciones: [(Icons.tag, p['operacion'] == null ? 'Agregar número de operación' : 'Cambiar número de operación', _agregarOperacion)]),
                ],
              ]),
    );
  }
}

/// El número de operación, como lo muestra el banco (sólo números; los ceros de adelante no importan).
class _OperacionDialog extends StatefulWidget {
  const _OperacionDialog();

  @override
  State<_OperacionDialog> createState() => _OperacionDialogState();
}

class _OperacionDialogState extends State<_OperacionDialog> {
  final _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _guardar() {
    final t = _c.text.trim();
    if (!RegExp(r'\d').hasMatch(t)) {
      setState(() => _error = 'Escribe el número de operación del banco.');
      return;
    }
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Número de operación'),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _guardar(),
        decoration: InputDecoration(labelText: 'Como lo muestra el banco', errorText: _error),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ElevatedButton(onPressed: _guardar, child: const Text('Guardar')),
      ],
    );
  }
}

/// Cerrar lote (General Manager, 4 nov 2026, tras la reunión de lotes): sólo después del conteo. El lote se cierra
/// (archivado, nunca borrado) sólo si el conteo encontró 0 kg; los kilos que mostraba quedan escritos con el motivo.
class _CerrarLoteDialog extends StatefulWidget {
  const _CerrarLoteDialog({required this.lote});
  final Map<String, dynamic> lote;

  @override
  State<_CerrarLoteDialog> createState() => _CerrarLoteDialogState();
}

class _CerrarLoteDialogState extends State<_CerrarLoteDialog> {
  final _contados = TextEditingController();
  final _motivo = TextEditingController();
  final _clave = AdministracionService.nuevaClave('cerrarLote');
  String? _error;
  bool _guardando = false;

  @override
  void dispose() {
    _contados.dispose();
    _motivo.dispose();
    super.dispose();
  }

  Future<void> _cerrar() async {
    final kg = num.tryParse(_contados.text.trim().replaceAll(',', '.'));
    if (kg == null) return setState(() => _error = 'Escribe los kilos que encontró el conteo.');
    if (kg > 0) return setState(() => _error = 'El conteo encontró café: el lote no se cierra. Tuéstalo primero.');
    if (_motivo.text.trim().isEmpty) return setState(() => _error = 'Escribe por qué se cierra.');
    setState(() {
      _guardando = true;
      _error = null;
    });
    final r = await AdministracionService.cerrarLote('${widget.lote['id']}', kg, _motivo.text.trim(), clave: _clave);
    if (!mounted) return;
    if (r.isSuccess) return Navigator.pop(context, true);
    setState(() {
      _guardando = false;
      _error = r.error ?? 'No se cerró.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final lote = widget.lote;
    return AlertDialog(
      title: Text('¿Cerrar el lote ${lote['codigo']}?'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('La app muestra ${_kg(lote['kg_ahora'])}. Ciérralo sólo después de pesar los sacos: si el conteo encontró 0 kg.'),
          const SizedBox(height: 12),
          TextField(
            controller: _contados,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Kilos que encontró el conteo', suffixText: 'kg', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16), // campos separados, nunca pegados (General Manager, 4 nov 2026)
          TextField(
            controller: _motivo,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Motivo', hintText: 'Conteo del 5 nov: sin sacos', border: OutlineInputBorder()),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        ]),
      ),
      actions: [
        TextButton(onPressed: _guardando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
        ElevatedButton(onPressed: _guardando ? null : _cerrar, child: Text(_guardando ? 'Cerrando…' : 'Cerrar lote')),
      ],
    );
  }
}

/// Nombre de un producto con su café tostado disponible a la derecha (información, no botón).
class _NombreProducto extends StatelessWidget {
  const _NombreProducto({required this.nombre});
  final String nombre;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
        child: Row(children: [
          Expanded(child: Text(nombre, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700), maxLines: 2)),
        ]),
      );
}

/// Un lote verde en su ficha: código, variedad y cosecha, kilos que quedan de los que entraron, barra y %.
class _FilaLote extends StatelessWidget {
  const _FilaLote({required this.lote, this.onTap});
  final Map<String, dynamic> lote;
  final VoidCallback? onTap; // abre el detalle del lote: ficha blanca con flecha

  @override
  Widget build(BuildContext context) {
    final ahora = (lote['kg_ahora'] as num?)?.toDouble() ?? 0;
    final inicial = (lote['kg_inicial'] as num?)?.toDouble() ?? 0;
    final detalle = [if (lote['variedad'] != null) '${lote['variedad']}', if (lote['cosecha'] != null) 'Cosecha ${lote['cosecha']}'];
    final fila = Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _Insignia('${lote['codigo']}'),
              const SizedBox(width: 10),
              Expanded(
                child: Text(detalle.isEmpty ? 'Café verde' : detalle.join(' · '),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
            // El producto que usa este lote, y si es el lote del Blend (General Manager, 4 nov 2026).
            if (lote['producto'] != null || lote['crece'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    [if (lote['producto'] != null) '${lote['producto']}', if (lote['crece'] == true) 'lote del Blend: crece con café pilado'].join(' · '),
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            // Cada compra del Blend suma sola un estimado de verde al lote: 80% del pergamino (General Manager, 4 nov 2026).
            if (lote['compras_n'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                    '${lote['compras_n']} ${lote['compras_n'] == 1 ? 'compra' : 'compras'} · ${_kg(lote['estimado_kg'])} de verde estimado',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              ),
            // Los sacos en dibujo (General Manager, 6 nov 2026, con Producción y Logística): uno por cada 69 kg y el último
            // a medio llenar; los kilos siguen siendo el registro. Es información: sin caja ni color de botón.
            const SizedBox(height: 8),
            _Sacos(kg: ahora),
            const SizedBox(height: 4),
            Text.rich(TextSpan(children: [
              TextSpan(text: _textoSacos(ahora), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              TextSpan(text: ' · ${_kg(ahora)} de ${_kg(inicial)}', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
            ])),
          ]),
        ),
        if (onTap != null) Icon(Icons.chevron_right, color: Colors.grey.shade600),
      ]);
    // Sin acción: sólo información, sin caja blanca y una línea fina debajo. Con acción (abre el detalle): ficha blanca
    // con flecha, como las demás filas que se tocan.
    if (onTap == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade200))),
        child: fila,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.grey.shade300)),
            child: fila,
          ),
        ),
      ),
    );
  }
}

/// Un saco de café verde pesa 69 kg (General Manager, 6 nov 2026; lo propusieron Producción y Logística).
const kgPorSaco = 69.0;

/// Las bolsas de un lote tostado y, debajo, "28 bolsas + 4 kg · 340 kg". En negativo, sólo los kilos.
class _BolsasTostado extends StatelessWidget {
  const _BolsasTostado({required this.kg});
  final double kg;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Sacos(kg: kg, bolsas: true),
        if (kg > 0) const SizedBox(height: 4),
        Text.rich(TextSpan(children: [
          TextSpan(text: _textoBolsas(kg), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          if (kg > 0) TextSpan(text: ' · ${_kg(kg)}', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
        ])),
      ]);
}

/// Los sacos de una compra (69 kg, pergamino o cereza: General Manager, 6 nov 2026) y "1 saco + 31 kg" debajo.
class _SacosCompra extends StatelessWidget {
  const _SacosCompra({required this.kg});
  final double kg;

  @override
  Widget build(BuildContext context) => kg <= 0
      ? const SizedBox.shrink()
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Sacos(kg: kg),
          const SizedBox(height: 2),
          Text(_textoSacos(kg), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ]);
}

/// Una bolsa de café tostado pesa 12 kg (General Manager, 6 nov 2026: "the same with tostado, bolsas de 12 kg").
const kgPorBolsa = 12.0;

/// "8 sacos + 36 kg": los sacos llenos y lo suelto, nunca redondeado hacia arriba (esconde café que no hay).
String _textoSacos(double kg) => _textoUnidades(kg, kgPorSaco, 'saco', 'sacos');

/// "3 bolsas + 4 kg" para el café tostado. Un lote tostado puede quedar en negativo: entonces sólo los kilos.
String _textoBolsas(double kg) => kg < 0 ? _kg(kg) : _textoUnidades(kg, kgPorBolsa, 'bolsa', 'bolsas');

String _textoUnidades(double kg, double porUnidad, String una, String varias) {
  if (kg <= 0) return 'Sin café';
  final llenos = (kg / porUnidad).floor();
  final suelto = (kg - llenos * porUnidad).round();
  final unidades = '$llenos ${llenos == 1 ? una : varias}';
  if (llenos == 0) return _kg(kg);
  return suelto > 0 ? '$unidades + $suelto kg' : unidades;
}

/// Los sacos dibujados: uno lleno por cada 69 kg y el último lleno en parte; todos, sin resumir con "+N" (General
/// Manager, 6 nov 2026: el dibujo representa toda la cantidad). Con [bolsas], lo mismo con las bolsas de 12 kg.
class _Sacos extends StatelessWidget {
  const _Sacos({required this.kg, this.bolsas = false});
  final double kg;
  final bool bolsas;

  @override
  Widget build(BuildContext context) {
    if (kg <= 0) return const SizedBox.shrink();
    final porUnidad = bolsas ? kgPorBolsa : kgPorSaco;
    final llenos = (kg / porUnidad).floor();
    final parte = (kg - llenos * porUnidad) / porUnidad;
    Widget una(double lleno) => _Saco(lleno: lleno, bolsa: bolsas);
    return Semantics(
      label: bolsas ? _textoBolsas(kg) : _textoSacos(kg),
      excludeSemantics: true,
      child: Wrap(spacing: 2, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.end, children: [
        for (var i = 0; i < llenos; i++) una(1),
        if (parte >= 0.01) una(parte),
      ]),
    );
  }
}

class _Saco extends StatelessWidget {
  const _Saco({required this.lleno, this.bolsa = false});
  final double lleno; // 0 a 1: cuánto del saco tiene café
  final bool bolsa;

  @override
  Widget build(BuildContext context) => bolsa
      ? SizedBox(width: 20, height: 30, child: CustomPaint(painter: _PintorBolsa(lleno)))
      // Los sacos de café verde más grandes que las bolsas de tostado, para distinguirlos (General Manager, 6 nov 2026).
      : SizedBox(width: 30, height: 46, child: CustomPaint(painter: _PintorSaco(lleno)));
}

/// Una bolsa de café tostado: bolsa de pie con el borde de arriba doblado, café marrón que la llena desde abajo.
class _PintorBolsa extends CustomPainter {
  _PintorBolsa(this.lleno);
  final double lleno;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cuerpo = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.12, h * 0.18, w * 0.76, h * 0.8), const Radius.circular(3));
    canvas.save();
    final alto = cuerpo.height * lleno.clamp(0.0, 1.0);
    canvas.clipRect(Rect.fromLTWH(0, cuerpo.bottom - alto, w, alto + 1));
    canvas.drawRRect(cuerpo, Paint()..color = const Color(0xFFA0522D));
    canvas.restore();
    final borde = Paint()
      ..color = const Color(0xFF633806)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(cuerpo, borde);
    // El borde doblado de arriba.
    canvas.drawRect(Rect.fromLTWH(w * 0.12, h * 0.04, w * 0.76, h * 0.14), Paint()..color = const Color(0xFFFAC775));
    canvas.drawRect(Rect.fromLTWH(w * 0.12, h * 0.04, w * 0.76, h * 0.14), borde);
    // Un grano tostado en las bolsas con café.
    if (lleno > 0.4) {
      canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.5, h * 0.62), width: w * 0.3, height: w * 0.22),
          Paint()..color = const Color(0xFFFAC775));
    }
  }

  @override
  bool shouldRepaint(_PintorBolsa old) => old.lleno != lleno;
}

class _PintorSaco extends CustomPainter {
  _PintorSaco(this.lleno);
  final double lleno;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cuerpo = Path()
      ..moveTo(w * 0.2, h * 0.22)
      ..quadraticBezierTo(w * 0.08, h * 0.58, w * 0.14, h * 0.88)
      ..quadraticBezierTo(w * 0.16, h * 0.98, w * 0.34, h * 0.98)
      ..lineTo(w * 0.66, h * 0.98)
      ..quadraticBezierTo(w * 0.84, h * 0.98, w * 0.86, h * 0.88)
      ..quadraticBezierTo(w * 0.92, h * 0.58, w * 0.8, h * 0.22)
      ..close();
    // El café que hay: el saco se llena desde abajo.
    canvas.save();
    final alto = (h * 0.78) * lleno.clamp(0.0, 1.0);
    canvas.clipRect(Rect.fromLTWH(0, h * 0.98 - alto, w, alto + 1));
    canvas.drawPath(cuerpo, Paint()..color = const Color(0xFFFAC775));
    canvas.restore();
    final borde = Paint()
      ..color = const Color(0xFFBA7517)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(cuerpo, borde);
    // La boca amarrada.
    canvas.drawPath(
        Path()
          ..moveTo(w * 0.28, h * 0.22)
          ..lineTo(w * 0.36, h * 0.06)
          ..lineTo(w * 0.64, h * 0.06)
          ..lineTo(w * 0.72, h * 0.22),
        borde);
    canvas.drawLine(Offset(w * 0.22, h * 0.22), Offset(w * 0.78, h * 0.22), Paint()
      ..color = const Color(0xFF854F0B)
      ..strokeWidth = 1.6);
    // Un grano verde en los sacos con café.
    if (lleno > 0.4) canvas.drawCircle(Offset(w * 0.5, h * 0.62), w * 0.12, Paint()..color = const Color(0xFF639922));
  }

  @override
  bool shouldRepaint(_PintorSaco old) => old.lleno != lleno;
}

/// Detalle de un lote verde (General Manager, 4 nov 2026: "add the detail of each lote, and inside put the actions"):
/// sus datos, el producto que lo usa, lo agregado y el cierre, y sus últimos tuestes. Las acciones van aquí, para los
/// dueños: Agregar café al lote (sólo el lote del Blend) y Cerrar lote (sólo un lote que no es el café de un producto).
class _LoteVerdeDetalleScreen extends StatefulWidget {
  const _LoteVerdeDetalleScreen({required this.id, required this.esDueno});
  final String id;
  final bool esDueno;

  @override
  State<_LoteVerdeDetalleScreen> createState() => _LoteVerdeDetalleScreenState();
}

class _LoteVerdeDetalleScreenState extends State<_LoteVerdeDetalleScreen> {
  Map<String, dynamic>? _l;
  String? _error;
  bool _cambio = false;
  // El estado de cuenta llega del servidor de 20 en 20, al acercarse al final (General Manager, 4 nov 2026).
  final _lineas = <Map<String, dynamic>>[];
  Map<String, dynamic> _cuenta = const {};
  bool _hayMas = false;
  bool _cargandoMas = false;
  int _pedido = 0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _cargar();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _masLineas();
    });
  }

  /// La siguiente página del estado de cuenta (o la primera, al cargar).
  Future<void> _masLineas({bool desdeCero = false}) async {
    if (!desdeCero && (_cargandoMas || !_hayMas)) return;
    final pedido = desdeCero ? ++_pedido : _pedido;
    setState(() => _cargandoMas = true);
    final r = await AdministracionService.cuentaLote(widget.id, desde: desdeCero ? 0 : _lineas.length);
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _cargandoMas = false;
      if (!r.isSuccess) {
        _hayMas = false;
        return;
      }
      final c = _mapa(r.data!['cuenta']);
      if (desdeCero) _lineas.clear();
      _lineas.addAll(_lista(c['lineas']));
      _cuenta = c;
      _hayMas = c['hay_mas'] == true;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    _masLineas(desdeCero: true);
    final r = await AdministracionService.loteVerde(widget.id);
    if (!mounted) return;
    setState(() {
      _error = r.isSuccess ? null : (r.error ?? 'No se pudo cargar el lote.');
      if (r.isSuccess) _l = _mapa(r.data!['lote']);
    });
  }

  Future<void> _cerrar(Map<String, dynamic> l) async {
    if (await showDialog<bool>(context: context, builder: (_) => _CerrarLoteDialog(lote: l)) == true) {
      _cambio = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lote ${l['codigo']} cerrado ✓')));
      Navigator.pop(context, true); // un lote cerrado ya no está en Café verde
    }
  }

  Widget _dato(String nombre, String? valor) => valor == null || valor.isEmpty || valor == 'null'
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.grey.shade300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 140, child: Text(nombre, style: TextStyle(color: Colors.grey.shade700))),
            Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        );

  Widget _panel(List<Widget> filas) {
    final visibles = filas.where((w) => w is! SizedBox).toList();
    if (visibles.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(16)),
      child: Column(children: visibles),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    final cuenta = _cuenta;
    final abierto = l != null && l['estado'] == 'available';
    final puedeCerrar = widget.esDueno && abierto && l['crece'] != true && l['producto'] == null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _cambio);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l == null ? 'Lote verde' : 'Lote ${l['codigo']}')),
        body: RefreshIndicator(
          onRefresh: _cargar,
          child: l == null
              ? ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: _error != null ? Text(_error!, textAlign: TextAlign.center) : const Center(child: CircularProgressIndicator()),
                  ),
                ])
              : ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
                  Row(children: [
                    Expanded(
                        child: Text('${l['producto'] ?? 'Sin producto'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                    _Insignia('${l['codigo']}'),
                  ]),
                  if (l['crece'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Lote del Blend: crece con café pilado', style: TextStyle(color: Colors.grey.shade700)),
                    ),
                  if (!abierto) Padding(padding: const EdgeInsets.only(top: 4), child: _Pildora('Cerrado', Colors.grey)),
                  // Las acciones, dentro del detalle (General Manager, 4 nov 2026).
                  // Agregar café al lote ya no hace falta: las compras del Blend suman solas su estimado (4 nov 2026).
                  if (puedeCerrar) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                          onPressed: () => _cerrar(l), icon: const Icon(Icons.inventory_2_outlined), label: const Text('Cerrar lote')),
                    ),
                  ],
                  // El saldo en sacos dibujados, como en la lista (General Manager, 6 nov 2026).
                  Builder(builder: (_) {
                    final saldo = num.tryParse('${cuenta['saldo'] ?? l['kg_ahora']}')?.toDouble() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _Sacos(kg: saldo),
                        const SizedBox(height: 4),
                        Text(_textoSacos(saldo), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      ]),
                    );
                  }),
                  _panel([
                    // Como un estado de cuenta (General Manager, 4 nov 2026): el saldo es el café verde de ahora.
                    _dato('Saldo', _kg(cuenta['saldo'] ?? l['kg_ahora'])),
                    _dato('Entradas', cuenta['entradas'] == null ? null : '+${_kg(cuenta['entradas'])}'),
                    _dato('Salidas', cuenta['salidas'] == null ? null : '−${_kg(cuenta['salidas'])}'),
                    _dato('Variedad', l['variedad']?.toString()),
                    _dato('Cosecha', l['cosecha']?.toString()),
                    _dato('Origen', l['origen']?.toString()),
                    _dato('Llegó', l['llego'] == null ? null : _fechaLarga(l['llego'])),
                  ]),
                  // Una sola lista, el estado de lote, como un estado de cuenta (General Manager, 4 nov 2026): las compras suman (+) y los tuestes,
                  // las ventas de verde y el cierre restan (−), con el saldo después de cada línea; lo más nuevo arriba.
                  _encabezado('Estado de lote', cuenta['total'] == null ? '' : '${cuenta['total']}'), // antes "Estado de cuenta" (4 nov 2026)
                  if (_lineas.isEmpty && !_cargandoMas) _vacio('Este lote todavía no tiene movimientos.'),
                  for (final m in _lineas) _LineaCuenta(linea: m),
                  // Sin texto al final de la lista: sólo la carga mientras llega la siguiente página.
                  if (_cargandoMas) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                  const SizedBox(height: 24),
                ]),
        ),
      ),
    );
  }
}

/// Finalizar tueste: cuántos kilos de café tostado salieron, y notas.
/// Un tueste en marcha (General Manager, 5 nov 2026): el producto, el lote y los kilos de verde, y un contador que corre
/// cada segundo desde que se inició, con Finalizar al lado. El contador es información; sólo Finalizar es un botón.
class _ContadorTueste extends StatefulWidget {
  const _ContadorTueste({required this.tueste, required this.onFinalizar});
  final Map<String, dynamic> tueste;
  final VoidCallback onFinalizar;

  @override
  State<_ContadorTueste> createState() => _ContadorTuesteState();
}

class _ContadorTuesteState extends State<_ContadorTueste> {
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  static String _duracion(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tueste;
    final inicio = DateTime.tryParse('${t['fecha'] ?? ''}')?.toLocal();
    final pasado = inicio == null ? Duration.zero : DateTime.now().difference(inicio);
    final hora = inicio == null ? null : '${inicio.hour.toString().padLeft(2, '0')}:${inicio.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.deepOrange.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.deepOrange.shade200),
      ),
      child: Row(children: [
        Icon(Icons.local_fire_department, color: Colors.deepOrange.shade700, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(['Tostando', if (t['producto'] != null) '${t['producto']}'].join(' · '),
                style: TextStyle(fontWeight: FontWeight.w700, color: Colors.deepOrange.shade900), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text([if (t['lote'] != null) '${t['lote']}', '${_kg(t['kg_verde'])} verde', if (hora != null) 'desde $hora'].join(' · '),
                style: TextStyle(fontSize: 13, color: Colors.grey.shade800), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_duracion(pasado.isNegative ? Duration.zero : pasado),
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.deepOrange.shade800,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        ),
        ElevatedButton(onPressed: widget.onFinalizar, child: const Text('Finalizar')),
      ]),
    );
  }
}

class _FinalizarTueste extends StatefulWidget {
  const _FinalizarTueste({required this.tueste});
  final Map<String, dynamic> tueste;

  @override
  State<_FinalizarTueste> createState() => _FinalizarTuesteState();
}

class _FinalizarTuesteState extends State<_FinalizarTueste> {
  final _kgCtrl = TextEditingController();
  final _notasCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _kgCtrl.dispose();
    _notasCtrl.dispose();
    super.dispose();
  }

  void _guardar() {
    final kg = _numero(_kgCtrl.text);
    final verde = (widget.tueste['kg_verde'] as num?)?.toDouble();
    if (kg == null || kg <= 0) return setState(() => _error = 'Escribe los kilos de café tostado.');
    if (verde != null && kg > verde) return setState(() => _error = 'No puede salir más que el café verde (${_kg(verde)}).');
    Navigator.pop(context, (kg, _notasCtrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Finalizar tueste'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Lote ${widget.tueste['lote'] ?? ''} · entraron ${_kg(widget.tueste['kg_verde'])} de café verde'),
        const SizedBox(height: 12),
        TextField(
          controller: _kgCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Kilos de café tostado', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16), // campos separados, nunca pegados (General Manager, 4 nov 2026)
        TextField(controller: _notasCtrl, decoration: const InputDecoration(labelText: 'Notas (opcional)', border: OutlineInputBorder())),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        ElevatedButton(onPressed: _guardar, child: const Text('Finalizar tueste')),
      ],
    );
  }
}

/// "1,000.50", "1000,50" y "1000.5" valen lo mismo.
double? _numero(String texto) {
  var t = texto.trim().replaceAll(' ', '');
  if (t.contains(',') && t.contains('.')) {
    t = t.lastIndexOf(',') > t.lastIndexOf('.') ? t.replaceAll('.', '').replaceAll(',', '.') : t.replaceAll(',', '');
  } else {
    t = t.replaceAll(',', '.');
  }
  return double.tryParse(t);
}

/// Elegir el producto que sale del tueste: buscar por nombre, de 20 en 20, X para cerrar sin elegir.
class _ElegirProducto extends StatefulWidget {
  const _ElegirProducto();

  @override
  State<_ElegirProducto> createState() => _ElegirProductoState();
}

class _ElegirProductoState extends State<_ElegirProducto> {
  static const _porPagina = 20;
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _productos = [];
  String _busqueda = '';
  int _pagina = 0;
  bool _cargando = false;
  bool _hayMas = true;
  String? _error;
  int _pedido = 0;
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) _cargarMas();
    });
    _cargarMas();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _busqueda = texto.trim();
        _productos.clear();
        _pagina = 0;
        _hayMas = true;
        _error = null;
        _cargando = false;
        _pedido++;
      });
      _cargarMas();
    });
  }

  Future<void> _cargarMas() async {
    if (_cargando || !_hayMas) return;
    final pedido = _pedido;
    setState(() => _cargando = true);
    final r = await ApiService.getProductos(buscar: _busqueda.isEmpty ? null : _busqueda, pagina: _pagina + 1, limite: _porPagina);
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _cargando = false;
      if (r.isSuccess && r.data != null) {
        _productos.addAll(r.data!.productos);
        _pagina++;
        _hayMas = r.data!.hayMas;
      } else {
        _error = r.error ?? 'No se pudieron cargar los productos.';
        _hayMas = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('¿Qué café vas a tostar?'),
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar producto', border: OutlineInputBorder()),
              textInputAction: TextInputAction.search,
              onChanged: _buscar,
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: _productos.length + 1,
              itemBuilder: (context, i) {
                if (i == _productos.length) {
                  if (_error != null) return Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center));
                  if (_cargando || _hayMas) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_productos.isEmpty ? 'Ningún producto con ese nombre' : '',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
                  );
                }
                final p = _productos[i];
                return ListTile(
                  title: Text('${p['nombre'] ?? ''}'),
                  subtitle: p['estado'] != null ? Text('${p['estado']}', maxLines: 1) : null,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).pop(p),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Para las pruebas: abre el detalle de un gasto de un área.
@visibleForTesting
Future<void> abrirDetalleGastoParaPruebas(BuildContext context, Map<String, dynamic> gasto, {bool esDueno = true}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _GastoDetalleScreen(gasto: gasto, esDueno: esDueno)));

// ─── Personal ────────────────────────────────────────────────────────────────

/// Personal (General Manager, 1 dic 2026: "please build the section of Personal to configure"; sólo dueños): quienes
/// trabajan en la empresa con su sueldo de cada mes. Desde su día de pago, el sueldo espera en Finanzas (como el pago
/// mensual de la contadora). Registrar personal pide nombre, sueldo, día, DNI, teléfono y la cuenta; cada persona abre
/// el detalle de proveedor, donde se cambian sus datos, su cuenta, su sueldo y su día, o se deja de pagar.
class _PersonalScreen extends StatefulWidget {
  const _PersonalScreen();

  @override
  State<_PersonalScreen> createState() => _PersonalScreenState();
}

class _PersonalScreenState extends _ProcesoState<_PersonalScreen> {
  @override
  String get clave => 'personal';

  static const _porPagina = 20;
  final List<Map<String, dynamic>> _lista = [];
  String _busqueda = '';
  bool _cargandoLista = false;
  bool _hayMas = true;
  int? _total;
  String? _errorLista;
  int _pedido = 0; // descarta respuestas viejas si la búsqueda cambió
  Timer? _espera;

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  @override
  Future<void> cargar() async {
    setState(() {
      _lista.clear();
      _hayMas = true;
      _total = null;
      _errorLista = null;
      _cargandoLista = false;
      _pedido++;
    });
    await Future.wait([super.cargar(), _mas()]);
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () {
      _busqueda = texto.trim();
      cargar();
    });
  }

  Future<void> _mas() async {
    if (_cargandoLista || !_hayMas) return;
    final pedido = _pedido;
    setState(() => _cargandoLista = true);
    final r = await AdministracionService.personal(q: _busqueda, desde: _lista.length);
    if (!mounted || pedido != _pedido) return;
    setState(() {
      _cargandoLista = false;
      if (r.isSuccess) {
        _lista.addAll(((r.data!['personal'] as List?) ?? []).map(_mapa));
        _hayMas = r.data!['hayMas'] == true;
        _total = (r.data!['total'] as num?)?.toInt();
      } else {
        _errorLista = r.error;
        _hayMas = false;
      }
    });
  }

  /// Registrar personal: primero quienes del equipo todavía no están en Personal; se elige uno (no se escribe el nombre).
  Future<void> _registrar() async {
    final r = await AdministracionService.personalCandidatos();
    if (!mounted) return;
    final equipo = ((r.data?['equipo'] as List?) ?? []).map(_mapa).toList();
    if (!r.isSuccess || equipo.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(!r.isSuccess
                ? (r.error ?? 'No se pudo cargar el equipo.')
                : 'Todo el equipo ya está en Personal. Para alguien nuevo, primero invítalo (menú → Invitar persona).')));
      return;
    }
    if (await _abrirFormulario(context, 'personal',
            subtitulo: 'Sueldo de cada mes · lo paga Finanzas',
            opciones: {'perfilId': {for (final p in equipo) '${p['id']}': '${p['nombre']}'}}) &&
        mounted) {
      cargar();
    }
  }

  String _iniciales(String nombre) =>
      nombre.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0].toUpperCase()).join();

  /// "Día 5 · Cuenta 1234" o "Día 5 · sin cuenta".
  String _detalle(Map<String, dynamic> p) {
    final numero = '${p['cuenta'] ?? ''}';
    final cuenta = numero.isEmpty
        ? 'sin cuenta'
        : '${_tiposCuenta[p['cuenta_tipo']] ?? 'Cuenta'} ${numero.length > 4 ? '··${numero.substring(numero.length - 4)}' : numero}';
    return [if (p['dia'] != null) 'Día ${p['dia']}', cuenta].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return pantalla('Personal', alFinal: _mas, (d) {
      return [
        _Acciones(acciones: [
          (
            Icons.person_add_alt_1,
            _titulos['personal']!,
            _registrar,
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por nombre', border: OutlineInputBorder()),
            textInputAction: TextInputAction.search,
            onChanged: _buscar,
          ),
        ),
        _encabezado('Personal', _total == null ? '' : '$_total'),
        for (final p in _lista)
          _Ficha(
            inicio: _Insignia(_iniciales('${p['nombre'] ?? ''}'), tono: Colors.teal),
            titulo: '${p['nombre'] ?? 'Sin nombre'}',
            detalle: _detalle(p),
            // El sueldo, pegado a la derecha junto a la flecha (información, no un botón).
            fin: p['sueldo'] == null ? null : Text(_soles(p['sueldo']), style: const TextStyle(fontWeight: FontWeight.w600)),
            // Su detalle: datos, cuenta, sueldo y día; ahí se cambian o se deja de pagar.
            onTap: () async {
              await _abrirPantalla<void>(context, _ProveedorDetalleScreen(id: '${p['id']}'));
              if (mounted) cargar();
            },
          ),
        if (_errorLista != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_errorLista!, textAlign: TextAlign.center))
        else if (_cargandoLista || _hayMas)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else if (_lista.isEmpty)
          _vacio(_busqueda.isEmpty ? 'Todavía no hay personal. Toca Registrar personal.' : 'Nadie con ese nombre.'),
      ];
    });
  }
}
