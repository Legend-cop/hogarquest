import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/hq_design.dart';

import 'package:provider/provider.dart';

import '../models/user.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/color_avatar_picker.dart';
import '../widgets/user_avatar.dart';
import 'detalle_integrante_screen.dart';

class IntegrantesScreen extends StatefulWidget {
  const IntegrantesScreen({super.key});

  @override
  State<IntegrantesScreen> createState() => _IntegrantesScreenState();
}

class _IntegrantesScreenState extends State<IntegrantesScreen> {
  bool _cargando = true;
  List<User> _integrantes = [];
  List<User> _pendientes = [];
  String? _familyCode;
  late AppProvider _provider;

  @override
  void initState() {
    super.initState();
    _provider = context.read<AppProvider>();
    _provider.addListener(_onChange);
    _cargar();
  }

  void _onChange() {
    if (mounted) _refrescar();
  }

  /// Refresco en segundo plano por cambios del provider. No muestra el spinner
  /// ni reconstruye la lista si los datos no cambiaron, para que el scroll no se
  /// "trabé" ni parpadee al recargar cada vez que el provider avisa.
  Future<void> _refrescar() async {
    if (_cargando) return;
    final lista = await _provider.listarUsuarios();
    final pendientes = await _provider.listarIntegrantesPendientes();
    if (!mounted) return;
    if (_mismaLista(lista, pendientes)) return;
    setState(() {
      _integrantes = lista
          .where((user) => !pendientes.any((pending) => pending.id == user.id))
          .toList();
      _pendientes = pendientes;
    });
  }

  bool _mismaLista(List<User> lista, List<User> pendientes) {
    final activos = lista
        .where((user) => !pendientes.any((pending) => pending.id == user.id))
        .toList();
    if (activos.length != _integrantes.length ||
        pendientes.length != _pendientes.length) {
      return false;
    }
    for (var i = 0; i < activos.length; i++) {
      if (activos[i].id != _integrantes[i].id ||
          activos[i].nombre != _integrantes[i].nombre ||
          activos[i].puntos != _integrantes[i].puntos ||
          activos[i].nivel != _integrantes[i].nivel ||
          activos[i].activo != _integrantes[i].activo ||
          activos[i].foto != _integrantes[i].foto) {
        return false;
      }
    }
    for (var i = 0; i < pendientes.length; i++) {
      if (pendientes[i].id != _pendientes[i].id ||
          pendientes[i].nombre != _pendientes[i].nombre) {
        return false;
      }
    }
    return true;
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final lista = await _provider.listarUsuarios();
    final pendientes = await _provider.listarIntegrantesPendientes();
    final familyCode = await _provider.familyCode;
    if (mounted) {
      setState(() {
        _familyCode = familyCode;
        _pendientes = pendientes;
        _integrantes = lista
            .where(
              (user) => !pendientes.any((pending) => pending.id == user.id),
            )
            .toList();
        _cargando = false;
      });
    }
  }

  Future<void> _copiarCodigoFamilia() async {
    final code = _familyCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Código de familia copiado.')));
  }

