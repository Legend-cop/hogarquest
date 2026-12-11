# hogarquest

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.


## Animaciones visuales

Esta edición incluye movimiento pensado para niños: entrada suave de tarjetas, botones con respuesta elástica, transiciones entre secciones, barras de progreso animadas, podio ascendente, destellos en el inicio y celebraciones con mascota, confeti, sonido y vibración. Las animaciones respetan la opción del sistema para reducir movimiento.

## Uso sin conexión

La app conserva una copia local de los datos y guarda los cambios en una cola por hogar para sincronizarlos cuando vuelva la conexión. Las notificaciones pendientes también se conservan y se reintentan; el servidor registra sus identificadores para evitar duplicados. Inicia sesión con internet y espera a que carguen los datos al menos una vez; en la web, esto también permite guardar la aplicación y sus recursos en el navegador. Crear o validar una sesión con Google requiere conexión; las notificaciones push y la sincronización entre dispositivos se entregan al recuperar la conexión.

### Comprobar localmente

```bash
flutter pub get
dart format lib
flutter analyze
flutter run
```

Prueba especialmente el splash, los seis botones inferiores, **HECHA** en Mis tareas y el podio de Ranking.

Para una compilación web que pueda abrirse offline después de la primera visita, ejecuta `flutter build web --no-web-resources-cdn` y luego `dart run tool/generate_offline_worker.dart`.


## Dirección visual Playful Quest
Paleta Aventura alegre (#22C55E, #38BDF8, #FACC15, #FB7185), títulos Outfit, textos Figtree, fondo cálido, tarjetas tipo juguete y navegación elevada. La lógica y los recorridos originales no cambian.
