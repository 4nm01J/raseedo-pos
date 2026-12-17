// =============================================================================
// PRODUCT IMAGE SEARCH & STORAGE SERVICE (`services/product_image_search_service.dart`)
// Kya karta hai: Product ke naam se internet se reliable product images search karta hai (bina API key ke) aur custom gallery images ko local storage me save karta hai.
// =============================================================================

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ProductImageSearchService {
  static const Duration _timeout = Duration(seconds: 8);
  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  /// Product ke naam ke liye multiple web image URLs search karta hai.
  /// Prefer karta hai fast CDN thumbnails (Bing, Openverse, Wikimedia, Wikipedia) taaki hotlink 403 errors na aayein.
  static Future<List<String>> searchProductImages(
    String productName, {
    int limit = 8,
  }) async {
    final query = productName.trim();
    if (query.isEmpty) return const [];

    final results = <String>[];
    final seen = <String>{};

    void addUrls(List<String> urls) {
      for (final u in urls) {
        final clean = u.trim();
        if (clean.startsWith('https://') && seen.add(clean)) {
          results.add(clean);
          if (results.length >= limit) break;
        }
      }
    }

    // 1. Primary: Bing Images (fast, accurate for Indian retail & general products, reliable CDN thumbnails)
    addUrls(await _searchBingImages(query, limit: limit));
    if (results.length >= limit) return results;

    // 2. Secondary: Wikimedia Commons & Wikipedia thumbnails
    addUrls(await _searchWikimedia(query, limit: limit - results.length));
    if (results.length >= limit) return results;

    // 3. Fallback: Openverse public image API
    addUrls(await _searchOpenverse(query, limit: limit - results.length));
    if (results.length >= limit) return results;

    // 4. Last-resort direct Bing thumbnail endpoint (works even if HTML scraping is rate-limited)
    if (results.isEmpty) {
      final encoded = Uri.encodeQueryComponent(query);
      final directThumb =
          'https://tse2.mm.bing.net/th?q=$encoded&w=400&h=400&c=7&rs=1&p=0';
      if (await _isImageReachable(directThumb)) {
        addUrls([directThumb]);
      }
    }

    return results;
  }

  /// Single best web image URL return karta hai (auto-fetch on product add ke liye).
  static Future<String?> searchProductImageUrl(String productName) async {
    final urls = await searchProductImages(productName, limit: 3);
    return urls.isNotEmpty ? urls.first : null;
  }

  static Future<bool> _isImageReachable(String url) async {
    try {
      final resp =
          await http.head(Uri.parse(url), headers: _headers).timeout(_timeout);
      final contentType = resp.headers['content-type'] ?? '';
      return resp.statusCode >= 200 &&
          resp.statusCode < 400 &&
          contentType.contains('image');
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>> _searchBingImages(
    String query, {
    int limit = 8,
  }) async {
    final urls = <String>[];
    try {
      final encoded = Uri.encodeQueryComponent(query);
      final uri = Uri.parse(
        'https://www.bing.com/images/search?q=$encoded&form=HDRSC2&first=1',
      );
      final resp = await http.get(uri, headers: _headers).timeout(_timeout);
      if (resp.statusCode != 200) return urls;

      final body = resp.body;

      // Prefer Bing CDN thumbnail URLs (`turl`) because they never fail with hotlink 403 and load fast.
      final turlRegex = RegExp(
        r'turl(?:&quot;|"):\s*(?:&quot;|")(https://[^"&]+)(?:&quot;|")',
      );
      for (final match in turlRegex.allMatches(body)) {
        final raw = match.group(1);
        if (raw != null && raw.startsWith('https://')) {
          final unescaped =
              raw.replaceAll('&amp;', '&').replaceAll(r'\/', '/');
          urls.add(unescaped);
          if (urls.length >= limit) return urls;
        }
      }

      // Secondary: direct thumbnail tags `https://tse*.mm.bing.net/th/id/...`
      final tseRegex = RegExp(r'https://tse\d\.mm\.bing\.net/th[^"&\s<>]+');
      for (final match in tseRegex.allMatches(body)) {
        final raw = match.group(0);
        if (raw != null) {
          urls.add(raw.replaceAll('&amp;', '&'));
          if (urls.length >= limit) return urls;
        }
      }

      // Tertiary: `murl` original URLs
      final murlRegex = RegExp(
        r'murl(?:&quot;|"):\s*(?:&quot;|")(https://[^"&]+)(?:&quot;|")',
      );
      for (final match in murlRegex.allMatches(body)) {
        final raw = match.group(1);
        if (raw != null && raw.startsWith('https://')) {
          final unescaped =
              raw.replaceAll('&amp;', '&').replaceAll(r'\/', '/');
          urls.add(unescaped);
          if (urls.length >= limit) return urls;
        }
      }
    } catch (e) {
      debugPrint('Bing image search failed ($query): $e');
    }
    return urls;
  }

  static Future<List<String>> _searchWikimedia(
    String query, {
    int limit = 5,
  }) async {
    final urls = <String>[];
    try {
      final encoded = Uri.encodeQueryComponent(query);
      final uri = Uri.parse(
        'https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=$encoded&gsrlimit=$limit&prop=pageimages&piprop=thumbnail&pithumbsize=400&format=json',
      );
      final resp = await http.get(uri, headers: _headers).timeout(_timeout);
      if (resp.statusCode != 200) return urls;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return urls;
      final queryObj = decoded['query'];
      if (queryObj is! Map<String, dynamic>) return urls;
      final pages = queryObj['pages'];
      if (pages is! Map<String, dynamic>) return urls;

      for (final entry in pages.values) {
        if (entry is! Map) continue;
        final thumb = entry['thumbnail'];
        if (thumb is Map && thumb['source'] != null) {
          final src = thumb['source'].toString().trim();
          if (src.startsWith('https://')) {
            urls.add(src);
            if (urls.length >= limit) break;
          }
        }
      }
    } catch (e) {
      debugPrint('Wikimedia image search failed ($query): $e');
    }
    return urls;
  }

  static Future<List<String>> _searchOpenverse(
    String query, {
    int limit = 5,
  }) async {
    final urls = <String>[];
    try {
      final encoded = Uri.encodeQueryComponent(query);
      final uri = Uri.parse(
        'https://api.openverse.org/v1/images/?q=$encoded&page_size=$limit',
      );
      final resp = await http.get(uri, headers: _headers).timeout(_timeout);
      if (resp.statusCode != 200) return urls;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return urls;
      final list = decoded['results'];
      if (list is! List) return urls;

      for (final item in list) {
        if (item is! Map) continue;
        final thumb = item['thumbnail']?.toString().trim();
        final url = item['url']?.toString().trim();
        final candidate = (thumb != null && thumb.startsWith('https://'))
            ? thumb
            : (url != null && url.startsWith('https://') ? url : null);
        if (candidate != null) {
          urls.add(candidate);
          if (urls.length >= limit) break;
        }
      }
    } catch (e) {
      debugPrint('Openverse image search failed ($query): $e');
    }
    return urls;
  }

  /// Gallery se pick ki gayi custom product image ko app ke local documents folder me save karta hai.
  static Future<String?> saveCustomProductImage(String sourcePath) async {
    if (kIsWeb) return null;
    try {
      final sourceFile = File(sourcePath);
      if (!sourceFile.existsSync()) return null;

      final docsDir = await getApplicationDocumentsDirectory();
      final imagesDir = Directory(p.join(docsDir.path, 'product_images'));
      if (!imagesDir.existsSync()) {
        await imagesDir.create(recursive: true);
      }

      final ext = p.extension(sourcePath).isNotEmpty
          ? p.extension(sourcePath)
          : '.jpg';
      final destPath = p.join(
        imagesDir.path,
        'prod_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      await sourceFile.copy(destPath);
      return destPath;
    } catch (e) {
      debugPrint('Error saving custom product image: $e');
      return null;
    }
  }
}
