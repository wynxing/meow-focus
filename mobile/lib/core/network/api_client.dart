import 'package:dio/dio.dart';

class ApiClient {
  ApiClient({String baseUrl = 'http://localhost:8080/api/v1'})
      : dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 3),
            receiveTimeout: const Duration(seconds: 5),
          ),
        );

  final Dio dio;
  int? currentUserId;

  Options _authOptions() => Options(
        headers: currentUserId == null ? null : {'X-User-ID': '$currentUserId'},
      );

  Future<bool> pingHealth() async {
    try {
      final res = await dio.get<Map<String, dynamic>>('/../healthz');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> login(String nickname) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/auth/login',
      data: {'nickname': nickname},
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> adopt(String catName, String breed) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/adopt',
      data: {'cat_name': catName, 'breed': breed},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> pair(String inviteCode) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/couples/pair',
      data: {'invite_code': inviteCode},
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> fetchDashboard() async {
    final res = await dio.get<Map<String, dynamic>>(
      '/couples/dashboard',
      options: _authOptions(),
    );
    return res.data ?? {};
  }

  Future<Map<String, dynamic>> feedCat(String itemId, String note) async {
    final res = await dio.post<Map<String, dynamic>>(
      '/cat/feed',
      data: {'item_id': itemId, 'note': note},
      options: _authOptions(),
    );
    return res.data ?? {};
  }
}
