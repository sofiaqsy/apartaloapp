import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../../services/api_service.dart';
import '../../../../../theme/fincas_tokens.dart';
import '../../../../../widgets/fincas_widgets.dart';

/// Editar entrega (General Manager, 24 Dec 2026): tipo, paquete, agencia de Shalom y costo de envío.
/// The server suggests the 3 nearest agencies and the Shalom price; the person can change everything.
/// Closing (X or swipe) never saves. Returns the server answer when saved.
class EditarEntregaScreen extends StatefulWidget {
  const EditarEntregaScreen({super.key, required this.pedidoId, this.cargar, this.cotizar, this.guardar, this.buscar});

  final String pedidoId;
  // For tests: replace the server calls.
  final Future<ApiResponse<Map<String, dynamic>>> Function(String pedidoId)? cargar;
  final Future<ApiResponse<Map<String, dynamic>>> Function(String pedidoId, Map<String, double?> paquete, {String? agenciaId})? cotizar;
  final Future<ApiResponse<Map<String, dynamic>>> Function({required String pedidoId, required String tipo, String? agenciaId, required double costoEnvio, Map<String, double?> paquete})? guardar;
  final Future<ApiResponse<Map<String, dynamic>>> Function(String q, {int pagina})? buscar;

  @override
  State<EditarEntregaScreen> createState() => _EditarEntregaScreenState();
}

class _EditarEntregaScreenState extends State<EditarEntregaScreen> {
  static const _tipos = {'LOCAL': 'Local', 'NACIONAL': 'Nacional', 'SEDE': 'Recojo en sede'};

  bool _cargando = true;
  String? _errorCarga;
  bool _guardando = false;
  String? _error;

  String _tipo = 'LOCAL';
  List<Map<String, dynamic>> _sugeridas = [];
  Map<String, dynamic>? _agencia;
  // With an agency chosen, only that one shows; the others only after 'Cambiar agencia' (General Manager, 24 Dec 2026).
  bool _eligiendo = false;
  // false: the chosen agency is too small for the package (the server says so; Shalom Pro limits, 24 Dec 2026).
  bool? _agenciaRecibe;
  Map<String, dynamic>? _precio; // {precio, talla, dias, motivo}
  Map<String, dynamic>? _estimado;
  bool _costoEditado = false;

