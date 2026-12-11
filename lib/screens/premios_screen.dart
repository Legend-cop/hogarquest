import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;
import 'package:provider/provider.dart';

import '../db/photo_picker.dart';
import '../db/photo_store.dart';
import '../db/server_config.dart';
import '../db/upload_client.dart';
import '../widgets/foto_widget.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/empty_state.dart';
import '../widgets/mascots.dart';
import '../widgets/hq_design.dart';
import '../models/reward.dart';
import '../models/redemption.dart';
import '../models/user.dart';

/// Resuelve una ruta de foto (relativa o absoluta) a una URL mostrable.
String _resolverFoto(String foto) {
  if (foto.isEmpty) return '';
  if (foto.startsWith('http')) return foto;
  return '${ServerConfig.baseUrl}$foto';
}

class PremiosScreen extends StatelessWidget {
  const PremiosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final user = app.usuarioActual;
    if (user == null) return const SizedBox.shrink();

    return user.esAdmin
        ? _AdminRewardsView(app: app)
        : _UserRewardsView(user: user, app: app);
  }
}

class _AdminRewardsView extends StatefulWidget {
  final AppProvider app;
  const _AdminRewardsView({required this.app});

  @override
  State<_AdminRewardsView> createState() => _AdminRewardsViewState();
}

