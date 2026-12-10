import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/assignment.dart';
import '../models/task.dart';
import '../models/user.dart';
import '../providers/app_provider.dart';
import '../services/celebration_service.dart';
import '../services/gamification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/charts.dart';
import '../widgets/confetti.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/hq_logo.dart';
import '../widgets/level_progress.dart';
import '../widgets/mascots.dart';
import '../widgets/user_avatar.dart';
import 'navegacion_principal.dart' show ControlPestanas;

/// Fecha en mayúsculas y español: "VIERNES, 25 DE SEPTIEMBRE".
String fechaEnMayusculas([DateTime? fecha]) {
  const dias = [
    'LUNES',
    'MARTES',
    'MIÉRCOLES',
    'JUEVES',
    'VIERNES',
    'SÁBADO',
    'DOMINGO',
  ];
  const meses = [
    'ENERO',
    'FEBRERO',
    'MARZO',
    'ABRIL',
    'MAYO',
    'JUNIO',
    'JULIO',
    'AGOSTO',
    'SEPTIEMBRE',
    'OCTUBRE',
    'NOVIEMBRE',
    'DICIEMBRE',
  ];
  final f = fecha ?? DateTime.now();
  return '${dias[f.weekday - 1]}, ${f.day} DE ${meses[f.month - 1]}';
}

String _fechaCorta(DateTime fecha) {
  const meses = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];
  return '${fecha.day} ${meses[fecha.month - 1]}';
}

class InicioScreen extends StatefulWidget {
  const InicioScreen({super.key});

  @override
  State<InicioScreen> createState() => _InicioScreenState();
}

class _InicioScreenState extends State<InicioScreen> {
  late AppProvider _provider;

  @override
  void initState() {
    super.initState();
    _provider = context.read<AppProvider>();
    _provider.addListener(_onChange);
  }

  @override
  void dispose() {
    _provider.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  bool _cumpleLanzado = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lanzarCumpleSiAplica();
  }

  /// Si el usuario actual cumple años hoy, lanza confeti y suena una vez al día.
  Future<void> _lanzarCumpleSiAplica() async {
    if (_cumpleLanzado) return;
    final user = context.read<AppProvider>().usuarioActual;
    if (user == null || !user.esCumpleanosHoy) return;
    final prefs = await SharedPreferences.getInstance();
    final hoy = DateTime.now();
    final key = 'hq_cumple_${hoy.year}-${hoy.month}-${hoy.day}';
    if (prefs.getBool(key) == true) {
      _cumpleLanzado = true;
      return;
    }
    _cumpleLanzado = true;
    await prefs.setBool(key, true);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        lanzarConfeti(context);
        CelebrationService.instance.success();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppProvider>();
    final user = app.usuarioActual;
    if (user == null) return const SizedBox.shrink();
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          app.refrescar();
          await Future<void>.delayed(const Duration(milliseconds: 400));
        },
        child: user.esAdmin
            ? _AdminHomeView(app: app)
            : _ChildHomeView(app: app, user: user),
      ),
    );
  }
}

// =====================================================================
// INICIO ADMIN — igual a AdminHomeScreen de la referencia
// =====================================================================
class _AdminHomeView extends StatefulWidget {
  final AppProvider app;
  const _AdminHomeView({required this.app});

  @override
  State<_AdminHomeView> createState() => _AdminHomeViewState();
}