  final _peso = TextEditingController();
  final _largo = TextEditingController();
  final _ancho = TextEditingController();
  final _alto = TextEditingController();
  final _costo = TextEditingController();
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    for (final c in [_peso, _largo, _ancho, _alto]) {
      c.addListener(_paqueteCambio);
    }
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    for (final c in [_peso, _largo, _ancho, _alto, _costo]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _num(dynamic v) {
    final n = (v as num?)?.toDouble();
    if (n == null || n <= 0) return '';
    return n % 1 == 0 ? '${n.toInt()}' : '${double.parse(n.toStringAsFixed(3))}';
  }

  double? _positivo(TextEditingController c) {
    final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
    return (v != null && v > 0) ? v : null;
  }

  Map<String, double?> get _paquete => {
        'pesoKg': _positivo(_peso),
        'cajaLargo': _positivo(_largo),
        'cajaAncho': _positivo(_ancho),
        'cajaAlto': _positivo(_alto),
      };

  Future<void> _cargar() async {
    setState(() { _cargando = true; _errorCarga = null; });
    final r = await (widget.cargar ?? ApiService.getEntrega)(widget.pedidoId);
    if (!mounted) return;
    if (!r.isSuccess || r.data == null) {
      setState(() { _cargando = false; _errorCarga = r.error ?? 'No se pudo cargar la entrega'; });
      return;
    }
    final d = r.data!;
    final actual = Map<String, dynamic>.from(d['actual'] as Map? ?? {});
    final paquete = Map<String, dynamic>.from(d['paquete'] as Map? ?? {});
    final caja = paquete['caja'] is Map ? Map<String, dynamic>.from(paquete['caja'] as Map) : null;
    _sugeridas = ((d['sugeridas'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    _estimado = d['estimado'] is Map ? Map<String, dynamic>.from(d['estimado'] as Map) : null;
    _precio = d['precio'] is Map ? Map<String, dynamic>.from(d['precio'] as Map) : null;
    _tipo = _tipos.containsKey(actual['tipo']) ? actual['tipo'] as String : 'LOCAL';
    final ag = actual['agencia'];
    _agencia = ag is Map && ag['id'] != null ? Map<String, dynamic>.from(ag) : null;
    _agenciaRecibe = _agencia?['recibe'] as bool?;
    _peso.text = _num(paquete['pesoKg']);
    _largo.text = _num(caja?['largo']);
    _ancho.text = _num(caja?['ancho']);
    _alto.text = _num(caja?['alto']);
    final costoActual = (actual['costoEnvio'] as num?)?.toDouble() ?? 0;
    final sugerido = (_precio?['precio'] as num?)?.toDouble();
    // A cost already saved stays; an empty one takes the Shalom suggestion for Nacional.
    _costo.text = costoActual > 0
        ? costoActual.toStringAsFixed(2)
        : (_tipo == 'NACIONAL' && sugerido != null ? sugerido.toStringAsFixed(2) : '0.00');
    _costoEditado = costoActual > 0;
    _espera?.cancel();
    setState(() => _cargando = false);
  }

  void _paqueteCambio() {
    if (_cargando) return;
    setState(() {});
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 600), _cotizar);
  }

  Future<void> _cotizar() async {
    final r = await (widget.cotizar ?? ApiService.cotizarEntrega)(widget.pedidoId, _paquete, agenciaId: _agencia?['id']?.toString());
    if (!mounted || !r.isSuccess) return;
    setState(() {
      final d = r.data!;
      _precio = d['precio'] is Map ? Map<String, dynamic>.from(d['precio'] as Map) : null;
      // The nearest agencies that can receive this package.
      if (d['sugeridas'] is List) {
        _sugeridas = (d['sugeridas'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      if (d.containsKey('agenciaRecibe')) _agenciaRecibe = d['agenciaRecibe'] as bool?;
      if (_agenciaRecibe == false) _eligiendo = true;
      final p = (_precio?['precio'] as num?)?.toDouble();
      if (!_costoEditado && _tipo == 'NACIONAL' && p != null) _costo.text = p.toStringAsFixed(2);
    });
  }

  void _usarSugerido() {
    final p = (_precio?['precio'] as num?)?.toDouble();
    if (p == null) return;
    setState(() { _costo.text = p.toStringAsFixed(2); _costoEditado = false; _error = null; });
  }

  Future<void> _verMas() async {
    final elegida = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => BuscarAgenciaScreen(buscar: widget.buscar, actualId: _agencia?['id']?.toString(), paquete: _paquete)),
    );
    if (elegida != null && mounted) setState(() { _elegir(elegida); });
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    FocusScope.of(context).unfocus();
    final costo = double.tryParse(_costo.text.trim().replaceAll(',', '.'));
    String? err;
    if (_tipo == 'NACIONAL' && _agencia == null) err = 'Elige la agencia de Shalom.';
    if (_tipo == 'NACIONAL' && _agencia != null && _agenciaRecibe == false) err = _noEntra(_agencia!);
    if (costo == null || costo < 0) err ??= 'Escribe el costo de envío (0 si no se cobra).';
    if (err != null) { setState(() => _error = err); return; }
    setState(() { _guardando = true; _error = null; });
    final r = await (widget.guardar ?? ApiService.guardarEntrega)(
      pedidoId: widget.pedidoId,
      tipo: _tipo,
      agenciaId: _tipo == 'NACIONAL' ? _agencia!['id']?.toString() : null,
      costoEnvio: costo!,
      paquete: _paquete,
    );
    if (!mounted) return;
    if (!r.isSuccess) {
      setState(() { _guardando = false; _error = 'No se guardó: ${r.error ?? 'inténtalo de nuevo'}'; });
      return;
    }
    Navigator.of(context).pop(r.data);
  }

  Widget _campo(String etiqueta, TextEditingController c, {String? hint, String? prefijo, ValueChanged<String>? onChanged}) => TextField(
        controller: c,
        enabled: !_guardando,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: onChanged,
        decoration: InputDecoration(labelText: etiqueta, hintText: hint, prefixText: prefijo),
      );

  void _elegir(Map<String, dynamic> a) {
    _agencia = a;
    _agenciaRecibe = a['recibe'] as bool?;
    _eligiendo = false;
    _error = null;
  }

  String _noEntra(Map<String, dynamic> a) {
    final hasta = (a['recibeHasta'] ?? '').toString();
    return '${a['nombre']} recibe ${hasta.isNotEmpty ? hasta : 'paquetes más pequeños'}: el paquete no entra. Elige otra agencia.';
  }

  /// What the agency receives, as plain information.
  Widget? _lineaRecibe(Map<String, dynamic> a) {
    final hasta = (a['recibeHasta'] ?? '').toString();
    if (hasta.isEmpty) return null;
    return Text('Recibe $hasta', style: FincasText.caption);
  }

  Widget _filaAgencia(Map<String, dynamic> a) {
    final elegida = _agencia?['id'] == a['id'];
    final dist = (a['distanciaKm'] as num?)?.toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: FincasSpacing.s),
      child: Material(
        color: FincasColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: elegida ? FincasColors.ink : FincasColors.border, width: elegida ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _guardando ? null : () => setState(() => _elegir(a)),
          child: Padding(
            padding: const EdgeInsets.all(FincasSpacing.m),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(elegida ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: elegida ? FincasColors.ink : FincasColors.textMuted),
                const SizedBox(width: FincasSpacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a['nombre']?.toString() ?? '', style: FincasText.label),
                      Text([a['distrito'], a['departamento']].where((e) => (e ?? '').toString().isNotEmpty).join(', '),
                          style: FincasText.caption),
                      if ((a['direccion'] ?? '').toString().isNotEmpty)
                        Text(a['direccion'].toString(), style: FincasText.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
                      if (_lineaRecibe(a) != null) _lineaRecibe(a)!,
                      if (elegida && _agenciaRecibe == false)
                        Text(_noEntra(a), style: FincasText.caption.copyWith(color: FincasColors.warning)),
                    ],
                  ),
                ),
                if (dist != null) ...[
                  const SizedBox(width: FincasSpacing.s),
                  Text('${dist.toStringAsFixed(1)} km', style: FincasText.caption),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The chosen agency as information (it does nothing when tapped).
  Widget _agenciaElegida(Map<String, dynamic> a) {
    final dist = (a['distanciaKm'] as num?)?.toDouble();
    final lugar = [a['distrito'], a['departamento']].where((e) => (e ?? '').toString().isNotEmpty).join(', ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FincasSpacing.m),
      decoration: BoxDecoration(color: FincasColors.backgroundAlt, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.storefront_outlined, color: FincasColors.textSecondary),
          const SizedBox(width: FincasSpacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a['nombre']?.toString() ?? '', style: FincasText.label),
                if (lugar.isNotEmpty) Text(lugar, style: FincasText.caption),
                if ((a['direccion'] ?? '').toString().isNotEmpty)
                  Text(a['direccion'].toString(), style: FincasText.caption, maxLines: 3, overflow: TextOverflow.ellipsis),
                if ((a['horario'] ?? '').toString().isNotEmpty) Text(a['horario'].toString(), style: FincasText.caption),
                if (_lineaRecibe(a) != null) _lineaRecibe(a)!,
              ],
            ),
          ),
          if (dist != null) ...[
            const SizedBox(width: FincasSpacing.s),
            Text('${dist.toStringAsFixed(1)} km', style: FincasText.caption),
          ],
        ],
      ),
    );
  }

  Widget _lineaPrecio() {
    final p = (_precio?['precio'] as num?)?.toDouble();
    if (p == null) {
      final motivo = _precio?['motivo']?.toString() ?? 'Sin precio sugerido.';
      return Text(motivo, style: FincasText.caption.copyWith(color: FincasColors.warning));
    }
    final talla = _precio?['talla']?.toString() ?? '';
    final dias = _precio?['dias'];
    final texto = 'Sugerido por Shalom: S/ ${p.toStringAsFixed(2)}'
        '${talla.isNotEmpty ? ' · paquete $talla' : ''}${dias != null ? ' · $dias días' : ''}';
    final distinto = (double.tryParse(_costo.text.replaceAll(',', '.')) ?? -1) != p;
    return Row(
      children: [
        Expanded(child: Text(texto, style: FincasText.caption)),
        if (distinto) TextButton(onPressed: _guardando ? null : _usarSugerido, child: const Text('Usar sugerido')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // The warning goes away once a weight is typed here.
    final falta = _positivo(_peso) != null
        ? const <String>[]
        : <String>[...((_estimado?['faltaPeso'] as List?) ?? const []).map((e) => e.toString())];
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('Editar entrega'),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _errorCarga != null
              ? Padding(
                  padding: const EdgeInsets.all(FincasSpacing.l),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FincasMessageState(title: 'No se pudo cargar la entrega', message: _errorCarga!, tone: FincasTone.warning),
                      const SizedBox(height: FincasSpacing.l),
                      FincasPrimaryButton(label: 'Reintentar', onPressed: _cargar),
                    ],
                  ),
                )
              : GestureDetector(
                  onTap: () => FocusScope.of(context).unfocus(),
                  child: ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(FincasSpacing.l),
                    children: [
                      const Text('Tipo de entrega', style: FincasText.label),
                      const SizedBox(height: FincasSpacing.s),
                      Wrap(
                        spacing: FincasSpacing.s,
                        children: [
                          for (final e in _tipos.entries)
                            ChoiceChip(
                              label: Text(e.value),
                              selected: _tipo == e.key,
                              onSelected: _guardando
                                  ? null
                                  : (_) => setState(() {
                                        _tipo = e.key;
                                        _error = null;
                                        final p = (_precio?['precio'] as num?)?.toDouble();
                                        if (e.key == 'NACIONAL' && !_costoEditado && p != null) _costo.text = p.toStringAsFixed(2);
                                      }),
                            ),
                        ],
                      ),
                      if (_tipo == 'NACIONAL') ...[
                        const SizedBox(height: FincasSpacing.xl),
                        const Text('Paquete', style: FincasText.label),
                        Text(
                          falta.isEmpty
                              ? 'Calculado con el peso y la caja de cada presentación. Puedes cambiarlo.'
                              : 'Falta el peso de: ${falta.join(', ')}. Escríbelo aquí o en el producto.',
                          style: FincasText.caption.copyWith(color: falta.isEmpty ? null : FincasColors.warning),
                        ),
                        const SizedBox(height: FincasSpacing.m),
                        _campo('Peso (kg)', _peso, hint: 'Ej: 3.6'),
                        const SizedBox(height: FincasSpacing.l),
                        const Text('Caja (cm)', style: FincasText.caption),
                        const SizedBox(height: FincasSpacing.s),
                        Row(
                          children: [
                            Expanded(child: _campo('Largo', _largo)),
                            const SizedBox(width: FincasSpacing.l),
                            Expanded(child: _campo('Ancho', _ancho)),
                            const SizedBox(width: FincasSpacing.l),
                            Expanded(child: _campo('Alto', _alto)),
                          ],
                        ),
                        const SizedBox(height: FincasSpacing.xl),
                        const Text('Agencia de Shalom', style: FincasText.label),
                        if (_agencia != null && !_eligiendo) ...[
                          const SizedBox(height: FincasSpacing.s),
                          _agenciaElegida(_agencia!),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _guardando ? null : () => setState(() => _eligiendo = true),
                              child: const Text('Cambiar agencia'),
                            ),
                          ),
                        ] else ...[
                          const Text('Las más cercanas al cliente', style: FincasText.caption),
                          const SizedBox(height: FincasSpacing.s),
                          if (_agencia != null && !_sugeridas.any((a) => a['id'] == _agencia!['id'])) _filaAgencia(_agencia!),
                          for (final a in _sugeridas) _filaAgencia(a),
                          if (_sugeridas.isEmpty)
                            const Text('No hay agencias cerca de la dirección del cliente.', style: FincasText.caption),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _guardando ? null : _verMas,
                              icon: const Icon(Icons.search),
                              label: const Text('Ver más agencias'),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: FincasSpacing.xl),
                      _campo('Costo de envío', _costo, prefijo: 'S/ ', onChanged: (_) => setState(() { _costoEditado = true; _error = null; })),
                      if (_tipo == 'NACIONAL') ...[
                        const SizedBox(height: FincasSpacing.xs),
                        _lineaPrecio(),
                      ],
                      const SizedBox(height: FincasSpacing.xs),
                      const Text('Se suma al total del pedido.', style: FincasText.caption),
                      if (_error != null) ...[
                        const SizedBox(height: FincasSpacing.m),
                        Text(_error!, style: const TextStyle(color: FincasColors.error, fontSize: 14, height: 1.4)),
                      ],
                      const SizedBox(height: FincasSpacing.m),
                      FincasPrimaryButton(label: 'Guardar entrega', loading: _guardando, onPressed: _guardar),
                      const SizedBox(height: FincasSpacing.xl),
                    ],
                  ),
                ),
    );
  }
}

