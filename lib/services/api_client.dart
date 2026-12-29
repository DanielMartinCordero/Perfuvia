import 'dart:async';
import 'dart:convert';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

/// Error de la API con un mensaje que se puede enseñar al usuario.
/// statusCode es null si no llegó respuesta (sin red, tiempo agotado...).
class ApiException implements Exception {
  final int? statusCode;
  final String message;

  const ApiException(this.message, {this.statusCode});

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Cliente HTTP + JSON para la API de Perfuvia (functions/api.py).
///
/// En cada petición añade:
/// - `Authorization: Bearer <ID token>`: quién es el usuario (Firebase Auth).
/// - `X-Firebase-AppCheck`: que la petición viene de la app de verdad.
/// cloud_functions hace esto solo con las funciones callable; con una API
/// HTTP normal hay que ponerlo a mano.
///
/// Reintenta UNA vez si falla la red o el servidor (5xx), nunca con un 4xx:
/// un 400 o un 401 va a seguir fallando por mucho que se repita. Es seguro
/// repetir porque votar y quitar el voto dejan el mismo resultado aunque
/// lleguen dos veces.
class ApiClient {
  ApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) =>
      _send('POST', path, body: body);

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (ApiConfig.baseUrl.isEmpty) {
      throw const ApiException(
        'Falta la dirección de la API (--dart-define=API_BASE_URL).',
      );
    }

    final headers = await _headers();
    final request = http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'))
      ..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);

    try {
      return await _sendOnce(request);
    } on ApiException catch (e) {
      final retryable = e.statusCode == null || e.statusCode! >= 500;
      if (!retryable) rethrow;
      // Pequeña espera y segundo y último intento. Una http.Request solo se
      // puede enviar una vez: se copia.
      await Future.delayed(const Duration(milliseconds: 600));
      final copy = http.Request(method, request.url)
        ..headers.addAll(request.headers)
        ..body = request.body;
      return _sendOnce(copy);
    }
  }

  Future<Map<String, dynamic>> _sendOnce(http.Request request) async {
    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(ApiConfig.timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException('El servidor tarda demasiado. Inténtalo de nuevo.');
    } on http.ClientException catch (e) {
      debugPrint('Error de red en la API: $e');
      throw const ApiException('Sin conexión con el servidor.');
    }

    final Map<String, dynamic> json = _decode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) return json;

    // El servidor siempre responde {"error": "..."} en español.
    throw ApiException(
      json['error'] as String? ?? 'Error del servidor (${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return {};
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : {};
    } on FormatException {
      return {};
    }
  }

  Future<Map<String, String>> _headers() async {
    final headers = {'Content-Type': 'application/json'};

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final idToken = await user.getIdToken();
      if (idToken != null) headers['Authorization'] = 'Bearer $idToken';
    }

    // Si App Check no está activo (p. ej. web sin clave) no se manda nada y
    // el servidor decide si lo acepta.
    try {
      final appCheckToken = await FirebaseAppCheck.instance.getToken();
      if (appCheckToken != null) headers['X-Firebase-AppCheck'] = appCheckToken;
    } catch (e) {
      debugPrint('Sin token de App Check: $e');
    }
    return headers;
  }
}
