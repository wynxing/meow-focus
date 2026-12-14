import 'package:dio/dio.dart';

class ApiClient {
  ApiClient({String baseUrl = 'http://localhost:8080/api/v1'})
      : dio = Dio(BaseOptions(baseUrl: baseUrl));

  final Dio dio;
}
