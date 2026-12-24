import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../theme/fincas_tokens.dart';
import 'fincas_widgets.dart';
import 'producto_estilo.dart';

/// Datos de una presentación tal como se editan en el formulario.
class PresentacionDatos {
  final double contenido;
  final String unidad;
  final double precio;
  final double? precioB2b;
  final int? cantidadB2b;
  final int? stock; // solo cuando el stock es manual
  final int pedidoMinimo;
  final bool predeterminada;
  final bool visible;
  final List<String> molienda;
  /// Peso (kg) y caja (cm) de una unidad lista para enviar; null = vacío. Claves del servidor.
  final Map<String, double?> paquete;

  const PresentacionDatos({
    required this.contenido,
    required this.unidad,
    required this.precio,
    this.precioB2b,
    this.cantidadB2b,
    this.stock,
    this.pedidoMinimo = 1,
    this.predeterminada = false,
    this.visible = true,
    this.molienda = const [],
    this.paquete = const {},
  });
}

/// Formulario de una presentación, para crear una nueva o editar una existente (diseño "Producto y presentaciones", 24 Dec 2026).
/// [onGuardar] devuelve null si se guardó, o el mensaje de error.
class PresentacionForm extends StatefulWidget {
  const PresentacionForm({
    super.key,
    required this.onGuardar,
    this.presentacion,
    this.stockManual = false,
    this.simboloMoneda = 'S/',
    this.onCancelar,
    this.mostrarMolienda = true,
    this.encabezado,
    this.pie,
    this.barraFija = false,
    this.onSucio,
  });

  final Presentacion? presentacion;
  final bool stockManual;
  /// false for a business that does not roast (24 Dec 2026): no Molienda.
  final bool mostrarMolienda;
  final String simboloMoneda;
  final Future<String?> Function(PresentacionDatos datos) onGuardar;
  final VoidCallback? onCancelar;

  /// Shown first (the Fotos section) and last (Eliminar presentación) inside the same scroll.
  final Widget? encabezado;
  final Widget? pie;

  /// true on the full edit screen: the sections scroll and the save bar stays fixed at the bottom.
  final bool barraFija;

  /// Tells the screen whether there are unsaved changes (to ask before leaving).
  final ValueChanged<bool>? onSucio;

  @override
  State<PresentacionForm> createState() => _PresentacionFormState();
}

class _PresentacionFormState extends State<PresentacionForm> {
  // Servicios de transporte para Buddy (24 nov 2026): "día" y "viaje". "unidad" en lugar de "und" (lo mismo que Buddy);
  // las presentaciones guardadas con "und" (o cualquier otra unidad) se muestran y se guardan tal cual.
  static const _unidades = ['g', 'kg', 'ml', 'unidad', 'día', 'viaje'];
  static const _moliendas = {'ground': 'Molido', 'whole': 'Grano', 'green': 'Verde'};

  late final TextEditingController _contenido;
  late final TextEditingController _precio;
  late final TextEditingController _precioB2b;
  late final TextEditingController _cantidadB2b;
  late final TextEditingController _pedidoMinimo;
  late final TextEditingController _stock;
  late final TextEditingController _peso;
  late final TextEditingController _largo;
  late final TextEditingController _ancho;
  late final TextEditingController _alto;
  late String _unidad;
  late bool _predeterminada;
  late bool _visible;
  late List<String> _molienda;

  bool _guardando = false;
  bool _verB2b = false;
  bool _verEnvio = false;
  bool _sucioAvisado = false;
  late final String _firmaInicial;
  String? _errorContenido;
  String? _errorPrecio;
  String? _errorGeneral;

  bool get _esEdicion => widget.presentacion != null;

  static String _num(num n) => n % 1 == 0 ? '${n.toInt()}' : '$n';

