import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

double? _n(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.'));
  return null;
}

/// Ошибка поиска с понятным текстом для человека.
class FoodSearchException implements Exception {
  final String message;
  FoodSearchException(this.message);
  @override
  String toString() => message;
}

const _ua = {'User-Agent': 'EasyLife/0.7 (personal Android app)'};

List<Product> _parse(List raw) {
  final out = <Product>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final p = Map<String, dynamic>.from(item);
    final n = Map<String, dynamic>.from((p['nutriments'] as Map?) ?? {});
    var name = p['product_name'];
    if (name is Map) name = name['ru'] ?? name['main'] ?? name['en'] ?? (name.values.isEmpty ? '' : name.values.first);
    final title = ('${name ?? ''}').trim();
    final kcal = _n(n['energy-kcal_100g']);
    if (title.isEmpty || kcal == null) continue;
    final brands = p['brands'];
    final brand = (brands is List ? (brands.isEmpty ? '' : '${brands.first}') : '${brands ?? ''}').split(',').first.trim();
    out.add(Product(
      name: brand.isEmpty ? title : '$title ($brand)',
      kcal: kcal,
      p: _n(n['proteins_100g']) ?? 0,
      f: _n(n['fat_100g']) ?? 0,
      c: _n(n['carbohydrates_100g']) ?? 0,
    ));
  }
  return out;
}

/// Новый полнотекстовый поиск Open Food Facts (Search-a-licious).
Future<List<Product>> _searchNew(String q) async {
  final uri = Uri.https('search.openfoodfacts.org', '/search', {
    'q': q,
    'page_size': '25',
    'langs': 'ru,en',
    'fields': 'product_name,brands,nutriments',
  });
  final r = await http.get(uri, headers: _ua).timeout(const Duration(seconds: 10));
  if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
  final data = jsonDecode(utf8.decode(r.bodyBytes));
  if (data is! Map) return [];
  return _parse((data['hits'] ?? data['products'] ?? []) as List);
}

/// Старый поиск: медленный и с общим лимитом запросов, поэтому только запасной.
Future<List<Product>> _searchOld(String q) async {
  final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
    'search_terms': q,
    'search_simple': '1',
    'action': 'process',
    'json': '1',
    'page_size': '25',
    'fields': 'product_name,brands,nutriments',
  });
  final r = await http.get(uri, headers: _ua).timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
  final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  return _parse((data['products'] as List?) ?? []);
}

/// Поиск продуктов (КБЖУ на 100 г). Пробует новый поиск, потом старый с одним повтором.
Future<List<Product>> searchFood(String q) async {
  Object? last;
  try {
    final r = await _searchNew(q);
    if (r.isNotEmpty) return r;
  } catch (e) {
    last = e;
  }
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      return await _searchOld(q);
    } catch (e) {
      last = e;
      if (attempt == 0) await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  if (last is SocketException) throw FoodSearchException('Нет интернета.');
  if (last is TimeoutException) throw FoodSearchException('База продуктов не ответила вовремя: она сейчас перегружена.');
  if (last is HttpException) throw FoodSearchException('База продуктов сейчас перегружена (${last.message}).');
  if (last != null) throw FoodSearchException('База продуктов недоступна.');
  return [];
}
