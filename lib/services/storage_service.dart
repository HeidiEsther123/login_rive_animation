import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../supabase_config.dart';

// Sube la foto a Supabase Storage y regresa su URL pública
Future<String> uploadProductImage(XFile file) async {
  final bytes = await file.readAsBytes();
  final ext = file.name.split('.').last.toLowerCase();
  final fileName = 'producto_${DateTime.now().millisecondsSinceEpoch}.$ext';

  final uri = Uri.parse(
    '$supabaseUrl/storage/v1/object/$supabaseBucket/$fileName',
  );

  final response = await http.post(
    uri,
    headers: {
      'Authorization': 'Bearer $supabaseAnonKey',
      'apikey': supabaseAnonKey,
      'Content-Type': file.mimeType ?? 'image/jpeg',
    },
    body: bytes,
  );

  if (response.statusCode != 200) {
    throw Exception('Error al subir imagen (${response.statusCode})');
  }

  return '$supabaseUrl/storage/v1/object/public/$supabaseBucket/$fileName';
}