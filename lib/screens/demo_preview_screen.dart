import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons_500.dart' as lucide500;

import '../theme/app_theme.dart';
import '../widgets/approval_chart.dart';
import '../widgets/hq_design.dart';

class DemoPreviewApp extends StatelessWidget {
  const DemoPreviewApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'HogarQuest · Demo visual',
    theme: AppTheme.light(),
    home: const DemoPreviewScreen(),
  );
}

class DemoPreviewScreen extends StatefulWidget {
  const DemoPreviewScreen({super.key});

  @override
  State<DemoPreviewScreen> createState() => _DemoPreviewScreenState();
}

class _DemoPreviewScreenState extends State<DemoPreviewScreen> {
  int _tab = 0;
  int _rankingSection = 0;
  int _period = 0;

  late final List<(DateTime, int)> _sampleData = List.generate(7, (index) {
    final today = DateTime.now();
    final monday = today.subtract(Duration(days: today.weekday - 1));
    return (
      monday.add(Duration(days: index)),
      const [2, 4, 1, 5, 3, 6, 2][index],
    );
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          const _DemoBanner(),
          Expanded(
            child: IndexedStack(index: _tab, children: [_home(), _ranking()]),
          ),
        ],
      ),
    ),
    bottomNavigationBar: _DemoNavigationBar(
      selectedIndex: _tab,
      onSelected: (index) => setState(() => _tab = index),
    ),
  );

  Widget _home() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: [
      const ReferenciaTitulo(
        'COMPITE EN FAMILIA',
        'Inicio',
        leadingIcon: lucide500.LucideIcons500.house,
      ),
      Row(
        children: const [
          Expanded(
            child: MetricCard(
              'Puntos',
              '42',
              lucide500.LucideIcons500.zap,
              Color(0xFFE5F3ED),
              accent: AppColors.verde,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: MetricCard(
              'Tareas',
              '12',
              lucide500.LucideIcons500.check,
              Color(0xFFE8F8FC),
              accent: AppColors.azul,
            ),
          ),
          SizedBox(width: 10),
          Expanded(
            child: MetricCard(
              'Racha',
              '3 días',
              lucide500.LucideIcons500.flame,
              Color(0xFFFFF6D6),
              accent: AppColors.amarillo,
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),
      AprobacionesChartCard(
        data: _sampleData,
        puntosActuales: 23,
        puntosAnteriores: 18,
      ),
      const SizedBox(height: 16),
      const CardBox(
        margin: EdgeInsets.zero,
        child: Row(
          children: [
            Icon(
              lucide500.LucideIcons500.sparkles,
              color: AppColors.verde,
              size: 24,
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                '¡Vas muy bien! Sigue completando tareas para sumar puntos.',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _ranking() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: [
      const ReferenciaTitulo(
        'COMPITE EN FAMILIA',
        'Ranking',
        leadingIcon: lucide500.LucideIcons500.star,
      ),
      PillSegment(
        index: _rankingSection,
        onChanged: (index) => setState(() => _rankingSection = index),
        items: const [
          (icon: lucide500.LucideIcons500.usersRound, label: 'Familiar'),
          (icon: lucide500.LucideIcons500.medal, label: 'Liga'),
          (icon: lucide500.LucideIcons500.award, label: 'Fama'),
        ],
      ),
      if (_rankingSection == 0) ...[
        PillSegment(
          index: _period,
          onChanged: (index) => setState(() => _period = index),
          items: const [
            (icon: lucide500.LucideIcons500.calendarDays, label: 'Semanal'),
            (icon: lucide500.LucideIcons500.calendarRange, label: 'Mensual'),
          ],
        ),
        _FamilyRankingCard(period: _period),
      ] else
        _OtherRankingCard(section: _rankingSection),
    ],
  );
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF6D6),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFF4D47B)),
    ),
    child: const Row(
      children: [
        Icon(
          lucide500.LucideIcons500.shieldCheck,
          size: 17,
          color: AppColors.amarilloOscuro,
        ),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'DEMO LOCAL · DATOS FICTICIOS · SIN CONEXIÓN',
            style: TextStyle(
              color: AppColors.amarilloOscuro,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FamilyRankingCard extends StatelessWidget {
  final int period;

  const _FamilyRankingCard({required this.period});

  @override
  Widget build(BuildContext context) => CardBox(
    margin: EdgeInsets.zero,
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    child: Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Ranking familiar',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
            ),
            Text(
              period == 0 ? 'ESTA SEMANA' : 'ESTE MES',
              style: const TextStyle(
                color: AppColors.verdeOscuro,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const SizedBox(height: 270, child: _DemoPodium()),
        const SizedBox(height: 12),
        const Divider(),
        const _RankListRow(place: '4', name: 'Lucía', points: 18),
        const _RankListRow(place: '5', name: 'Daniel', points: 12),
      ],
    ),
  );
}

class _DemoPodium extends StatelessWidget {
  const _DemoPodium();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: const [
      Expanded(
        child: _PodiumPlace(
          name: 'Mateo',
          points: 28,
          position: 2,
          height: 108,
          color: Color(0xFFB7C7D3),
        ),
      ),
      Expanded(
        child: _PodiumPlace(
          name: 'Valentina',
          points: 42,
          position: 1,
          height: 145,
          color: AppColors.amarillo,
        ),
      ),
      Expanded(
        child: _PodiumPlace(
          name: 'Sofía',
          points: 25,
          position: 3,
          height: 90,
          color: Color(0xFFD98A59),
        ),
      ),
    ],
  );
}

class _PodiumPlace extends StatelessWidget {
  final String name;
  final int points;
  final int position;
  final double height;
  final Color color;

  const _PodiumPlace({
    required this.name,
    required this.points,
    required this.position,
    required this.height,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (position == 1)
        const Icon(
          lucide500.LucideIcons500.crown,
          size: 22,
          color: AppColors.amarillo,
        )
      else
        const SizedBox(height: 22),
      CircleAvatar(
        radius: 25,
        backgroundColor: color.withValues(alpha: 0.22),
        child: Text(
          name.substring(0, 1),
          style: TextStyle(
            color: color == AppColors.amarillo
                ? AppColors.amarilloOscuro
                : textoTema(context),
            fontSize: 21,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      const SizedBox(height: 5),
      Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
      ),
      Text(
        '$points XP',
        style: TextStyle(
          color: textoSuaveTema(context),
          fontWeight: FontWeight.w700,
          fontSize: 11,
        ),
      ),
      const SizedBox(height: 8),
      Container(
        height: height,
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.only(top: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: Text(
          '$position',
          style: TextStyle(
            color: color == AppColors.amarillo
                ? AppColors.amarilloOscuro
                : textoTema(context),
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    ],
  );
}

class _RankListRow extends StatelessWidget {
  final String place;
  final String name;
  final int points;

  const _RankListRow({
    required this.place,
    required this.name,
    required this.points,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        SizedBox(
          width: 30,
          child: Text(
            place,
            style: const TextStyle(
              color: AppColors.grisMedio,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        CircleAvatar(
          radius: 17,
          backgroundColor: AppColors.verdeFondo,
          child: Text(
            name.substring(0, 1),
            style: const TextStyle(
              color: AppColors.verdeOscuro,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        Text('$points XP', style: const TextStyle(fontWeight: FontWeight.w900)),
      ],
    ),
  );
}

class _OtherRankingCard extends StatelessWidget {
  final int section;

  const _OtherRankingCard({required this.section});

  @override
  Widget build(BuildContext context) => CardBox(
    margin: EdgeInsets.zero,
    child: Column(
      children: [
        Icon(
          section == 1
              ? lucide500.LucideIcons500.medal
              : lucide500.LucideIcons500.award,
          color: AppColors.morado,
          size: 34,
        ),
        const SizedBox(height: 8),
        Text(
          section == 1 ? 'Liga de esta semana' : 'Salón de la fama',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          section == 1
              ? 'Valentina lidera la Liga Oro con 42 XP.'
              : 'Valentina desbloqueó 8 insignias esta temporada.',
          textAlign: TextAlign.center,
          style: TextStyle(color: textoSuaveTema(context)),
        ),
      ],
    ),
  );
}

class _DemoNavigationBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _DemoNavigationBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selectedIndex,
    onDestinationSelected: onSelected,
    destinations: const [
      NavigationDestination(
        icon: Icon(lucide500.LucideIcons500.house, size: 20),
        label: 'Inicio',
      ),
      NavigationDestination(
        icon: Icon(lucide500.LucideIcons500.trophy, size: 20),
        label: 'Ranking',
      ),
    ],
  );
}
