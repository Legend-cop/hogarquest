import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;
import 'package:provider/provider.dart';

import '../db/photo_picker.dart';
import '../db/photo_store.dart';
import '../db/upload_client.dart';
import '../providers/app_provider.dart';
import 'ajustes_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/color_avatar_picker.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/hq_design.dart';
import '../widgets/insignia_tarjeta.dart';
import '../widgets/mascots.dart';
import '../widgets/user_avatar.dart';
import '../models/user.dart';
import '../models/badge.dart' as badge_model;
import '../models/assignment.dart';
import '../models/castigo.dart';
import '../models/task.dart';
import '../services/gamification_service.dart';

class PerfilScreen extends StatefulWidget {
  const PerfilScreen({super.key});

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen> {
  final _nombreController = TextEditingController();
  final _colorTemaController = TextEditingController();
  bool _editando = false;
  User? _ultimoUsuario;
  AppProvider? _provider;
  String _liga = 'Bronce';

  @override
  void initState() {
    super.initState();
    _colorTemaController.addListener(_onColorPreviewChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _provider = context.read<AppProvider>();
      _provider!.addListener(_onChange);
      final user = _provider!.usuarioActual;
      if (user != null) {
        _nombreController.text = user.nombre;
        _colorTemaController.text = user.colorTema;
        _ultimoUsuario = user;
      }
      _cargarLiga();
    });
  }

  /// Liga del usuario: depende de sus puntos acumulados (escalera de 20).
  void _cargarLiga() {
    final user = context.read<AppProvider>().usuarioActual;
    if (user == null) return;
    setState(() => _liga = GamificationService.ligaDe(user.puntosTotales));
  }

