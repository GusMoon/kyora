import 'package:flutter/material.dart';

import '../../theme.dart';
import '../hud/hud_tokens.dart';

/// Abre un **formulario a pantalla completa** (ronda 18): lo que se escribe es lo único que se ve. Es una ruta **opaca** (lo de atrás deja de
/// pintarse y no se mueve al subir el teclado), con un velo casi negro sobre el fondo, una barra arriba («✕» y el título) y el contenido de
/// [builder] desplazable y anclado arriba. El `Scaffold` se encoge con el **teclado del teléfono**, así el campo enfocado y el botón de
/// guardar quedan siempre a la vista. Devuelve lo que el formulario pase a `Navigator.pop` (o `null` al cerrar con «✕» o «atrás»).
///
/// Tiene la misma forma que `showFocusPanel` para cambiar uno por otro sin tocar el formulario.
Future<T?> showFormPage<T>(BuildContext context, {required WidgetBuilder builder, String? title, double maxWidth = 560}) =>
    Navigator.of(context, rootNavigator: true).push<T>(FormPageRoute<T>(builder: builder, title: title, maxWidth: maxWidth));

/// La ruta de [showFormPage].
class FormPageRoute<T> extends PageRoute<T> {
  FormPageRoute({required this.builder, this.title, this.maxWidth = 560});

  final WidgetBuilder builder;
  final String? title;
  final double maxWidth;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      FormPage(title: title, maxWidth: maxWidth, child: Builder(builder: builder));

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(curved), child: child),
    );
  }
}

/// La pantalla de un formulario (ver [showFormPage]).
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.child, this.title, this.maxWidth = 560});

  final Widget child;
  final String? title;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final title = this.title;
    return ColoredBox(
      key: const Key('form-page'),
      // casi opaco: la sección de atrás ya no se pinta, pero el fondo de pantalla queda insinuado
      color: Hud.solidVeil,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('form-page-close'),
                      tooltip: 'Cerrar',
                      icon: Icon(Icons.close_rounded, color: c.ink),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 4),
                    if (title != null)
                      Expanded(
                        child: Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hud.title(context, size: 15)),
                      ),
                  ],
                ),
              ),
              Container(height: 1, color: Hud.line),
              const SizedBox(height: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    // los formularios traen su propio desplazamiento (reciben un alto acotado: lo que queda sobre el teclado)
                    child: child,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