class _AdminHomeViewState extends State<_AdminHomeView> {
  Map<String, Object?>? _est;
  List<(Task, Assignment, User)> _pendientes = const [];
  List<(DateTime, int)> _puntosPorDia = const [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onCambio);
    _cargar();
  }

  void _onCambio() {
    if (mounted) _cargar();
  }

  Future<void> _cargar() async {
    try {
      final futuros = await Future.wait([
        widget.app.estadisticas(),
        widget.app.pendientesDeAprobacion(),
        widget.app.aprobacionesPorDiaGlobal(dias: 21),
      ]);
      if (!mounted) return;
      setState(() {
        _est = futuros[0] as Map<String, Object?>;
        _pendientes = futuros[1] as List<(Task, Assignment, User)>;
        _puntosPorDia = futuros[2] as List<(DateTime, int)>;
        _cargando = false;
      });
    } catch (error) {
      debugPrint('No se pudo cargar el inicio de administrador: $error');
      if (!mounted) return;
      setState(() => _cargando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudieron cargar las estadísticas del inicio.'),
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_onCambio);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final user = app.usuarioActual;
    if (user == null) return const SizedBox.shrink();
    if (_cargando && _est == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final est = _est ?? const <String, Object?>{};
    final integrantes = (est['usuarios'] as int?) ?? 0;
    final totalPuntos = (est['totalPuntos'] as int?) ?? 0;
    final tareasActivas = (est['tareasActivas'] as int?) ?? 0;
    final pendientes = _pendientes.length;
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final indiceHoy = ahora.weekday % 7;
    final inicioSemana = hoy.subtract(Duration(days: indiceHoy));
    final puntosPorFecha = {
      for (final (fecha, puntos) in _puntosPorDia)
        DateTime(fecha.year, fecha.month, fecha.day): puntos,
    };
    final puntosSemana = List.generate(7, (i) {
      final fecha = inicioSemana.add(Duration(days: i));
      return (fecha, puntosPorFecha[fecha] ?? 0);
    });
    final puntosEstaSemana = List.generate(indiceHoy + 1, (i) {
      final fecha = inicioSemana.add(Duration(days: i));
      return puntosPorFecha[fecha] ?? 0;
    }).fold<int>(0, (total, puntos) => total + puntos);
    final puntosSemanaAnterior = List.generate(indiceHoy + 1, (i) {
      final fecha = inicioSemana.subtract(Duration(days: 7 - i));
      return puntosPorFecha[fecha] ?? 0;
    }).fold<int>(0, (total, puntos) => total + puntos);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // Cabecera: logo + chip de XP.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const HqLogo(size: 32),
                    const SizedBox(width: 8),
                    Text(
                      'HogarQuest',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textoTema(context),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Text('✨', style: TextStyle(fontSize: 16)),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: esOscuro(context)
                        ? AppColors.amarilloFondoOscuro
                        : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: esOscuro(context)
                          ? AppColors.amarilloOscuro
                          : const Color(0xFFFDE68A),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.bolt,
                        color: AppColors.amarillo,
                        size: 18,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${user.puntosTotales} XP',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.amarillo,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            // Fecha + saludo + campana de notificaciones.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fechaEnMayusculas(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.verde,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '¡Hola, ${user.nombre}!',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: textoTema(context),
                            ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: superficieTema(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: esOscuro(context)
                          ? Colors.white24
                          : AppColors.linea,
                    ),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.notifications_outlined,
                          color: textoTema(context),
                        ),
                        tooltip: 'Pendientes de aprobación',
                        onPressed: () => ControlPestanas.abrirTareas(
                          mostrarAprobaciones: true,
                        ),
                      ),
                      if (pendientes > 0)
                        Positioned(
                          right: 10,
                          top: 10,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: AppColors.rojo,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 10.0;
                final columnas = constraints.maxWidth >= 720 ? 4 : 2;
                final anchoTarjeta =
                    (constraints.maxWidth - gap * (columnas - 1)) / columnas;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    SizedBox(
                      width: anchoTarjeta,
                      child: _MetricMini(
                        '$integrantes',
                        'Integrantes',
                        Icons.groups_rounded,
                        esOscuro(context)
                            ? azulFondoTema(context)
                            : const Color(0xFFBDEEFF),
                        AppColors.azul,
                      ),
                    ),
                    SizedBox(
                      width: anchoTarjeta,
                      child: _MetricMini(
                        '$pendientes',
                        'Pendientes',
                        Icons.notifications_active_rounded,
                        esOscuro(context)
                            ? amarilloFondoTema(context)
                            : const Color(0xFFFFF0A6),
                        AppColors.amarilloOscuro,
                      ),
                    ),
                    SizedBox(
                      width: anchoTarjeta,
                      child: _MetricMini(
                        '$totalPuntos',
                        'Puntos XP',
                        Icons.star_rounded,
                        esOscuro(context)
                            ? verdeFondoTema(context)
                            : const Color(0xFFC8F7CB),
                        AppColors.verde,
                      ),
                    ),
                    SizedBox(
                      width: anchoTarjeta,
                      child: _MetricMini(
                        '$tareasActivas',
                        'Tareas',
                        Icons.task_alt_rounded,
                        esOscuro(context)
                            ? rosaFondoTema(context)
                            : const Color(0xFFFFD8E4),
                        const Color(0xFFEC4899),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            Text(
              'Accesos rápidos',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: textoTema(context),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _QuickAccessCard(
                    icon: Icons.person_add_alt_1,
                    title: 'Integrantes',
                    iconColor: const Color(0xFF27B6EE),
                    backgroundColor: const Color(0xFFE8F8FC),
                    iconBackgroundColor: const Color(0xFFC5F1FC),
                    onTap: () =>
                        Navigator.of(context).pushNamed('/admin/usuarios'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _QuickAccessCard(
                    icon: Icons.calendar_month_outlined,
                    title: 'Tareas',
                    iconColor: AppColors.verde,
                    backgroundColor: const Color(0xFFE4F3EA),
                    iconBackgroundColor: const Color(0xFFBFF2C9),
                    onTap: () => ControlPestanas.abrirTareas(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _QuickAccessCard(
                    icon: Icons.card_giftcard,
                    title: 'Premios',
                    iconColor: AppColors.amarilloOscuro,
                    backgroundColor: const Color(0xFFFFF6D6),
                    iconBackgroundColor: const Color(0xFFFFE9A3),
                    onTap: () => ControlPestanas.index.value =
                        ControlPestanas.premiosDe(true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: superficieTema(context),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: esOscuro(context)
                      ? Colors.white24
                      : const Color(0xFFD4E5DA),
                  width: 1.5,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aprobaciones de tareas',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: textoTema(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Esta semana',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: textoSuaveTema(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _TrendPill(
                        puntosActuales: puntosEstaSemana,
                        puntosAnteriores: puntosSemanaAnterior,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  BarChart(
                    data: puntosSemana,
                    valueLabel: (cantidad) =>
                        '$cantidad ${cantidad == 1 ? 'tarea' : 'tareas'}',
                    labelFor: (fecha) => const [
                      'D',
                      'L',
                      'M',
                      'X',
                      'J',
                      'V',
                      'S',
                    ][fecha.weekday % 7],
                    barHeight: 100,
                    solidBars: true,
                    flatBottomBars: true,
                    showBaseline: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _ApprovalShortcut(
              pendingCount: pendientes,
              onTap: () =>
                  ControlPestanas.abrirTareas(mostrarAprobaciones: true),
            ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalShortcut extends StatelessWidget {
  final int pendingCount;
  final VoidCallback onTap;

  const _ApprovalShortcut({required this.pendingCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final tienePendientes = pendingCount > 0;
    final titulo = tienePendientes
        ? '¡$pendingCount tarea${pendingCount == 1 ? '' : 's'} '
              '${pendingCount == 1 ? 'espera' : 'esperan'} tu aprobación!'
        : '¡Todo al día!';
    final subtitulo = tienePendientes
        ? 'Revísalas para sumar XP familiar'
        : 'No tienes tareas pendientes por aprobar.';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: esOscuro(context)
                ? const Color(0xFF003C2C)
                : const Color(0xFF00543F),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.13),
                offset: const Offset(0, 5),
                blurRadius: 10,
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFC400),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Color(0xFF173B2F),
                  size: 29,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tarjeta métrica adaptable con icono, valor destacado y etiqueta legible.
class _MetricMini extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final Color bgColor;
  final Color accentColor;
  const _MetricMini(
    this.value,
    this.label,
    this.icon,
    this.bgColor,
    this.accentColor,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 120;
        const radius = 16.0;
        final foreground = esOscuro(context)
            ? Colors.white
            : AppColors.verdeProfundo;
        final labelColor = esOscuro(context)
            ? Colors.white70
            : AppColors.grisOscuro;
        final iconBox = Container(
          width: compact ? 34 : 50,
          height: compact ? 34 : 50,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(compact ? 11 : 15),
          ),
          child: Icon(icon, size: compact ? 20 : 26, color: accentColor),
        );
        final valueText = Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontSize: compact ? 23 : 25,
            height: 1,
            fontWeight: FontWeight.w900,
            color: foreground,
          ),
        );
        final labelText = Text(
          label.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 9 : 12,
            height: 1,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.15,
            color: labelColor,
          ),
        );

        return Semantics(
          label: '$label: $value',
          child: Container(
            height: compact ? 116 : 92,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.38),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: esOscuro(context)
                      ? Colors.black.withValues(alpha: 0.22)
                      : const Color(0xFFD7E5DC),
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 4,
                    decoration: const BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(radius),
                      ),
                    ).copyWith(color: accentColor),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 10 : 12,
                    compact ? 9 : 12,
                    compact ? 10 : 12,
                    compact ? 9 : 10,
                  ),
                  child: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Icon(icon, size: 22, color: accentColor),
                            valueText,
                            labelText,
                          ],
                        )
                      : Row(
                          children: [
                            iconBox,
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  valueText,
                                  const SizedBox(height: 5),
                                  labelText,
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Acceso rápido de la referencia: tarjeta blanca con icono en círculo tintado.
class _QuickAccessCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final Color iconColor;
  final Color backgroundColor;
  final Color iconBackgroundColor;
  final VoidCallback onTap;
  const _QuickAccessCard({
    required this.icon,
    required this.title,
    required this.iconColor,
    required this.backgroundColor,
    required this.iconBackgroundColor,
    required this.onTap,
  });

  @override
  State<_QuickAccessCard> createState() => _QuickAccessCardState();
}

class _QuickAccessCardState extends State<_QuickAccessCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final isDark = esOscuro(context);
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: reduced ? 1 : (_down ? 0.95 : 1),
        duration: const Duration(milliseconds: 130),
        child: Container(
          height: 124,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? AppColors.superficieOscura : widget.backgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? Colors.white24
                  : widget.iconColor.withValues(alpha: 0.22),
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.2)
                    : const Color(0xFFD5E5DC),
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: isDark
                      ? widget.iconColor.withValues(alpha: 0.16)
                      : widget.iconBackgroundColor,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(widget.icon, color: widget.iconColor, size: 28),
              ),
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: textoTema(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// INICIO NIÑO — igual a ChildHomeScreen de la referencia
// =====================================================================
class _ChildHomeView extends StatefulWidget {
  final AppProvider app;
  final User user;
  const _ChildHomeView({required this.app, required this.user});

  @override
  State<_ChildHomeView> createState() => _ChildHomeViewState();
}

class _ChildHomeViewState extends State<_ChildHomeView> {
  List<(Task, Assignment)> _hoy = const [];
  List<(DateTime, int)> _puntosPorDia = const [];
  List<(DateTime, int)> _puntos84 = const [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onCambio);
    _cargar();
  }

  void _onCambio() {
    if (mounted) _cargar();
  }

  Future<void> _cargar() async {
    try {
      final f = await Future.wait([
        widget.app.tareasPendientesDeHoy(widget.user.id!),
        widget.app.puntosPorDia(widget.user.id!, dias: 30),
        widget.app.puntosPorDia(widget.user.id!, dias: 84),
      ]);
      if (!mounted) return;
      setState(() {
        _hoy = f[0] as List<(Task, Assignment)>;
        _puntosPorDia = f[1] as List<(DateTime, int)>;
        _puntos84 = f[2] as List<(DateTime, int)>;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_onCambio);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }
    final n = _hoy.length;
    final avatarColor = UserAvatar.colorDe(user);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fechaEnMayusculas(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.verde,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '¡Hola, ${user.nombre}!',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: textoTema(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 48,
                  height: 48,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: esOscuro(context)
                        ? AppColors.superficieOscura
                        : Colors.white,
                    border: Border.all(
                      color: avatarColor.withValues(alpha: 0.25),
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A425C4D),
                        offset: Offset(0, 3),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                  child: UserAvatar(
                    user: user,
                    radius: 20,
                    fallbackColor: Color.lerp(Colors.white, avatarColor, 0.2)!,
                    initialsColor: avatarColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Banner ámbar de pendientes (clicable → Tareas).
            GestureDetector(
              onTap: () => ControlPestanas.index.value = 1,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: amarilloFondoTema(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFF4C51D), width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33E6B900),
                      offset: Offset(0, 4),
                      blurRadius: 0,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      height: 92,
                      child: MascotWidget(
                        mascota: mascotaDeUser(user),
                        size: 86,
                        flotante: true,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n > 0
                                ? '¡Tienes $n tarea${n == 1 ? '' : 's'} pendiente${n == 1 ? '' : 's'} hoy!'
                                : '¡Todo listo por hoy!',
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.15,
                              fontWeight: FontWeight.w900,
                              color: textoTema(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            n > 0
                                ? 'Completa primero las vencidas para desbloquear premios.'
                                : 'Excelente trabajo. ¡Sigue así!',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              color: textoSuaveTema(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _ComenzarTareasButton(
              onPressed: () => ControlPestanas.index.value = 1,
            ),
            const SizedBox(height: 24),
            DuoCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  LevelProgress(
                    puntos: user.puntosTotales,
                    nivel: GamificationService.nivelPara(user.puntosTotales),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _HomeStatCard(
                          icon: Icons.local_fire_department_outlined,
                          value:
                              '${user.racha} ${user.racha == 1 ? 'día' : 'días'}',
                          label: 'DE RACHA',
                          background: verdeFondoTema(context),
                          accent: AppColors.verde,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _HomeStatCard(
                          icon: Icons.bolt_outlined,
                          value: '${user.puntosTotales} XP',
                          label: 'ACUMULADO',
                          background: azulFondoTema(context),
                          accent: AppColors.azul,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const _TituloSeccion('Mi actividad', complemento: '(30 días)'),
            _HomeDataCard(
              child: BarChart(
                data: _puntosPorDia,
                barHeight: 140,
                slotWidth: 21,
                sparseLabels: true,
                labelFor: _fechaCorta,
                highlightIndex: _puntosPorDia.isEmpty
                    ? null
                    : _puntosPorDia.length - 1,
              ),
            ),
            const SizedBox(height: 20),
            const _TituloSeccion(
              'Mapa de constancia',
              complemento: '12 semanas',
              accent: AppColors.azul,
            ),
            _HomeDataCard(
              child: StreakHeatmap(
                data: _puntos84,
                semanas: 12,
                mostrarLeyenda: false,
                mostrarDias: false,
                tamanoCelda: 43,
                espacioCeldas: 7,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComenzarTareasButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _ComenzarTareasButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72,
    width: double.infinity,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.verdeOscuro,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onPressed,
            child: Ink(
              decoration: BoxDecoration(
                color: AppColors.verde,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.rocket_launch_outlined,
                    color: AppColors.verdeProfundo,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'COMENZAR TAREAS',
                    style: TextStyle(
                      color: AppColors.verdeProfundo,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _HomeStatCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color background;
  final Color accent;

  const _HomeStatCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.background,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) => Container(
    height: 124,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: accent, size: 23),
        const Spacer(),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: textoTema(context),
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: textoSuaveTema(context),
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.3,
          ),
        ),
      ],
    ),
  );
}

class _TituloSeccion extends StatelessWidget {
  final String texto;
  final String? complemento;
  final Color accent;

  const _TituloSeccion(
    this.texto, {
    this.complemento,
    this.accent = AppColors.verde,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 26,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 9),
          Text(
            texto,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: textoTema(context),
            ),
          ),
          if (complemento != null && complemento!.startsWith('(')) ...[
            const SizedBox(width: 5),
            Text(
              complemento!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: textoSuaveTema(context),
              ),
            ),
          ] else if (complemento != null) ...[
            const Spacer(),
            Text(
              complemento!,
              style: TextStyle(
                color: textoSuaveTema(context),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HomeDataCard extends StatelessWidget {
  final Widget child;

  const _HomeDataCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final oscuro = esOscuro(context);
    return Container(
      decoration: BoxDecoration(
        color: oscuro ? AppColors.superficieOscura : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: oscuro
              ? AppColors.grisMedio.withValues(alpha: 0.3)
              : const Color(0xFFD4E7DC),
          width: 2,
        ),
        boxShadow: oscuro
            ? const []
            : const [BoxShadow(color: Color(0xFFD5E5DC), offset: Offset(0, 5))],
      ),
      padding: const EdgeInsets.all(18),
      child: child,
    );
  }
}

/// Chip con la variación porcentual de la última semana vs. la anterior.
class _TrendPill extends StatelessWidget {
  final int puntosActuales;
  final int puntosAnteriores;

  const _TrendPill({
    required this.puntosActuales,
    required this.puntosAnteriores,
  });

  @override
  Widget build(BuildContext context) {
    if (puntosAnteriores <= 0) {
      final texto = puntosActuales > 0 ? 'NUEVO' : 'SIN DATOS';
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: verdeFondoTema(context),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          texto,
          style: TextStyle(
            color: esOscuro(context) ? AppColors.verde : AppColors.verdeOscuro,
            fontWeight: FontWeight.w900,
            fontSize: 11,
          ),
        ),
      );
    }

    final cambio =
        ((puntosActuales - puntosAnteriores) * 100 / puntosAnteriores).round();
    final positivo = cambio >= 0;
    final color = positivo ? AppColors.verdeOscuro : AppColors.rojo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${positivo ? '+' : ''}$cambio%',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w900,
          fontSize: 11,
        ),
      ),
    );
  }
}
