import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../routes/app_routes.dart';
import '../services/auth_service.dart';
import '../theme/theme_context.dart';

/// Botón de usuario de la barra superior.
/// - Con cuenta: círculo con la inicial, abre el perfil.
/// - Invitado: círculo con borde y un icono de persona, lleva a iniciar
///   sesión. Tiene la misma forma para que se vea que es el botón de perfil.
/// Solo escucha a Firebase Auth; no lee nada de Firestore.
class UserAvatarButton extends StatelessWidget {
  const UserAvatarButton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDesktop = context.isDesktop;
    // Diámetro del círculo: 42 en escritorio, 36 en móvil.
    final size = isDesktop ? 42.0 : 36.0;

    return StreamBuilder<User?>(
      stream: AuthService().authStateChanges,
      builder: (context, snapshot) {
        final user = snapshot.data;

        if (user != null && !user.isAnonymous) {
          final initial = _initialOf(user); //Inicial de auth
          return _CircleButton(
            size: size,
            tooltip: 'Perfil',
            onPressed: () => context.push(AppRoutes.profile),
            child: CircleAvatar(
              radius: size / 2,
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: initial == null
                  ? Icon(Symbols.person, size: size * 0.55)
                  : Text(
                      initial,
                      style: TextStyle(
                        fontSize: isDesktop ? 17 : 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          );
        }

        // Invitado (o sin sesión).
        // En próximos pasos del rediseño esto abrirá una hoja de acceso en lugar
        // de ir a la pantalla de login.
        return _CircleButton(
          size: size,
          tooltip: 'Iniciar sesión',
          onPressed: () => context.push(AppRoutes.login),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.outline, width: 1.5),
            ),
            child: Icon(
              Symbols.person,
              size: size * 0.55,
              color: colors.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }

  /// Inicial en mayúscula de auth: primero del nombre, si no del correo.
  /// Devuelve null si no hay ninguno de los dos.
  static String? _initialOf(User user) {
    final name = user.displayName?.trim() ?? '';
    if (name.isNotEmpty) return name.characters.first.toUpperCase();
    final email = user.email?.trim() ?? '';
    if (email.isNotEmpty) return email.characters.first.toUpperCase();
    return null;
  }
}

/// Botón redondo del tamaño exacto del círculo, con tooltip y efecto.
class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.size,
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final double size;
  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: size, height: size),
      icon: child,
    );
  }
}
