import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../routes/app_routes.dart';

/// Se ejecuta cuando llega una push con la app cerrada o en segundo plano.
/// Tiene que ser una función de primer nivel (fuera de cualquier clase) y
/// llevar @pragma('vm:entry-point') para que Android pueda arrancarla sin la
/// app abierta. No hace nada: Android ya pinta la notificación solo, porque
/// el mensaje trae título y cuerpo.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {}

/// Notificaciones push de bajadas de precio (Firebase Cloud Messaging).
///
/// Solo en Android y solo con cuenta registrada: un invitado no tiene lista
/// de deseos, y en web no se usa (haría falta un service worker y claves
/// VAPID solo para esto).
///
/// Guarda el token del móvil en users/{uid}/devices/{token}. La Cloud
/// Function onPerfumePriceDrop lee esos tokens para enviar el aviso.
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  /// Canal de Android. El mismo que usa la Cloud Function (price_alerts.py)
  /// y el que declara AndroidManifest.xml.
  static const String channelId = 'price_drops';

  /// Para enseñar el aviso con la app abierta. Lo usa MaterialApp.router.
  final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  String? _uid; // usuario para el que está activo
  String? _token; // token guardado en Firestore
  final List<StreamSubscription<Object?>> _subscriptions = [];

  bool get _isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Lo llama AuthService al entrar con una cuenta registrada.
  /// Ya NO pregunta al usuario: el permiso se pide con contexto, la primera
  /// vez que pulsa "Lo quiero" o pone un precio objetivo (askPermission).
  /// Aquí solo se mira si ya lo había dado antes; en ese caso, se activa todo.
  Future<void> start(String uid) async {
    if (!_isSupported || _uid == uid) return;
    await stop(); // por si había otro usuario
    // Se guarda aunque no haya permiso: askPermission lo necesita luego para
    // saber de quién es el token
    _uid = uid;

    try {
      final NotificationSettings settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      // En Android 12 o anterior siempre sale "authorized": no hay pregunta
      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        await _register();
      }
    } catch (e) {
      // Sin push la app funciona igual: solo se registra el error
      debugPrint('PushService.start: $e');
    }
  }

  /// Pide permiso para enviar notificaciones (el diálogo de Android 13 o
  /// superior) y, si el usuario acepta, activa los avisos.
  /// Se puede llamar muchas veces: si ya se concedió o se denegó, Android no
  /// vuelve a enseñar el diálogo y responde al momento.
  Future<void> askPermission() async {
    // En web o sin cuenta registrada no hay avisos push
    if (!_isSupported || _uid == null) return;
    // Ya activado: nada que hacer
    if (_token != null) return;

    try {
      final NotificationSettings settings =
          await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        await _register();
      }
    } catch (e) {
      debugPrint('PushService.askPermission: $e');
    }
  }

  // Con el permiso ya dado: guarda el token del móvil y empieza a escuchar
  // los avisos. Lo llaman start (si ya había permiso) y askPermission (si el
  // usuario acaba de aceptar)
  Future<void> _register() async {
    // Si ya estaba escuchando, no se suscribe dos veces
    if (_subscriptions.isNotEmpty) return;
    final FirebaseMessaging messaging = FirebaseMessaging.instance;

    final String? token = await messaging.getToken();
    if (token != null) await _saveToken(token);

    // FCM puede cambiar el token (reinstalar, borrar datos...)
    _subscriptions.add(messaging.onTokenRefresh.listen(_saveToken));
    // App abierta: Android no pinta la notificación, la enseñamos nosotros
    _subscriptions.add(FirebaseMessaging.onMessage.listen(_showInApp));
    // App en segundo plano y el usuario toca la notificación
    _subscriptions.add(
      FirebaseMessaging.onMessageOpenedApp.listen(_openPerfume),
    );

    // App cerrada y el usuario la abrió tocando la notificación
    final RemoteMessage? initial = await messaging.getInitialMessage();
    if (initial != null) _openPerfume(initial);
  }

  /// Lo llama AuthService.signOut() ANTES de cerrar la sesión: hace falta la
  /// sesión para poder borrar el token de Firestore.
  Future<void> stop() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();

    final String? uid = _uid;
    final String? token = _token;
    _uid = null;
    _token = null;
    if (uid == null || token == null) return;

    try {
      await _devices(uid).doc(token).delete();
      // El token también se anula en FCM: este móvil no recibirá más avisos
      // de esta cuenta aunque el borrado de arriba hubiera fallado
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('PushService.stop: $e');
    }
  }

  CollectionReference<Map<String, dynamic>> _devices(String uid) =>
      _db.collection('users').doc(uid).collection('devices');

  Future<void> _saveToken(String token) async {
    final String? uid = _uid;
    if (uid == null) return;

    // Si el token cambia, el viejo ya no sirve
    final String? old = _token;
    if (old != null && old != token) {
      await _devices(uid).doc(old).delete();
    }

    // El ID del documento es el token: las reglas exigen que coincidan
    await _devices(uid).doc(token).set({
      'token': token,
      'platform': 'android',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _token = token;
  }

  void _showInApp(RemoteMessage message) {
    final RemoteNotification? notification = message.notification;
    if (notification == null) return;

    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(notification.body ?? notification.title ?? ''),
        action: SnackBarAction(
          label: 'Ver',
          onPressed: () => _openPerfume(message),
        ),
      ),
    );
  }

  void _openPerfume(RemoteMessage message) {
    final String? perfumeId = message.data['perfumeId'] as String?;
    if (message.data['type'] != 'price_drop' || perfumeId == null) return;

    // Sin "extra": la pantalla de detalle carga el perfume por su ID.
    // Tras el primer frame, por si la app aún está arrancando.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppRoutes.appRouter.go('${AppRoutes.explore}/detail/$perfumeId');
    });
    WidgetsBinding.instance.scheduleFrame();
  }
}