  @override
  void initState() {
    super.initState();
    final p = widget.presentacion;
    _contenido = TextEditingController(text: p != null ? _num(p.contenido) : '');
    _precio = TextEditingController(text: p != null ? p.precio.toStringAsFixed(2) : '');
    _precioB2b = TextEditingController(text: p?.precioB2b != null ? p!.precioB2b!.toStringAsFixed(2) : '');
    _cantidadB2b = TextEditingController(text: p?.cantidadB2b != null ? '${p!.cantidadB2b}' : '');
    _pedidoMinimo = TextEditingController(text: p != null ? '${p.pedidoMinimo}' : '1');
    _stock = TextEditingController(text: p != null ? '${p.stock}' : '0');
    _unidad = p?.unidad ?? 'g';
    _predeterminada = p?.predeterminada ?? false;
    _visible = p?.visible ?? true;
    _molienda = List<String>.from(p?.molienda ?? const []);
    _peso = TextEditingController(text: p?.pesoKg != null ? _num(p!.pesoKg!) : '');
    _largo = TextEditingController(text: p?.cajaLargo != null ? _num(p!.cajaLargo!) : '');
    _ancho = TextEditingController(text: p?.cajaAncho != null ? _num(p!.cajaAncho!) : '');
    _alto = TextEditingController(text: p?.cajaAlto != null ? _num(p!.cajaAlto!) : '');
    for (final c in _controles) {
      c.addListener(_alEditar);
    }
    _firmaInicial = _firma();
  }

  @override
  void dispose() {
    for (final c in _controles) {
      c.dispose();
    }
    super.dispose();
  }

  List<TextEditingController> get _controles =>
      [_contenido, _precio, _precioB2b, _cantidadB2b, _pedidoMinimo, _stock, _peso, _largo, _ancho, _alto];

  /// Empty or not a positive number -> null.
  double? _positivo(TextEditingController c) {
    final v = _decimal(c);
    return (v != null && v > 0) ? v : null;
  }

  Map<String, double?> get _paquete => {
        'pesoKg': _positivo(_peso),
        'cajaLargo': _positivo(_largo),
        'cajaAncho': _positivo(_ancho),
        'cajaAlto': _positivo(_alto),
      };

  void _alEditar() {
    if (mounted) setState(() { _errorContenido = null; _errorPrecio = null; _errorGeneral = null; });
  }