  void _onColorPreviewChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _provider?.removeListener(_onChange);
    _colorTemaController.removeListener(_onColorPreviewChanged);
    _nombreController.dispose();
    _colorTemaController.dispose();
    super.dispose();
  }

  void _onChange() {
    final app = context.read<AppProvider>();
    final u = app.usuarioActual;
    if (u != null && _ultimoUsuario != null) {
      final m = _ultimoUsuario!;
      if (m.nombre == u.nombre &&
          m.foto == u.foto &&
          m.fotoLocal == u.fotoLocal &&
          m.colorTema == u.colorTema &&
          m.puntos == u.puntos &&
          m.puntosTotales == u.puntosTotales &&
          m.nivel == u.nivel &&
          m.mascota == u.mascota &&
          m.racha == u.racha) {
        return;
      }
    }
    _ultimoUsuario = u;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  /// Abre la galería de mascotas y, si el niño elige una, la guarda en su
  /// perfil (se sincroniza al instante con la mascota flotante y la cabecera).
  Future<void> _elegirMascota() async {
    final app = context.read<AppProvider>();
    final user = app.usuarioActual;
    if (user == null) return;
    final actual = mascotaDeUser(user);
    // El admin elige entre sus 4 mascotas exclusivas (todas disponibles y
    // sin requisitos); los integrantes usan el sistema de desbloqueo.
    if (user.esAdmin) {
      if (!mounted) return;
      final nueva = await elegirMascotaSheet(
        context,
        actual,
        desbloqueadas: mascotasSoloAdmin,
        visibles: mascotasSoloAdmin,
        nivel: 0,
        puntos: 0,
        tareas: 0,
        insignias: 0,
      );
      if (nueva == null || nueva == actual || !mounted) return;
      await app.editarUsuario(user.copyWith(mascota: nueva.name));
      return;
    }
    final nivel = GamificationService.nivelPara(user.puntosTotales);
    final historial = await app.historialDe(user.id!);
    final insignias = await app.insigniasDe(user.id!);
    if (!mounted) return;
    final tareas = historial.length;
    final nInsignias = insignias.length;
    final desbloqueadas = mascotasDesbloqueadas(
      nivel: nivel,
      puntos: user.puntosTotales,
      tareas: tareas,
      insignias: nInsignias,
    );
    final nueva = await elegirMascotaSheet(
      context,
      actual,
      desbloqueadas: desbloqueadas,
      nivel: nivel,
      puntos: user.puntosTotales,
      tareas: tareas,
      insignias: nInsignias,
    );
    if (nueva == null || nueva == actual || !mounted) return;
    await app.editarUsuario(user.copyWith(mascota: nueva.name));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppProvider>();
    final user = app.usuarioActual;
    if (user == null) return const SizedBox.shrink();
    final nombreParaAvatar = user.nombre.trim();
    final iniciales = nombreParaAvatar.isEmpty
        ? '?'
        : nombreParaAvatar
              .substring(
                0,
                nombreParaAvatar.length < 2 ? nombreParaAvatar.length : 2,
              )
              .toUpperCase();
    final colorAvatar = _editando
        ? UserAvatar.colorPorClave(_colorTemaController.text) ??
              UserAvatar.colorDe(user)
        : UserAvatar.colorDe(user);
    final fondoAvatar = esOscuro(context)
        ? Color.lerp(AppColors.superficieOscura, colorAvatar, 0.22)!
        : Color.lerp(Colors.white, colorAvatar, 0.14)!;
    final fondoNivel = esOscuro(context)
        ? Color.lerp(AppColors.superficieOscura, colorAvatar, 0.18)!
        : Color.lerp(Colors.white, colorAvatar, 0.12)!;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReferenciaTitulo(
                user.esAdmin
                    ? 'TU CUARTEL GENERAL'
                    : 'PERFIL DE ${user.nombre.toUpperCase()}',
                'Mi perfil',
                actions: [
                  if (user.esAdmin)
                    _BotonIcono(icon: Icons.settings, onTap: _irAjustes)
                  else
                    Container(
                      width: 48,
                      height: 48,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFE0ECE4),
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
                      child: CircleAvatar(
                        backgroundColor: const Color(0xFFC9F4D6),
                        child: Text(
                          iniciales,
                          style: const TextStyle(
                            color: AppColors.verde,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: fondoAvatar,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: _AvatarCard(
                  user: user,
                  colorAvatar: colorAvatar,
                  fondoNivel: fondoNivel,
                  onCambiarFoto: user.esAdmin ? _cambiarFoto : null,
                  editando: _editando,
                  onEditar: () => setState(() => _editando = true),
                  onMascota: _elegirMascota,
                ),
              ),
              const SizedBox(height: 16),
              if (_editando)
                _InfoCard(
                  user: user,
                  editando: _editando,
                  nombreController: _nombreController,
                  colorTemaController: _colorTemaController,
                  onGuardado: () => setState(() => _editando = false),
                )
              else
                _MetricasRow(user: user, liga: _liga),
              const SizedBox(height: 16),
              _MedalleroSection(user: user),
              if (!user.esAdmin && !_editando) ...[
                const SizedBox(height: 16),
                const Text(
                  'Castigos',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                _CastigosSection(userId: user.id!),
              ],
              const SizedBox(height: 20),
              DuoButton(
                label: 'Cerrar sesión',
                icon: Icons.logout,
                color: AppColors.rojo,
                borderColor: AppColors.rojoOscuro,
                onPressed: () => _cerrarSesion(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _irAjustes() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AjustesScreen()),
    );
  }

  Future<void> _cambiarFoto() async {
    try {
      final resultado = await elegirFoto();
      if (resultado == null) return;
      final (bytes, mime) = resultado;
      if (!mounted) return;
      final app = context.read<AppProvider>();
      final user = app.usuarioActual;
      if (user == null) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Subiendo foto…')));
      final local = await PhotoStore.guardarBytes(bytes);
      final url = await UploadClient().subirFoto(bytes, mime: mime);
      if (!mounted) return;
      if (url == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Foto guardada en este dispositivo. Se subirá al tener internet.',
            ),
          ),
        );
      }
      await app.editarUsuario(
        user.copyWith(foto: url ?? user.foto, fotoLocal: local),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('¡Foto actualizada!')));
      }
    } catch (e) {
      debugPrint('Error al elegir foto: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo elegir la foto: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _cerrarSesion(BuildContext context) async {
    final app = context.read<AppProvider>();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Seguro que quieres salir?'),
        actions: [
          DialogActions(
            onCancel: () => Navigator.pop(ctx, false),
            primary: DuoButton(
              fullWidth: false,
              color: AppColors.rojo,
              borderColor: AppColors.rojoOscuro,
              onPressed: () => Navigator.pop(ctx, true),
              label: 'Salir',
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      app.logout();
    }
  }
}

/// Tarjeta de presentación centrada con avatar, nivel, nombre y acciones.
class _AvatarCard extends StatelessWidget {
  final User user;
  final Color colorAvatar;
  final Color fondoNivel;
  final VoidCallback? onCambiarFoto;
  final bool editando;
  final VoidCallback onEditar;
  final VoidCallback? onMascota;
  const _AvatarCard({
    required this.user,
    required this.colorAvatar,
    required this.fondoNivel,
    this.onCambiarFoto,
    required this.editando,
    required this.onEditar,
    this.onMascota,
  });

  @override
  Widget build(BuildContext context) {
    final subtitulo = user.esAdmin
        ? 'Administrador del Hogar'
        : '${GamificationService.nombreNivel(user.nivel)} · ${user.edad} años';
    // Los niños llevan su mascota como avatar de perfil: es interactiva
    // (salta y habla al tocarla) y da más protagonismo a su compañero.
    final mascota = mascotaDeUser(user);
    final mascotaOnTap = onMascota;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Conserva accesibles la edición del perfil y el cambio de mascota.
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (!editando) ...[
              _BotonIcono(icon: Icons.edit_outlined, onTap: onEditar),
              const SizedBox(width: 8),
            ],
            if (mascotaOnTap != null) ...[
              _BotonIcono(icon: Icons.pets, onTap: mascotaOnTap),
            ],
          ],
        ),
        const SizedBox(height: 4),
        // Foto centrada (admin) o mascota centrada (niño).
        Center(
          child: GestureDetector(
            onTap: onCambiarFoto,
            child: user.esAdmin
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFFE0ECE4),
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
                          radius: 58,
                          fallbackColor: colorAvatar,
                          initialsColor: Colors.white,
                        ),
                      ),
                      if (onCambiarFoto != null)
                        Positioned(
                          bottom: 0,
                          right: -4,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.fromBorderSide(
                                BorderSide(color: AppColors.linea, width: 2),
                              ),
                            ),
                            child: const Icon(
                              Icons.photo_camera,
                              color: AppColors.azul,
                              size: 16,
                            ),
                          ),
                        ),
                    ],
                  )
                : MascotWidget(mascota: mascota, size: 184, flotante: true),
          ),
        ),
        if (!user.esAdmin) ...[
          const SizedBox(height: 2),
          Center(
            child: Container(
              constraints: const BoxConstraints(
                minWidth: 88,
                maxWidth: 112,
                minHeight: 30,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: fondoNivel,
                borderRadius: BorderRadius.circular(99),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x262BA8D8),
                    blurRadius: 4,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                'NIVEL ${user.nivel}',
                style: TextStyle(
                  color: colorAvatar,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Center(
          child: Text(
            user.nombre,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: user.esAdmin ? 22 : 24,
              fontWeight: FontWeight.w900,
              color: textoTema(context),
            ),
          ),
        ),
        Center(
          child: Text(
            subtitulo,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: textoSuaveTema(context),
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        if (!user.esAdmin) ...[
          const SizedBox(height: 4),
          Center(
            child: Text(
              'Toca a ${mascota.nombre} para saludar 👆',
              style: const TextStyle(
                color: AppColors.grisMedio,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Botón de icono outlined redondeado para acciones secundarias del perfil.
class _BotonIcono extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _BotonIcono({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor: textoTema(context),
        backgroundColor: superficieTema(context),
        side: BorderSide(
          color: esOscuro(context) ? Colors.white24 : AppColors.linea,
          width: 1.5,
        ),
        padding: EdgeInsets.zero,
        minimumSize: const Size(42, 42),
        maximumSize: const Size(42, 42),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Fila de métricas estilo referencia: 3 MetricCard con fondo pastel
/// (XP, Racha y Liga para el niño; XP, Liga y Racha para el admin).
class _MetricasRow extends StatelessWidget {
  final User user;
  final String liga;

  const _MetricasRow({required this.user, required this.liga});

  @override
  Widget build(BuildContext context) {
    final items = user.esAdmin
        ? <(String, String, IconData, Color, Color)>[
            (
              'XP',
              '${user.puntosTotales}',
              Icons.bolt_rounded,
              verdeFondoTema(context),
              AppColors.verde,
            ),
            (
              'Liga',
              liga,
              Icons.emoji_events_outlined,
              amarilloFondoTema(context),
              AppColors.amarillo,
            ),
            (
              'Racha',
              '${user.racha}',
              Icons.local_fire_department_rounded,
              rojoFondoTema(context),
              AppColors.rojo,
            ),
          ]
        : <(String, String, IconData, Color, Color)>[
            (
              'XP',
              '${user.puntosTotales}',
              Icons.bolt_rounded,
              azulFondoTema(context),
              AppColors.azul,
            ),
            (
              'Racha',
              '${user.racha}',
              Icons.local_fire_department_rounded,
              amarilloFondoTema(context),
              AppColors.amarillo,
            ),
            (
              'Liga',
              liga,
              Icons.emoji_events_outlined,
              verdeFondoTema(context),
              AppColors.verde,
            ),
          ];
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: MetricCard(
              items[i].$1,
              items[i].$2,
              items[i].$3,
              items[i].$4,
              accent: items[i].$5,
            ),
          ),
        ],
      ],
    );
  }
}

class _InfoCard extends StatefulWidget {
  final User user;
  final bool editando;
  final TextEditingController nombreController;
  final TextEditingController colorTemaController;
  final VoidCallback? onGuardado;

  const _InfoCard({
    required this.user,
    required this.editando,
    required this.nombreController,
    required this.colorTemaController,
    this.onGuardado,
  });

  @override
  State<_InfoCard> createState() => _InfoCardState();
}

class _InfoCardState extends State<_InfoCard> {
  late DateTime? _fechaNacimiento;

  @override
  void initState() {
    super.initState();
    _fechaNacimiento = widget.user.fechaNacimiento;
  }

  int _edadDe(DateTime? fn) {
    if (fn == null) return widget.user.edad;
    final a = DateTime.now().difference(fn).inDays ~/ 365.25;
    return a < 0 ? 0 : a;
  }

  Future<void> _elegirFecha() async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          _fechaNacimiento ??
          DateTime.now().subtract(const Duration(days: 365 * 10)),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _fechaNacimiento = picked);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppProvider>();

    if (widget.editando) {
      return DuoCard(
        child: Column(
          children: [
            TextField(
              controller: widget.nombreController,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cake, color: AppColors.azul),
              title: Text(
                _fechaNacimiento == null
                    ? 'Fecha de nacimiento'
                    : 'Edad: ${_edadDe(_fechaNacimiento)} años',
              ),
              subtitle: _fechaNacimiento == null
                  ? const Text('Toca para seleccionar')
                  : Text(
                      '${_fechaNacimiento!.day}/${_fechaNacimiento!.month}/${_fechaNacimiento!.year}',
                    ),
              trailing: const Icon(Icons.calendar_today),
              onTap: _elegirFecha,
            ),
            const SizedBox(height: 12),
            ColorAvatarPicker(controller: widget.colorTemaController),
            const SizedBox(height: 16),
            DuoButton(
              label: 'Guardar',
              icon: Icons.save,
              onPressed: () async {
                final userEditado = widget.user.copyWith(
                  nombre: widget.nombreController.text,
                  edad: _edadDe(_fechaNacimiento),
                  fechaNacimiento: _fechaNacimiento,
                  colorTema: widget.colorTemaController.text,
                );
                await app.editarUsuario(userEditado);
                widget.onGuardado?.call();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Perfil actualizado')),
                  );
                }
              },
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Medallero estilo referencia: título + "X de Y insignias" + rejilla de
/// tarjetas (las no logradas quedan atenuadas con candado).
class _MedalleroSection extends StatefulWidget {
  final User user;
  const _MedalleroSection({required this.user});

  @override
  State<_MedalleroSection> createState() => _MedalleroSectionState();
}

class _MedalleroSectionState extends State<_MedalleroSection> {
  List<(badge_model.Badge, int, int, bool)> _detalle = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  Future<void> _cargarDatos() async {
    final app = context.read<AppProvider>();
    final catalogo = await app.listarInsignias();
    final historial = widget.user.id != null
        ? await app.historialDe(widget.user.id!)
        : <(Task, Assignment)>[];
    final tareas = await app.listarTareas();
    final asignaciones = historial.map((h) => h.$2).toList();
    final detalle = GamificationService.detalleInsignias(
      catalogo: catalogo,
      puntos: widget.user.puntosTotales,
      racha: widget.user.racha,
      aprobadas: asignaciones,
      tareas: tareas,
    );
    if (mounted) {
      setState(() {
        _detalle = detalle;
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_detalle.isEmpty) {
      return Text(
        'Completa tareas para ganar insignias.',
        style: TextStyle(color: textoSuaveTema(context)),
      );
    }
    final logradas = _detalle.where((d) => d.$4).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mi medallero',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$logradas de ${_detalle.length} insignias',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: textoSuaveTema(context),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              lucide.LucideIcons.award,
              size: 27,
              color: AppColors.amarillo,
            ),
            const SizedBox(width: 4),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final columnas = constraints.maxWidth >= 520 ? 3 : 2;
            final anchoTarjeta =
                (constraints.maxWidth - (columnas - 1) * 8) / columnas;
            final proporcion = (anchoTarjeta / 122).clamp(0.95, 1.7).toDouble();
            return GridView.count(
              crossAxisCount: columnas,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: proporcion,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [
                for (final d in _detalle)
                  InsigniaTarjeta(
                    icono: d.$1.icono,
                    nombre: d.$1.nombre,
                    lograda: d.$4,
                    size: 60,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CastigosSection extends StatefulWidget {
  final int userId;
  const _CastigosSection({required this.userId});

  @override
  State<_CastigosSection> createState() => _CastigosSectionState();
}

class _CastigosSectionState extends State<_CastigosSection> {
  List<Castigo> _castigos = [];
  int _puntosSemana = 0;
  bool _cargando = true;

  /// Filtro por días: 7, 30 o 0 = todo el historial.
  int _dias = 7;
  bool _expandido = false;

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  Future<void> _cargarDatos() async {
    final app = context.read<AppProvider>();
    final castigos = await app.castigosDe(widget.userId);
    final puntos = await app.puntosCastigadosRecientes(widget.userId);
    if (mounted) {
      setState(() {
        _castigos = castigos;
        _puntosSemana = puntos;
        _cargando = false;
      });
    }
  }

  /// Castigos del periodo seleccionado, del más reciente al más antiguo.
  List<Castigo> get _filtrados {
    final corte = _dias <= 0
        ? null
        : DateTime.now().subtract(Duration(days: _dias));
    final lista = _castigos
        .where((c) => corte == null || !c.fecha.isBefore(corte))
        .toList();
    lista.sort((a, b) => b.fecha.compareTo(a.fecha));
    return lista;
  }

  Widget _sinCastigosCard(BuildContext context) => CustomPaint(
    foregroundPainter: _CastigosEmptyBorder(
      esOscuro(context)
          ? AppColors.grisMedio.withValues(alpha: 0.55)
          : AppColors.linea,
    ),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: rosaFondoTema(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              lucide.LucideIcons.x,
              color: esOscuro(context) ? Colors.redAccent : AppColors.rojo,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sin castigos activos',
                  style: TextStyle(
                    color: textoTema(context),
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '¡Sigue así, lo estás haciendo genial!',
                  style: TextStyle(
                    color: textoSuaveTema(context),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _castigoCard(BuildContext context, Castigo castigo) {
    final fecha = '${castigo.fecha.day}/${castigo.fecha.month}';
    final colorCastigo = esOscuro(context) ? Colors.redAccent : AppColors.rojo;

    return Semantics(
      label: '${castigo.motivo}, $fecha, menos ${castigo.puntos} puntos',
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: rojoFondoTema(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: esOscuro(context)
                ? AppColors.grisMedio.withValues(alpha: 0.45)
                : AppColors.linea,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: superficieTema(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                lucide.LucideIcons.alertTriangle,
                color: colorCastigo,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    castigo.motivo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textoTema(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Icon(
                        lucide.LucideIcons.calendarDays,
                        size: 14,
                        color: textoSuaveTema(context),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        fecha,
                        style: TextStyle(
                          color: textoSuaveTema(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              constraints: const BoxConstraints(minWidth: 62),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: superficieTema(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colorCastigo.withValues(alpha: 0.16)),
              ),
              child: Column(
                children: [
                  Text(
                    '−${castigo.puntos}',
                    style: TextStyle(
                      color: colorCastigo,
                      fontSize: 16,
                      height: 1,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'PTS',
                    style: TextStyle(
                      color: textoSuaveTema(context),
                      fontSize: 9,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_castigos.isEmpty) {
      return _sinCastigosCard(context);
    }

    final lista = _filtrados;
    final visibles = _expandido ? lista : lista.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: verdeFondoTema(context),
            borderRadius: BorderRadius.circular(19),
            border: Border.all(
              color: esOscuro(context)
                  ? AppColors.grisMedio.withValues(alpha: 0.35)
                  : AppColors.linea,
            ),
          ),
          child: Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final (valor, etiqueta) in const [
                (7, '7 días'),
                (30, '30 días'),
                (0, 'Todo'),
              ])
                Builder(
                  builder: (context) {
                    final seleccionado = _dias == valor;
                    return Semantics(
                      button: true,
                      selected: seleccionado,
                      label: 'Filtrar castigos: $etiqueta',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => setState(() {
                          _dias = valor;
                          _expandido = false;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: seleccionado
                                ? rojoFondoTema(context)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (seleccionado) ...[
                                Icon(
                                  lucide.LucideIcons.check,
                                  size: 14,
                                  color: esOscuro(context)
                                      ? Colors.redAccent
                                      : AppColors.rojo,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Text(
                                etiqueta,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: seleccionado
                                      ? (esOscuro(context)
                                            ? Colors.redAccent
                                            : AppColors.rojo)
                                      : textoSuaveTema(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        if (_puntosSemana > 0)
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: rojoFondoTema(context),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: esOscuro(context)
                    ? AppColors.grisMedio.withValues(alpha: 0.35)
                    : AppColors.linea,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  lucide.LucideIcons.alertTriangle,
                  size: 15,
                  color: esOscuro(context) ? Colors.redAccent : AppColors.rojo,
                ),
                const SizedBox(width: 7),
                Text(
                  '-$_puntosSemana pts esta semana',
                  style: TextStyle(
                    color: esOscuro(context)
                        ? Colors.redAccent
                        : AppColors.rojo,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          )
        else
          const SizedBox(height: 8),
        if (lista.isEmpty)
          _sinCastigosCard(context)
        else ...[
          for (final c in visibles) _castigoCard(context, c),
          if (lista.length > 6)
            TextButton(
              onPressed: () => setState(() => _expandido = !_expandido),
              child: Text(
                _expandido ? 'Ver menos' : 'Ver los ${lista.length} castigos',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ],
    );
  }
}

class _CastigosEmptyBorder extends CustomPainter {
  final Color color;

  const _CastigosEmptyBorder(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(18)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 7).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CastigosEmptyBorder oldDelegate) =>
      oldDelegate.color != color;
}