/// Ver más agencias: search by name, district or city; 20 at a time while scrolling.
class BuscarAgenciaScreen extends StatefulWidget {
  const BuscarAgenciaScreen({super.key, this.buscar, this.actualId, this.paquete = const {}});
  final Future<ApiResponse<Map<String, dynamic>>> Function(String q, {int pagina})? buscar;
  final String? actualId;
  // The package: agencies too small for it are not listed.
  final Map<String, double?> paquete;

  @override
  State<BuscarAgenciaScreen> createState() => _BuscarAgenciaScreenState();
}

class _BuscarAgenciaScreenState extends State<BuscarAgenciaScreen> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  int _pagina = 0;
  bool _hayMas = true;
  bool _cargando = false;
  Timer? _espera;
  int _consulta = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _siguiente();
    });
    _reiniciar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reiniciar() {
    _consulta++;
    setState(() { _items.clear(); _pagina = 0; _hayMas = true; _cargando = false; });
    _siguiente();
  }

  Future<void> _siguiente() async {
    if (_cargando || !_hayMas) return;
    final consulta = _consulta;
    setState(() => _cargando = true);
    final r = widget.buscar != null
        ? await widget.buscar!(_q.text.trim(), pagina: _pagina + 1)
        : await ApiService.buscarAgenciasShalom(_q.text.trim(), pagina: _pagina + 1, paquete: widget.paquete);
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _cargando = false;
      if (r.isSuccess && r.data != null) {
        _pagina++;
        _items.addAll(((r.data!['agencias'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
        _hayMas = r.data!['hayMas'] == true;
      } else {
        _hayMas = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop()),
        title: const Text('Elegir agencia'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(FincasSpacing.l),
            child: TextField(
              controller: _q,
              autofocus: false,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por nombre, distrito o ciudad'),
              onChanged: (_) {
                _espera?.cancel();
                _espera = Timer(const Duration(milliseconds: 400), _reiniciar);
              },
            ),
          ),
          Expanded(
            child: _items.isEmpty && !_cargando
                ? const Center(child: Text('No hay agencias con ese nombre.', style: FincasText.bodySecondary))
                : ListView.separated(
                    controller: _scroll,
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: _items.length + (_cargando ? 1 : 0),
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      if (i >= _items.length) {
                        return const Padding(padding: EdgeInsets.all(FincasSpacing.l), child: Center(child: CircularProgressIndicator()));
                      }
                      final a = _items[i];
                      return ListTile(
                        title: Text(a['nombre']?.toString() ?? ''),
                        subtitle: Text(
                          [[a['distrito'], a['departamento']].where((e) => (e ?? '').toString().isNotEmpty).join(', '), a['direccion'] ?? '']
                              .where((e) => e.toString().isNotEmpty)
                              .join('\n'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: a['id'] == widget.actualId ? const Icon(Icons.check) : const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).pop(a),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
