import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'login_screen.dart';
import 'settings_screen.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import '../services/storage_service.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  // 6.1 URL base de la API de Spring Boot (emulador Android)
  static const String baseUrl = 'http://10.0.2.2:8090';

  late Future<List<dynamic>> _future;
  String _query = '';
  String _selectedCategory = 'Todas';

  @override
  void initState() {
    super.initState();
    _future = fetchProducts();
  }

  // 6.2 Pedir la lista de productos al endpoint GET /products
  Future<List<dynamic>> fetchProducts() async {
    final response = await http.get(Uri.parse('$baseUrl/products'));
    if (response.statusCode == 200) {
      return jsonDecode(response.body) as List<dynamic>;
    }
    throw Exception('Error ${response.statusCode}');
  }

  // Reintentar o recargar: vuelve a disparar la petición
  void _retry() {
    setState(() {
      _future = fetchProducts();
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _categoryOf(dynamic product) =>
      product['category']?['category']?.toString() ?? 'Sin categoría';

  // POST (crear) si id es null, PUT (editar) si trae id
  Future<bool> _sendProduct(int? id, Map<String, dynamic> body) async {
    final uri = Uri.parse(
      id == null ? '$baseUrl/products' : '$baseUrl/products/$id',
    );
    final headers = {'Content-Type': 'application/json'};
    final encoded = jsonEncode(body);

    try {
      final response = id == null
          ? await http.post(uri, headers: headers, body: encoded)
          : await http.put(uri, headers: headers, body: encoded);

      if (response.statusCode == 200 || response.statusCode == 201) {
        return true;
      }
      _showMessage('Error al guardar (${response.statusCode})');
      return false;
    } catch (_) {
      _showMessage('Servidor no disponible');
      return false;
    }
  }

  // Formulario para crear o editar
  Future<void> _openForm([dynamic product]) async {
    final isEdit = product != null;

    final nameCtrl = TextEditingController(
      text: isEdit ? product['name'].toString() : '',
    );
    final catCtrl = TextEditingController(
      text: isEdit
          ? (product['category']?['categoryId'] ?? product['categoryId'])
              .toString()
          : '',
    );
    final priceCtrl = TextEditingController(
      text: isEdit ? product['price'].toString() : '',
    );
    final stockCtrl = TextEditingController(
      text: isEdit ? product['stock'].toString() : '',
    );

    XFile? picked;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Editar producto' : 'Nuevo producto'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Vista previa: la foto elegida, o la actual del producto
                SizedBox(
                  width: 120,
                  height: 120,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: picked != null
                        ? Image.file(File(picked!.path), fit: BoxFit.cover)
                        : (isEdit && product['imageUrl'] != null)
                            ? Image.network(
                                product['imageUrl'].toString(),
                                fit: BoxFit.cover,
                                errorBuilder: (c, e, s) =>
                                    const Icon(Icons.image_not_supported),
                              )
                            : const Icon(Icons.image, size: 48),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Elegir foto'),
                  onPressed: () async {
                    final x = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      imageQuality: 80,
                    );
                    if (x != null) {
                      setDialogState(() => picked = x);
                    }
                  },
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                ),
                TextField(
                  controller: catCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'ID de categoría'),
                ),
                TextField(
                  controller: priceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Precio'),
                ),
                TextField(
                  controller: stockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Stock'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final categoryId = int.tryParse(catCtrl.text.trim());
                final price = double.tryParse(priceCtrl.text.trim());
                final stock = int.tryParse(stockCtrl.text.trim());

                if (name.isEmpty ||
                    categoryId == null ||
                    price == null ||
                    stock == null) {
                  _showMessage('Revisa nombre, categoría, precio y stock');
                  return;
                }

                // Por defecto conserva la foto actual (o null si es nuevo)
                String? imageUrl =
                    isEdit ? product['imageUrl'] as String? : null;

                // Si eligió una foto nueva, primero la sube
                if (picked != null) {
                  _showMessage('Subiendo imagen...');
                  try {
                    imageUrl = await uploadProductImage(picked!);
                  } catch (_) {
                    _showMessage('No se pudo subir la imagen');
                    return;
                  }
                }

                final body = <String, dynamic>{
                  'name': name,
                  'categoryId': categoryId,
                  'price': price,
                  'stock': stock,
                  'active': isEdit ? (product['active'] ?? true) : true,
                  'imageUrl': imageUrl,
                };

                final id = isEdit ? product['productId'] as int : null;
                final ok = await _sendProduct(id, body);
                if (ok && dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) _retry();
  }

  // DELETE con confirmación
  Future<void> _confirmDelete(dynamic product) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar producto'),
        content: Text('¿Seguro que quieres eliminar ${product['name']}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final response = await http.delete(
        Uri.parse('$baseUrl/products/${product['productId']}'),
      );
      if (response.statusCode == 200 && response.body == 'true') {
        _showMessage('Producto eliminado');
        _retry();
      } else {
        _showMessage('No se pudo eliminar el producto');
      }
    } catch (_) {
      _showMessage('Servidor no disponible');
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Productos de Spring Boot'),
        actions: [
          IconButton(
            icon: const Icon(Icons.account_circle),
            tooltip: 'Configuración',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            onPressed: _logout,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Nuevo producto',
        onPressed: () => _openForm(),
        child: const Icon(Icons.add),
      ),
      body: FutureBuilder<List<dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _ServerError(onRetry: _retry);
          }

          final all = snapshot.data ?? [];
          final categories = [
            'Todas',
            ...{for (final p in all) _categoryOf(p)},
          ];

          final products = all.where((p) {
            final matchesName = p['name']
                .toString()
                .toLowerCase()
                .contains(_query.toLowerCase());
            final matchesCategory = _selectedCategory == 'Todas' ||
                _categoryOf(p) == _selectedCategory;
            return matchesName && matchesCategory;
          }).toList();

          return Column(
            children: [
              // Buscador
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: TextField(
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: 'Buscar producto',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              // Filtros por categoría
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  children: [
                    for (final c in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: _selectedCategory == c,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = c),
                        ),
                      ),
                  ],
                ),
              ),
              // Catálogo
              Expanded(
                child: products.isEmpty
                    ? const Center(
                        child: Text('No hay productos con ese filtro'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: products.length,
                        itemBuilder: (context, index) {
                          final product = products[index];
                          return _ProductCard(
                            product: product,
                            onEdit: () => _openForm(product),
                            onDelete: () => _confirmDelete(product),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// Tarjeta de producto: imagen, nombre, categoría, stock, precio y acciones
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.onEdit,
    required this.onDelete,
  });

  final dynamic product;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final imageUrl = product['imageUrl'] as String?;
    final stock = (product['stock'] as num?)?.toInt() ?? 0;
    final price = (product['price'] as num?)?.toDouble() ?? 0;
    final category =
        product['category']?['category']?.toString() ?? 'Sin categoría';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 70,
                height: 70,
                child: imageUrl == null || imageUrl.isEmpty
                    ? const Icon(Icons.image, size: 36)
                    : Image.network(
                        imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) =>
                            const Icon(Icons.image_not_supported),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product['name'].toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(category, style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 4),
                  if (stock < 50)
                    const Text(
                      'Poco stock',
                      style: TextStyle(
                        color: Colors.orange,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else
                    Text('Stock: $stock'),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '\$${price.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit, size: 20),
                      tooltip: 'Editar',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: onEdit,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.delete, size: 20),
                      tooltip: 'Eliminar',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: onDelete,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Vista de error con botón para reintentar
class _ServerError extends StatelessWidget {
  const _ServerError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, size: 64),
          const SizedBox(height: 12),
          const Text('Servidor no disponible'),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    );
  }
}