  double? _decimal(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
  int? _entero(TextEditingController c) => int.tryParse(c.text.trim());

  PresentacionDatos? _leer() {
    final contenido = _decimal(_contenido) ?? 0;
    final precio = _decimal(_precio) ?? 0;
    String? errContenido, errPrecio;
    if (contenido <= 0) errContenido = 'Ingresa el contenido';
    if (precio <= 0) errPrecio = 'Ingresa el precio';
    if (errContenido != null || errPrecio != null) {
      setState(() { _errorContenido = errContenido; _errorPrecio = errPrecio; });
      return null;
    }
    return PresentacionDatos(
      contenido: contenido,
      unidad: _unidad,
      precio: precio,
      precioB2b: _precioB2b.text.trim().isEmpty ? null : _decimal(_precioB2b),
      cantidadB2b: _cantidadB2b.text.trim().isEmpty ? null : _entero(_cantidadB2b),
      stock: widget.stockManual ? (_entero(_stock) ?? 0) : null,
      pedidoMinimo: (_entero(_pedidoMinimo) ?? 1) < 1 ? 1 : (_entero(_pedidoMinimo) ?? 1),
      predeterminada: _predeterminada,
      visible: _visible,
      molienda: _molienda,
      paquete: _paquete,
    );
  }

  bool get _hayCambios {
    final p = widget.presentacion;
    if (p == null) return true;
    final b2b = _precioB2b.text.trim().isEmpty ? null : _decimal(_precioB2b);
    final cant = _cantidadB2b.text.trim().isEmpty ? null : _entero(_cantidadB2b);
    return (_decimal(_contenido) ?? 0) != p.contenido.toDouble() ||
        _unidad != p.unidad ||
        (_decimal(_precio) ?? 0) != p.precio ||
        b2b != p.precioB2b ||
        cant != p.cantidadB2b ||
        (_entero(_pedidoMinimo) ?? 1) != p.pedidoMinimo ||
        (widget.stockManual && (_entero(_stock) ?? 0) != p.stock) ||
        _predeterminada != p.predeterminada ||
        _visible != p.visible ||
        _molienda.join(',') != p.molienda.join(',') ||
        _positivo(_peso) != p.pesoKg ||
        _positivo(_largo) != p.cajaLargo ||
        _positivo(_ancho) != p.cajaAncho ||
        _positivo(_alto) != p.cajaAlto;
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    final datos = _leer();
    if (datos == null) return;
    FocusScope.of(context).unfocus();
    setState(() { _guardando = true; _errorGeneral = null; });
    final error = await widget.onGuardar(datos);
    if (!mounted) return;
    setState(() { _guardando = false; _errorGeneral = error; });
  }

  Widget _campo(String etiqueta, TextEditingController c, {String? hint, String? prefijo, String? error, bool decimal = false}) {
    return TextField(
      controller: c,
      enabled: !_guardando,
      keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.number,
      decoration: InputDecoration(labelText: etiqueta, hintText: hint, prefixText: prefijo, errorText: error),
    );
  }

  /// Dos campos lado a lado; con texto grande pasan uno debajo del otro para que no se corten.
  Widget _par(bool apilar, Widget a, Widget b, {int flexA = 1, int flexB = 1}) {
    if (apilar) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: _entreCampos), b]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(flex: flexA, child: a), const SizedBox(width: 12), Expanded(flex: flexB, child: b)],
    );
  }

  static const double _entreCampos = 16; // fields never touch (design rule, 4 Nov 2026)

  bool get _esMaceta => _unidad == 'maceta';
  bool get _falta => (_decimal(_contenido) ?? 0) <= 0 || (_decimal(_precio) ?? 0) <= 0;

  String get _textoBoton {
    final que = _esMaceta ? 'número' : 'contenido';
    if (_falta) return !_esEdicion ? 'Falta $que y precio' : 'Falta $que o precio';
    return _esEdicion ? 'Guardar cambios' : 'Crear presentación';
  }

  /// Everything on the form as one text, to tell if anything was typed or changed since it opened.
  String _firma() => [
        for (final c in _controles) c.text.trim(),
        _unidad,
        _predeterminada,
        _visible,
        _molienda.join(','),
      ].join('|');

  void _avisarSucio() {
    final sucio = _firma() != _firmaInicial;
    if (sucio == _sucioAvisado) return;
    _sucioAvisado = sucio;
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onSucio?.call(sucio));
  }

  String _s(double v) => '${widget.simboloMoneda} ${v.toStringAsFixed(2)}';

  String get _resumenB2b {
    final p = _positivo(_precioB2b);
    if (p == null) return 'Opcional · Sin precio B2B';
    final n = _entero(_cantidadB2b) ?? 0;
    return n > 0 ? '${_s(p)} desde $n ${n == 1 ? 'unidad' : 'unidades'}' : _s(p);
  }

  String get _resumenEnvio {
    final peso = _positivo(_peso);
    final caja = [_largo, _ancho, _alto].every((c) => _positivo(c) != null) ? '${_largo.text.trim()} × ${_ancho.text.trim()} × ${_alto.text.trim()} cm' : '';
    if (peso == null && caja.isEmpty) return 'Opcional · Sin peso ni medidas';
    return [if (peso != null) '${_peso.text.trim()} kg', if (caja.isNotEmpty) caja].join(' · ');
  }

  Widget _plegable(String titulo, String resumen, bool abierta, VoidCallback alternar, Widget contenido) {
    return SeccionProducto(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: abierta,
            child: InkWell(
              onTap: alternar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(titulo, style: ProductoEstilo.titulo),
                          const SizedBox(height: 3),
                          Text(resumen, style: ProductoEstilo.secundario),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    AnimatedRotation(
                      turns: abierta ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.keyboard_arrow_down_rounded, color: ProductoEstilo.gris),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (abierta) Padding(padding: const EdgeInsets.fromLTRB(0, 8, 0, 14), child: contenido),
        ],
      ),
    );
  }

  Widget _filaStock() {
    if (!widget.stockManual) {
      // El stock lo calcula el sistema desde los tuestes: es información, no un campo.
      return Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Stock', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ProductoEstilo.tinta)),
                SizedBox(height: 3),
                Text('Se calcula desde los tuestes', style: ProductoEstilo.secundario),
              ],
            ),
          ),
          Text('${widget.presentacion?.stock ?? 0}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ProductoEstilo.tinta)),
        ],
      );
    }
    void sumar(int d) {
      final n = (_entero(_stock) ?? 0) + d;
      _stock.text = '${n < 0 ? 0 : n}';
    }

    return Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stock', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ProductoEstilo.tinta)),
              SizedBox(height: 3),
              Text('Se descuenta al vender', style: ProductoEstilo.secundario),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          decoration: BoxDecoration(border: Border.all(color: ProductoEstilo.campo), borderRadius: BorderRadius.circular(12)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(icon: const Icon(Icons.remove_rounded), tooltip: 'Restar uno al stock', onPressed: _guardando ? null : () => sumar(-1)),
              SizedBox(
                width: 60,
                child: TextField(
                  key: const ValueKey('stock'),
                  controller: _stock,
                  enabled: !_guardando,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ProductoEstilo.tinta),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                    semanticCounterText: 'Stock',
                  ),
                ),
              ),
              IconButton(icon: const Icon(Icons.add_rounded), tooltip: 'Sumar uno al stock', onPressed: _guardando ? null : () => sumar(1)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _barra() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Los mensajes van justo encima del botón Guardar (regla de diseño).
        if (_errorGeneral != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_errorGeneral!, style: const TextStyle(color: FincasColors.error, fontSize: 14, height: 1.4)),
          ),
        BotonProducto(texto: _textoBoton, cargando: _guardando, onPressed: _falta ? null : _guardar),
        if (widget.onCancelar != null) FincasTextButton(label: 'Cancelar', onPressed: _guardando ? null : widget.onCancelar),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _avisarSucio();
    final prefijo = '${widget.simboloMoneda} ';
    final apilar = MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
    final esPred = widget.presentacion?.predeterminada ?? false;

    final secciones = <Widget>[
      if (widget.encabezado != null) widget.encabezado!,
      SeccionProducto(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Precio y stock', style: ProductoEstilo.titulo),
            const SizedBox(height: 14),
            _par(
              apilar,
              _esMaceta
                  ? _campo('N.º de maceta', _contenido, hint: 'Ej: 15', error: _errorContenido, decimal: true)
                  : _campo('Contenido', _contenido, hint: 'Ej: 250', error: _errorContenido, decimal: true),
              DropdownButtonFormField<String>(
                key: ValueKey('unidad-$_unidad'),
                initialValue: _unidad,
                isExpanded: true, // "unidad" o "viaje" en un teléfono angosto con letra grande: se corta, no se desborda
                decoration: const InputDecoration(labelText: 'Unidad'),
                items: [
                  for (final u in [..._unidades, if (!widget.mostrarMolienda || _unidad == 'maceta') 'maceta', if (!_unidades.contains(_unidad) && _unidad != 'maceta') _unidad])
                    DropdownMenuItem(value: u, child: Text(u, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: _guardando ? null : (v) => setState(() => _unidad = v ?? _unidad),
              ),
            ),
            const SizedBox(height: _entreCampos),
            _par(
              apilar,
              _campo('Precio público', _precio, prefijo: prefijo, hint: '0.00', error: _errorPrecio, decimal: true),
              _campo('Pedido mínimo', _pedidoMinimo, hint: '1'),
            ),
            const SizedBox(height: _entreCampos),
            _filaStock(),
          ],
        ),
      ),
      if (widget.mostrarMolienda)
        SeccionProducto(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Molienda disponible', style: ProductoEstilo.titulo),
              const SizedBox(height: 3),
              const Text('Marca todas las que ofreces', style: ProductoEstilo.secundario),
              const SizedBox(height: 10),
              Wrap(
                spacing: FincasSpacing.s,
                runSpacing: FincasSpacing.xs,
                children: [
                  for (final e in _moliendas.entries)
                    FilterChip(
                      label: Text(e.value),
                      selected: _molienda.contains(e.key),
                      onSelected: _guardando
                          ? null
                          : (v) => setState(() {
                                if (v) {
                                  _molienda.add(e.key);
                                } else {
                                  _molienda.remove(e.key);
                                }
                              }),
                    ),
                ],
              ),
            ],
          ),
        ),
      _plegable(
        'Venta por mayor (B2B)',
        _resumenB2b,
        _verB2b,
        () => setState(() => _verB2b = !_verB2b),
        _par(
          apilar,
          _campo('Precio B2B', _precioB2b, prefijo: prefijo, hint: 'Opcional', decimal: true),
          _campo('Cantidad mínima', _cantidadB2b, hint: 'Ej: 6'),
        ),
      ),
      _plegable(
        'Datos para el envío',
        _resumenEnvio,
        _verEnvio,
        () => setState(() => _verEnvio = !_verEnvio),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('De una unidad lista para enviar. Sirve para calcular el paquete y el precio del envío.', style: ProductoEstilo.secundario),
            const SizedBox(height: 14),
            _campo('Peso (kg)', _peso, hint: 'Ej: 1.2', decimal: true),
            const SizedBox(height: _entreCampos),
            const Text('Caja en centímetros', style: ProductoEstilo.secundario),
            const SizedBox(height: 10),
            if (apilar) ...[
              _campo('Largo', _largo, hint: 'Ej: 20', decimal: true),
              const SizedBox(height: _entreCampos),
              _campo('Ancho', _ancho, hint: 'Ej: 20', decimal: true),
              const SizedBox(height: _entreCampos),
              _campo('Alto', _alto, hint: 'Ej: 40', decimal: true),
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _campo('Largo', _largo, hint: '20', decimal: true)),
                  const SizedBox(width: 12),
                  Expanded(child: _campo('Ancho', _ancho, hint: '20', decimal: true)),
                  const SizedBox(width: 12),
                  Expanded(child: _campo('Alto', _alto, hint: '40', decimal: true)),
                ],
              ),
          ],
        ),
      ),
      SeccionProducto(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tienda', style: ProductoEstilo.titulo),
            const SizedBox(height: 8),
            InterruptorProducto(
              titulo: 'Visible en tienda',
              texto: _visible ? 'Tus clientes la pueden ver' : 'Tus clientes no la ven',
              valor: _visible,
              onCambiar: _guardando ? null : (v) => setState(() => _visible = v),
            ),
            const Divider(height: 17, color: ProductoEstilo.linea),
            InterruptorProducto(
              titulo: 'Predeterminada',
              // La predeterminada no se apaga aquí: se marca otra (diseño 24 Dec 2026).
              texto: esPred ? 'Es el precio base. Para cambiarla, marca otra presentación.' : 'Usar su precio como base del producto',
              valor: _predeterminada,
              onCambiar: (_guardando || esPred) ? null : (v) => setState(() => _predeterminada = v),
            ),
          ],
        ),
      ),
      if (widget.pie != null) widget.pie!,
    ];

    final hayBarra = _hayCambios;

    if (!widget.barraFija) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in secciones) Padding(padding: const EdgeInsets.only(bottom: 12), child: s),
          if (hayBarra) _barra(),
        ],
      );
    }

    final abajo = MediaQuery.paddingOf(context).bottom;
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            behavior: HitTestBehavior.translucent,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                for (final s in secciones) Padding(padding: const EdgeInsets.only(bottom: 12), child: s),
              ],
            ),
          ),
        ),
        if (hayBarra)
          Container(
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: ProductoEstilo.borde))),
            padding: EdgeInsets.fromLTRB(12, 8, 12, abajo > 20 ? abajo : 20),
            child: _barra(),
          ),
      ],
    );
  }
}