  Future<void> _crearInvitacion() async {
    final result = await context.read<AppProvider>().createFamilyInvitation();
    if (!mounted) return;
    final code = result?['invitationCode'] as String?;
    if (result?['ok'] != true || code == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result?['error'] as String? ?? 'No se pudo crear la invitación.',
          ),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Invitación de un solo uso'),
        content: SelectableText(
          '$code\n\nCaduca en 7 días. La cuenta quedará pendiente hasta que la apruebes.',
          style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Copiar código'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
  }

  Future<void> _aprobar(User user) async {
    final result = await context.read<AppProvider>().approveFamilyMember(
      user.id!,
    );
    if (!mounted) return;
    if (result?['ok'] == true) {
      await _cargar();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result?['error'] as String? ?? 'No se pudo aprobar la cuenta.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _provider.removeListener(_onChange);
    super.dispose();
  }

  Future<void> _nuevoUsuario() async {
    final app = context.read<AppProvider>();
    final administradores = (await app.listarUsuarios())
        .where((user) => user.esAdmin)
        .length;
    if (!mounted) return;
    final datos = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _UsuarioFormDialog(puedeCrearAdmin: administradores < 2),
    );
    if (datos == null || !mounted) return;
    final passNuevo = (datos['password'] as String? ?? '').trim();
    try {
      await app.crearUsuario(
        nombre: datos['nombre'] as String,
        avatar: datos['avatar'] as String? ?? '😊',
        edad: (datos['edad'] as int?) ?? 0,
        fechaNacimiento: datos['fechaNacimiento'] as DateTime?,
        colorTema: datos['colorTema'] as String? ?? '',
        password: passNuevo.isNotEmpty ? passNuevo : '1234',
        rol: (datos['rol'] as String?) ?? 'integrante',
      );
      if (!mounted) return;
      await _cargar();
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _editarUsuario(User u) async {
    final app = context.read<AppProvider>();
    final datos = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _UsuarioFormDialog(usuario: u),
    );
    if (datos == null || !mounted) return;
    final passEdit = (datos['password'] as String? ?? '').trim();
    await app.editarUsuario(
      u.copyWith(
        nombre: datos['nombre'] as String,
        avatar: datos['avatar'] as String? ?? u.avatar,
        edad: (datos['edad'] as int?) ?? u.edad,
        fechaNacimiento: datos['fechaNacimiento'] as DateTime?,
        colorTema: datos['colorTema'] as String? ?? u.colorTema,
        rol: (datos['rol'] as String?) ?? u.rol,
        password: passEdit.isNotEmpty ? passEdit : u.password,
      ),
    );
    await _cargar();
  }

  Future<void> _eliminarUsuario(User u) async {
    final app = context.read<AppProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar integrante'),
        content: Text(
          '¿Eliminar a "${u.nombre}"? Se borrarán sus tareas y canjes.',
        ),
        actions: [
          DialogActions(
            onCancel: () => Navigator.pop(ctx, false),
            primary: DuoButton(
              fullWidth: false,
              label: 'Eliminar',
              color: AppColors.rojo,
              borderColor: AppColors.rojoOscuro,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await app.eliminarUsuario(u.id!);
    await _cargar();
  }

  Future<void> _toggleActivo(User u) async {
    final app = context.read<AppProvider>();
    await app.setUsuarioActivo(u.id!, !u.activo);
    await _cargar();
  }

  Future<void> _castigarUsuario(User u) async {
    final app = context.read<AppProvider>();
    final motivo = TextEditingController();
    final puntos = TextEditingController(text: '10');
    var tipo = 'disciplina';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Aplicar castigo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Castigo a ${u.nombre}. Los castigos son por portarse mal '
                'o desobediencia; la quita de puntos por no cumplir tareas se '
                'genera sola al vencer.',
                style: TextStyle(fontSize: 13, color: textoSuaveTema(context)),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: motivo,
                decoration: const InputDecoration(
                  labelText: 'Motivo',
                  hintText: 'Ej: desobedeció, se portó mal',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: puntos,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Puntos a quitar'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: tipo,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: const [
                  DropdownMenuItem(
                    value: 'disciplina',
                    child: Text('Castigo (portarse mal)'),
                  ),
                  DropdownMenuItem(
                    value: 'tarea',
                    child: Text('Quita por tarea sin cumplir'),
                  ),
                ],
                onChanged: (v) => setLocal(() => tipo = v!),
              ),
            ],
          ),
          actions: [
            DialogActions(
              onCancel: () => Navigator.pop(ctx),
              primary: DuoButton(
                fullWidth: false,
                label: 'Aplicar',
                color: AppColors.rojo,
                borderColor: AppColors.rojoOscuro,
                onPressed: () async {
                  final pts = int.tryParse(puntos.text) ?? 0;
                  final m = motivo.text.trim();
                  if (pts <= 0 || m.isEmpty) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text('Escribe un motivo y puntos válidos.'),
                      ),
                    );
                    return;
                  }
                  await app.castigarManual(
                    u.id!,
                    m,
                    pts,
                    tipo: tipo == 'tarea' ? 'tarea' : 'disciplina',
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _cargar();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _resetPassword(User u) async {
    final app = context.read<AppProvider>();
    final pass = TextEditingController(text: '1234');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restablecer contraseña'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Nueva contraseña para ${u.nombre}:',
              style: TextStyle(fontSize: 13, color: textoSuaveTema(context)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pass,
              decoration: const InputDecoration(labelText: 'Contraseña'),
            ),
          ],
        ),
        actions: [
          DialogActions(
            onCancel: () => Navigator.pop(ctx, false),
            primary: DuoButton(
              fullWidth: false,
              label: 'Restablecer',
              onPressed: () {
                if (pass.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await app.cambiarPassword(u.id!, pass.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Contraseña de ${u.nombre} actualizada')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gestionar integrantes')),
      body: Column(
        children: [
          if (_familyCode != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.home_work_outlined),
                  title: const Text('Código de familia'),
                  subtitle: SelectableText(
                    _familyCode!,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Copiar código',
                    onPressed: _copiarCodigoFamilia,
                    icon: const Icon(Icons.copy_rounded),
                  ),
                ),
              ),
            ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: 1 + _pendientes.length + _integrantes.length,
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: OutlinedButton.icon(
                              onPressed: _crearInvitacion,
                              icon: const Icon(Icons.link_rounded),
                              label: const Text('Crear invitación para unirse'),
                            ),
                          );
                        }
                        if (i <= _pendientes.length) {
                          final pendiente = _pendientes[i - 1];
                          return DuoCard(
                            child: ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.hourglass_top_rounded),
                              ),
                              title: Text(
                                pendiente.nombre,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: const Text(
                                'Esperando aprobación adulta',
                              ),
                              trailing: FilledButton(
                                onPressed: () => _aprobar(pendiente),
                                child: const Text('Aprobar'),
                              ),
                            ),
                          );
                        }
                        final u = _integrantes[i - 1 - _pendientes.length];
                        return DuoCard(
                          padding: EdgeInsets.zero,
                          child: Opacity(
                            opacity: u.activo ? 1 : 0.55,
                            child: ListTile(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      DetalleIntegranteScreen(usuarioId: u.id!),
                                ),
                              ),
                              leading: UserAvatar(user: u, radius: 22),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      u.nombre,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (!u.activo) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: textoSuaveTema(
                                          context,
                                        ).withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Inactivo',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: textoSuaveTema(context),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: Text(
                                '${u.edad} años · Nivel ${u.nivel} · ${u.puntosTotales} XP',
                              ),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Opciones',
                                onSelected: (opcion) {
                                  switch (opcion) {
                                    case 'activo':
                                      _toggleActivo(u);
                                      break;
                                    case 'castigo':
                                      _castigarUsuario(u);
                                      break;
                                    case 'editar':
                                      _editarUsuario(u);
                                      break;
                                    case 'password':
                                      _resetPassword(u);
                                      break;
                                    case 'eliminar':
                                      _eliminarUsuario(u);
                                      break;
                                  }
                                },
                                itemBuilder: (ctx) => [
                                  PopupMenuItem(
                                    value: 'activo',
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      leading: Icon(
                                        u.activo
                                            ? Icons.visibility_off
                                            : Icons.visibility,
                                        color: textoSuaveTema(context),
                                      ),
                                      title: Text(
                                        u.activo ? 'Inactivar' : 'Activar',
                                      ),
                                      trailing: u.activo
                                          ? null
                                          : Text(
                                              'Inactivo',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: textoSuaveTema(context),
                                              ),
                                            ),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'castigo',
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      leading: const Icon(
                                        Icons.gavel,
                                        color: AppColors.rojo,
                                      ),
                                      title: const Text('Aplicar castigo'),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'editar',
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      leading: const Icon(
                                        Icons.edit,
                                        color: AppColors.azul,
                                      ),
                                      title: const Text('Editar'),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'password',
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      leading: const Icon(
                                        Icons.lock_reset,
                                        color: AppColors.morado,
                                      ),
                                      title: const Text(
                                        'Restablecer contraseña',
                                      ),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'eliminar',
                                    child: ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      leading: const Icon(
                                        Icons.delete,
                                        color: AppColors.rojo,
                                      ),
                                      title: const Text('Eliminar'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: DuoButton(
                label: 'Nuevo integrante',
                icon: Icons.person_add_alt,
                onPressed: _nuevoUsuario,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UsuarioFormDialog extends StatefulWidget {
  final User? usuario;
  final bool puedeCrearAdmin;

  const _UsuarioFormDialog({this.usuario, this.puedeCrearAdmin = false});

  @override
  State<_UsuarioFormDialog> createState() => _UsuarioFormDialogState();
}

class _UsuarioFormDialogState extends State<_UsuarioFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombre;
  late final TextEditingController _colorTema;
  late final TextEditingController _password;
  String _rol = 'integrante';
  DateTime? _fechaNacimiento;

  @override
  void initState() {
    super.initState();
    final u = widget.usuario;
    _nombre = TextEditingController(text: u?.nombre ?? '');
    _colorTema = TextEditingController(text: u?.colorTema ?? '');
    _password = TextEditingController();
    _rol = u?.rol ?? 'integrante';
    _fechaNacimiento = u?.fechaNacimiento;
  }

  @override
  void dispose() {
    _nombre.dispose();
    _colorTema.dispose();
    _password.dispose();
    super.dispose();
  }

  int _edadDe(DateTime? fn) {
    if (fn == null) return 0;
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
    final edad = _edadDe(_fechaNacimiento);
    return HqFormDialog(
      title: Text(
        widget.usuario == null ? 'Nuevo integrante' : 'Editar integrante',
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 4),
              Text(
                'El avatar se genera con las iniciales y un color según el nombre.',
                style: TextStyle(fontSize: 12, color: textoSuaveTema(context)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nombre,
                decoration: const InputDecoration(labelText: 'Nombre'),
                validator: (v) => v == null || v.isEmpty ? 'Requerido' : null,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cake, color: AppColors.azul),
                title: Text(
                  _fechaNacimiento == null
                      ? 'Fecha de nacimiento'
                      : 'Edad: $edad años',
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
              ColorAvatarPicker(controller: _colorTema),
              const SizedBox(height: 12),
              if (widget.usuario == null)
                DropdownButtonFormField<String>(
                  initialValue: _rol,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: [
                    const DropdownMenuItem(
                      value: 'integrante',
                      child: Text('Hijo / Integrante'),
                    ),
                    if (widget.puedeCrearAdmin)
                      const DropdownMenuItem(
                        value: 'admin',
                        child: Text('Padre / Copadre'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _rol = v!),
                )
              else
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Rol'),
                  child: Text(
                    widget.usuario!.esAdmin
                        ? 'Padre / Copadre'
                        : 'Hijo / Integrante',
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                decoration: const InputDecoration(
                  labelText: 'Contraseña (dejar vacía = 1234)',
                ),
                obscureText: true,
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
              Navigator.pop(context, {
                'nombre': _nombre.text.trim(),
                'avatar': '',
                'edad': _edadDe(_fechaNacimiento),
                'fechaNacimiento': _fechaNacimiento,
                'colorTema': _colorTema.text.trim(),
                'rol': widget.usuario?.rol ?? _rol,
                'password': _password.text.trim(),
              });
            },
            label: 'Guardar',
          ),
        ),
      ],
    );
  }
}
