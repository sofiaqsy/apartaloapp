import 'package:flutter/material.dart';
import '../models/producto_info.dart';
import '../widgets/producto_estilo.dart';
import '../widgets/producto_info_general.dart';

/// "Editar información" of a product as a full screen with an X (design "Producto y presentaciones", 24 Dec 2026).
/// It keeps every field of "Información general": name, short description, full detail, category and,
/// for coffee, its attributes. Closing never saves. Returns the saved product.
class EditarInfoProductoScreen extends StatelessWidget {
  const EditarInfoProductoScreen({super.key, required this.productId});
  final String productId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ProductoEstilo.fondo,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: ProductoEstilo.tinta,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(context).pop()),
        title: const Text('Editar información',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: ProductoEstilo.borde)),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.translucent,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            ProductoInfoGeneral(
              productId: productId,
              conEncabezado: false,
              onGuardado: (ProductoInfo info) =>
                  Navigator.of(context).pop(info),
            ),
          ],
        ),
      ),
    );
  }
}