class _AdminRewardsViewState extends State<_AdminRewardsView> {
  List<Reward> _recompensas = [];
  int _canjesPendientes = 0;
  bool _datosCargados = false;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onChange);
    _cargarDatos();
  }

  void _onChange() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargarDatos();
    });
  }

  Future<void> _cargarDatos() async {
    if (!mounted) return;
    setState(() => _cargando = true);
    try {
      final recompensas = await widget.app.listarRecompensas();
      final canjes = await widget.app.canjesFamilia();
      if (!mounted) return;
      final pendientes = canjes.where((c) => c.$1.estado == 'pendiente').length;
      final nuevosCanjes = _datosCargados && pendientes > _canjesPendientes;
      setState(() {
        _recompensas = recompensas;
        _canjesPendientes = pendientes;
        _datosCargados = true;
      });
      if (nuevosCanjes) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                pendientes == 1
                    ? 'Hay un canje nuevo pendiente de aprobación.'
                    : 'Hay $pendientes canjes pendientes de aprobación.',
              ),
              action: SnackBarAction(
                label: 'Ver',
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => _EntregaCanjesDialog(app: widget.app),
                ),
              ),
            ),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_onChange);
    super.dispose();
  }

  void _nuevaRecompensa(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) =>
          _RewardFormDialog(onSaved: (data) => _crearRecompensa(context, data)),
    );
  }

  Future<void> _crearRecompensa(
    BuildContext context,
    Map<String, Object?> data,
  ) async {
    await widget.app.crearRecompensa(
      nombre: data['nombre'] as String? ?? '',
      descripcion: data['descripcion'] as String? ?? '',
      costoPuntos: (data['costoPuntos'] as int?) ?? 0,
      foto: data['foto'] as String? ?? '',
      fotoLocal: data['fotoLocal'] as String? ?? '',
    );
    if (context.mounted) Navigator.pop(context);
    _cargarDatos();
  }

  void _editarRecompensa(BuildContext context, Reward reward) {
    showDialog(
      context: context,
      builder: (_) => _RewardFormDialog(
        initialData: {
          'nombre': reward.nombre,
          'descripcion': reward.descripcion,
          'costoPuntos': reward.costoPuntos,
          'foto': reward.foto,
          'fotoLocal': reward.fotoLocal,
        },
        onSaved: (data) => _editarRecompensaGuardado(context, reward, data),
      ),
    );
  }

  Future<void> _editarRecompensaGuardado(
    BuildContext context,
    Reward reward,
    Map<String, Object?> data,
  ) async {
    final recompensasEditada = Reward(
      id: reward.id,
      nombre: data['nombre'] as String? ?? reward.nombre,
      descripcion: data['descripcion'] as String? ?? reward.descripcion,
      costoPuntos: (data['costoPuntos'] as int?) ?? reward.costoPuntos,
      foto: data['foto'] as String? ?? reward.foto,
      fotoLocal: data['fotoLocal'] as String? ?? reward.fotoLocal,
    );
    await widget.app.editarRecompensa(recompensasEditada);
    if (context.mounted) Navigator.pop(context);
    _cargarDatos();
  }

  void _eliminarRecompensa(BuildContext context, Reward reward) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Eliminar recompensa'),
        content: Text('¿Estás seguro que deseas eliminar "${reward.nombre}"?'),
        actions: [
          DialogActions(
            onCancel: () => Navigator.pop(context),
            primary: DuoButton(
              fullWidth: false,
              label: 'Eliminar',
              color: AppColors.rojo,
              borderColor: AppColors.rojoOscuro,
              onPressed: () async {
                await widget.app.eliminarRecompensa(reward.id!);
                if (context.mounted) Navigator.pop(context);
                _cargarDatos();
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) return const Center(child: CircularProgressIndicator());

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: ReferenciaTitulo(
            'CANJEA TUS PUNTOS',
            'Premios',
            leadingIcon: lucide.LucideIcons.gift,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: DuoButton(
                  label: 'Nueva',
                  icon: lucide.LucideIcons.plus,
                  onPressed: () => _nuevaRecompensa(context),
                ),
              ),
              const SizedBox(width: 10),
              DuoButton(
                label: _canjesPendientes > 0
                    ? 'Canjes ($_canjesPendientes)'
                    : 'Canjes',
                icon: _canjesPendientes > 0
                    ? lucide.LucideIcons.bellRing
                    : lucide.LucideIcons.clock3,
                fullWidth: false,
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => _EntregaCanjesDialog(app: widget.app),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _recompensas.isEmpty
              ? const EmptyState(
                  mascota: MascotType.sushito,
                  icon: lucide.LucideIcons.gift,
                  message: 'No hay recompensas disponibles',
                  hint:
                      'Crea una recompensa para incentivar a los integrantes.',
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final columnas = constraints.maxWidth >= 760 ? 3 : 2;
                        final anchoTarjeta =
                            (constraints.maxWidth - 24 - (columnas - 1) * 12) /
                            columnas;
                        final proporcion = (anchoTarjeta / 260)
                            .clamp(0.48, 1.08)
                            .toDouble();
                        return GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columnas,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: proporcion,
                              ),
                          itemCount: _recompensas.length,
                          itemBuilder: (context, i) {
                            final r = _recompensas[i];
                            return _RewardGridCard(
                              reward: r,
                              onEditar: () => _editarRecompensa(context, r),
                              onEliminar: () => _eliminarRecompensa(context, r),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Acción mini (editar/eliminar) con hover en escritorio.
class _MiniAccionGrid extends StatelessWidget {
  final IconData icono;
  final Color color;
  final String tooltip;
  final VoidCallback onPressed;

  const _MiniAccionGrid({
    required this.icono,
    required this.color,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icono, size: 19, color: color),
        ),
      ),
    );
  }
}

/// Tarjeta de recompensa en el grid del admin: foto, chip dorado y
/// editar/eliminar al hacer hover (siempre visibles en táctil).
class _RewardGridCard extends StatefulWidget {
  final Reward reward;
  final VoidCallback onEditar;
  final VoidCallback onEliminar;

  const _RewardGridCard({
    required this.reward,
    required this.onEditar,
    required this.onEliminar,
  });

  @override
  State<_RewardGridCard> createState() => _RewardGridCardState();
}

class _RewardGridCardState extends State<_RewardGridCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.reward;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icono = _iconoRecompensa(r.nombre);
    final siempreVisible = kIsWeb
        ? (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)
        : true;
    final mostrar = siempreVisible || _hover;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? AppColors.superficieOscura : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _hover
                ? AppColors.verde
                : (isDark
                      ? AppColors.grisMedio.withValues(alpha: 0.3)
                      : const Color(0xFFD8E8DC)),
            width: 2,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x263D8C62),
              offset: Offset(0, 6),
              blurRadius: 0,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 100,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF0A8),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x3DE6C94F),
                    offset: Offset(0, 4),
                    blurRadius: 0,
                  ),
                ],
              ),
              child: (r.foto.isNotEmpty || r.fotoLocal.isNotEmpty)
                  ? Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: FotoWidget(
                          url: _resolverFoto(r.foto),
                          local: r.fotoLocal,
                          size: 78,
                          placeholder: Icon(
                            icono,
                            color: AppColors.verdeProfundo,
                            size: 36,
                          ),
                        ),
                      ),
                    )
                  : Center(
                      child: Icon(
                        icono,
                        color: AppColors.verdeProfundo,
                        size: 36,
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            Text(
              r.nombre,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 16,
                height: 1.15,
                color: isDark ? textoTema(context) : AppColors.verdeProfundo,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '${r.costoPuntos} pts',
              style: const TextStyle(
                color: Color(0xFF4F3A22),
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
            const Spacer(),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 120),
              opacity: mostrar ? 1 : 0,
              child: mostrar
                  ? Row(
                      children: [
                        Expanded(
                          child: DuoButton(
                            label: 'Editar',
                            icon: lucide.LucideIcons.pencil,
                            onPressed: widget.onEditar,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _MiniAccionGrid(
                          icono: lucide.LucideIcons.trash2,
                          color: AppColors.rojo,
                          tooltip: 'Eliminar',
                          onPressed: widget.onEliminar,
                        ),
                      ],
                    )
                  : const SizedBox(height: 48),
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo donde el admin entrega las recompensas canjeadas por los integrantes.
class _EntregaCanjesDialog extends StatefulWidget {
  final AppProvider app;
  const _EntregaCanjesDialog({required this.app});

  @override
  State<_EntregaCanjesDialog> createState() => _EntregaCanjesDialogState();
}

class _EntregaCanjesDialogState extends State<_EntregaCanjesDialog> {
  List<(Redemption, Reward, User)> _canjes = [];
  final Set<int> _procesando = {};
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onChange);
    _cargar();
  }

  void _onChange() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargar();
    });
  }

  Future<void> _cargar() async {
    try {
      final canjes = await widget.app.canjesFamilia();
      if (mounted) setState(() => _canjes = canjes);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_onChange);
    super.dispose();
  }

  Widget _listaCanjes(
    List<(Redemption, Reward, User)> canjes, {
    required bool pendientes,
  }) {
    if (canjes.isEmpty) {
      return Center(
        child: Text(
          pendientes
              ? 'No tienes canjes pendientes.'
              : 'Los canjes aprobados aparecerán aquí.',
          style: TextStyle(color: textoSuaveTema(context)),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: canjes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final canje = canjes[i];
        final id = canje.$1.id!;
        final fecha = canje.$1.fecha;
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: pendientes
                          ? amarilloFondoTema(context)
                          : verdeFondoTema(context),
                      child: Icon(
                        pendientes
                            ? lucide.LucideIcons.gift
                            : lucide.LucideIcons.check,
                        color: pendientes
                            ? (esOscuro(context)
                                  ? AppColors.amarilloPastel
                                  : AppColors.amarilloOscuro)
                            : AppColors.verde,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            canje.$2.nombre,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${canje.$3.nombre} · ${fecha.day}/${fecha.month}/${fecha.year}'
                            '${canje.$1.costoPuntos == null ? '' : ' · ${canje.$1.costoPuntos} monedas'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (!pendientes) ...[
                      const SizedBox(width: 8),
                      const Icon(
                        lucide.LucideIcons.badgeCheck,
                        color: AppColors.verde,
                      ),
                    ],
                  ],
                ),
                if (pendientes) ...[
                  const SizedBox(height: 12),
                  DuoButton(
                    label: _procesando.contains(id) ? 'Guardando' : 'Aprobar',
                    color: AppColors.verde,
                    onPressed: _procesando.contains(id)
                        ? null
                        : () async {
                            setState(() => _procesando.add(id));
                            try {
                              await widget.app.marcarCanjeEntregado(id);
                              await _cargar();
                            } finally {
                              if (mounted) {
                                setState(() => _procesando.remove(id));
                              }
                            }
                          },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendientes = _canjes
        .where((c) => c.$1.estado == 'pendiente')
        .toList();
    final aprobados = _canjes.where((c) => c.$1.estado != 'pendiente').toList();
    final tamano = MediaQuery.sizeOf(context);
    final ancho = (tamano.width - 32).clamp(0.0, 620.0).toDouble();
    final alto = (tamano.height - 48).clamp(160.0, 560.0).toDouble();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: ancho,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: SizedBox(
            height: alto,
            child: DefaultTabController(
              length: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Canjes de recompensas',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TabBar(
                    tabs: [
                      Tab(text: 'Pendientes (${pendientes.length})'),
                      Tab(text: 'Historial (${aprobados.length})'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _cargando
                        ? const Center(child: CircularProgressIndicator())
                        : TabBarView(
                            children: [
                              _listaCanjes(pendientes, pendientes: true),
                              _listaCanjes(aprobados, pendientes: false),
                            ],
                          ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: DuoButton(
                      fullWidth: false,
                      label: 'Cerrar',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RewardFormDialog extends StatefulWidget {
  final Map<String, Object?>? initialData;
  final Function(Map<String, Object?>)? onSaved;

  const _RewardFormDialog({this.initialData, this.onSaved});

  @override
  State<_RewardFormDialog> createState() => _RewardFormDialogState();
}

class _RewardFormDialogState extends State<_RewardFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nombreController = TextEditingController();
  final _descripcionController = TextEditingController();
  final _costoPuntosController = TextEditingController();
  String _foto = '';
  String _fotoLocal = '';
  bool _subiendo = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      final d = widget.initialData!;
      _nombreController.text = d['nombre'] as String? ?? '';
      _descripcionController.text = d['descripcion'] as String? ?? '';
      _costoPuntosController.text =
          (d['costoPuntos'] as int?)?.toString() ?? '0';
      _foto = d['foto'] as String? ?? '';
      _fotoLocal = d['fotoLocal'] as String? ?? '';
    }
  }

  Future<void> _elegirFoto() async {
    try {
      final resultado = await elegirFoto();
      if (resultado == null) return;
      final (bytes, mime) = resultado;
      if (!mounted) return;
      setState(() => _subiendo = true);
      // Se guarda una copia local SIEMPRE (funciona sin internet).
      final local = await PhotoStore.guardarBytes(bytes);
      // Se sube al servidor solo si hay conexion; si no, queda pendiente.
      final url = await UploadClient().subirFoto(bytes, mime: mime);
      if (!mounted) return;
      setState(() {
        _fotoLocal = local;
        if (url != null) _foto = url;
      });
      if (url == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Foto guardada en este dispositivo. Se subirá al tener internet.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return HqFormDialog(
      title: Text(
        widget.initialData == null ? 'Nueva recompensa' : 'Editar recompensa',
      ),
      content: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nombreController,
                decoration: const InputDecoration(labelText: 'Nombre'),
                validator: (v) => v == null || v.isEmpty ? 'Requerido' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descripcionController,
                decoration: const InputDecoration(labelText: 'Descripción'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _costoPuntosController,
                decoration: const InputDecoration(labelText: 'Puntos'),
                keyboardType: TextInputType.number,
                validator: (v) => (v == null || int.tryParse(v) == null)
                    ? 'Número válido requerido'
                    : null,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_foto.isNotEmpty || _fotoLocal.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: FotoWidget(
                        url: _resolverFoto(_foto),
                        local: _fotoLocal,
                        size: 56,
                        placeholder: const Icon(lucide.LucideIcons.image),
                      ),
                    ),
                  DuoButton(
                    label: _foto.isEmpty && _fotoLocal.isEmpty
                        ? 'Añadir foto'
                        : 'Cambiar foto',
                    icon: lucide.LucideIcons.camera,
                    fullWidth: false,
                    loading: _subiendo,
                    onPressed: _subiendo ? null : _elegirFoto,
                  ),
                  if (_foto.isNotEmpty || _fotoLocal.isNotEmpty)
                    IconButton(
                      icon: const Icon(
                        lucide.LucideIcons.x,
                        color: AppColors.rojo,
                      ),
                      tooltip: 'Quitar foto',
                      onPressed: () => setState(() {
                        _foto = '';
                        _fotoLocal = '';
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        DialogActions(
          onCancel: () => Navigator.pop(context),
          primary: DuoButton(
            fullWidth: false,
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              final data = {
                'nombre': _nombreController.text,
                'descripcion': _descripcionController.text,
                'costoPuntos': int.tryParse(_costoPuntosController.text) ?? 0,
                'foto': _foto,
                'fotoLocal': _fotoLocal,
              };
              widget.onSaved?.call(data);
            },
            label: 'Guardar',
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _descripcionController.dispose();
    _costoPuntosController.dispose();
    super.dispose();
  }
}

class _UserRewardsView extends StatefulWidget {
  final User user;
  final AppProvider app;
  const _UserRewardsView({required this.user, required this.app});

  @override
  State<_UserRewardsView> createState() => _UserRewardsViewState();
}

class _UserRewardsViewState extends State<_UserRewardsView> {
  List<Reward> _recompensas = [];
  List<(Redemption, Reward)> _canjes = [];
  bool _hayTareasVencidas = false;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onChange);
    _cargarDatos();
  }

  void _onChange() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargarDatos();
    });
  }

  Future<void> _cargarDatos() async {
    if (!mounted) return;
    setState(() => _cargando = true);
    try {
      _recompensas = await widget.app.listarRecompensas();
      _canjes = await widget.app.canjesDe(widget.user.id!);
      _hayTareasVencidas = await widget.app.tieneTareasVencidas(
        widget.user.id!,
      );
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _canjearRecompensa(Reward recompensa) async {
    final messenger = ScaffoldMessenger.of(context);
    final success = await widget.app.canjearRecompensa(recompensa);
    if (success) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('¡Has canjeado "${recompensa.nombre}" exitosamente!'),
        ),
      );
      await _cargarDatos();
    } else {
      final msg = widget.app.error ?? 'No puedes canjear esta recompensa.';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      await _cargarDatos();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: ReferenciaTitulo(
            'CANJEA TU ESFUERZO',
            'Premios',
            actions: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: amarilloFondoTema(context),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      lucide.LucideIcons.zap,
                      color: AppColors.amarilloOscuro,
                      size: 18,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${widget.user.puntos} XP',
                      style: TextStyle(
                        color: esOscuro(context)
                            ? AppColors.amarilloPastel
                            : const Color(0xFF493617),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _recompensas.isEmpty
              ? const EmptyState(
                  mascota: MascotType.gatito,
                  icon: lucide.LucideIcons.gift,
                  message: 'No hay recompensas disponibles para canjear',
                  hint: 'Contacta al administrador para agregar recompensas.',
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final gridWidth = constraints.maxWidth
                        .clamp(0.0, 800.0)
                        .toDouble();
                    final cols = gridWidth >= 760 ? 3 : 2;
                    final cardWidth = (gridWidth - 24 - (cols - 1) * 12) / cols;
                    final ratio = cardWidth / 300.0;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            if (_hayTareasVencidas) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFCE4F3),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: AppColors.rojo,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0xFFD5E5DC),
                                      offset: Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      lucide.LucideIcons.lockKeyhole,
                                      color: AppColors.rojo,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Canjes bloqueados',
                                            style: TextStyle(
                                              color: AppColors.rojo,
                                              fontSize: 17,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Tienes tareas vencidas. Complétalas para poder canjear recompensas.',
                                            style: TextStyle(
                                              color: textoSuaveTema(context),
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (_canjes.isNotEmpty) ...[
                              _MisCanjes(entre: _canjes, user: widget.user),
                              const SizedBox(height: 4),
                            ],
                            GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: cols,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: ratio,
                              children: [
                                for (final r in _recompensas)
                                  _UserRewardCard(
                                    reward: r,
                                    jaCanjeado: _canjes.any(
                                      (c) => c.$2.id == r.id,
                                    ),
                                    tienePuntos:
                                        widget.user.puntos >= r.costoPuntos,
                                    tareasVencidas: _hayTareasVencidas,
                                    onCanjear: () => _canjearRecompensa(r),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

IconData _iconoRecompensa(String nombre) {
  final normalizado = nombre.toLowerCase();
  if (normalizado.contains('película') ||
      normalizado.contains('pelicula') ||
      normalizado.contains('cine')) {
    return lucide.LucideIcons.clapperboard;
  }
  if (normalizado.contains('postre') ||
      normalizado.contains('pastel') ||
      normalizado.contains('torta')) {
    return lucide.LucideIcons.cakeSlice;
  }
  if (normalizado.contains('juego') || normalizado.contains('videojuego')) {
    return lucide.LucideIcons.gamepad2;
  }
  if (normalizado.contains('helado')) return lucide.LucideIcons.iceCreamBowl;
  if (normalizado.contains('pizza')) return lucide.LucideIcons.pizza;
  return lucide.LucideIcons.gift;
}

/// Tarjeta de recompensa para el integrante.
class _UserRewardCard extends StatelessWidget {
  final Reward reward;
  final bool jaCanjeado;
  final bool tienePuntos;
  final bool tareasVencidas;
  final VoidCallback onCanjear;

  const _UserRewardCard({
    required this.reward,
    required this.jaCanjeado,
    required this.tienePuntos,
    required this.tareasVencidas,
    required this.onCanjear,
  });

  @override
  Widget build(BuildContext context) {
    final r = reward;
    final bloqueado = jaCanjeado || !tienePuntos || tareasVencidas;
    final icono = _iconoRecompensa(r.nombre);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: superficieTema(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: esOscuro(context)
              ? AppColors.grisMedio.withValues(alpha: 0.35)
              : const Color(0xFFD8E8DC),
          width: 2,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x263D8C62),
            offset: Offset(0, 6),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 100,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF0A8),
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x3DE6C94F),
                  offset: Offset(0, 4),
                  blurRadius: 0,
                ),
              ],
            ),
            child: (r.foto.isNotEmpty || r.fotoLocal.isNotEmpty)
                ? Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: FotoWidget(
                        url: _resolverFoto(r.foto),
                        local: r.fotoLocal,
                        size: 82,
                        placeholder: Icon(
                          icono,
                          color: AppColors.verdeProfundo,
                          size: 36,
                        ),
                      ),
                    ),
                  )
                : Center(
                    child: Icon(
                      icono,
                      color: AppColors.verdeProfundo,
                      size: 36,
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          Text(
            r.nombre,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: esOscuro(context)
                  ? textoTema(context)
                  : AppColors.verdeProfundo,
              fontWeight: FontWeight.w900,
              fontSize: 16,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            '${r.costoPuntos} pts',
            style: const TextStyle(
              color: Color(0xFF4F3A22),
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
          const Spacer(),
          const SizedBox(height: 8),
          _BotonCanje(
            label: jaCanjeado ? 'Canjeado' : 'Canjear',
            bloqueado: bloqueado,
            onPressed: bloqueado ? null : onCanjear,
          ),
        ],
      ),
    );
  }
}

class _BotonCanje extends StatelessWidget {
  final String label;
  final bool bloqueado;
  final VoidCallback? onPressed;

  const _BotonCanje({
    required this.label,
    required this.bloqueado,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final color = bloqueado ? const Color(0xFF91DDB0) : AppColors.verde;
    final texto = bloqueado ? AppColors.grisMedio : Colors.white;
    return SizedBox(
      height: 48,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: bloqueado
                      ? const Color(0xFF7EC79B)
                      : AppColors.verdeOscuro,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  bloqueado
                      ? lucide.LucideIcons.lockKeyhole
                      : lucide.LucideIcons.gift,
                  color: texto,
                  size: 18,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: texto,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Historial de canjes del integrante, con su estado (pendiente / entregada).
class _MisCanjes extends StatelessWidget {
  final List<(Redemption, Reward)> entre;
  final User user;
  const _MisCanjes({required this.entre, required this.user});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Mis canjes (${entre.length})',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
        ),
        for (final c in entre)
          CardBox(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.amarillo.withValues(alpha: 0.2),
                  child: const Icon(
                    lucide.LucideIcons.gift,
                    color: AppColors.amarilloOscuro,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.$2.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${c.$1.fecha.day}/${c.$1.fecha.month} · '
                        '${c.$1.estado == 'entregada' ? 'Entregada' : 'Pendiente'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(
                    c.$1.estado == 'entregada' ? 'ENTREGADA' : 'PENDIENTE',
                    style: TextStyle(
                      color: c.$1.estado == 'entregada'
                          ? (esOscuro(context)
                                ? AppColors.verde
                                : AppColors.verdeOscuro)
                          : (esOscuro(context)
                                ? Colors.redAccent
                                : AppColors.rojo),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  backgroundColor:
                      (c.$1.estado == 'entregada'
                              ? verdeFondoTema(context)
                              : rojoFondoTema(context))
                          .withValues(alpha: esOscuro(context) ? 0.35 : 0.12),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
