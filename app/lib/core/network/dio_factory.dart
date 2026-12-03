import 'package:dio/dio.dart';

import '../config/app_config.dart';

Dio buildDio() {
  return Dio(BaseOptions(
    baseUrl: AppConfig.apiRoot,
    connectTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 25),
    responseType: ResponseType.json,
    headers: const {'Accept': 'application/json'},
    // We handle status codes ourselves via DioException.
  ));
}
