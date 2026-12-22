import 'package:flutter/material.dart';

import 'jobs.dart';

const ink = Color(0xff142e39),
    teal = Color(0xff007869),
    muted = Color(0xff556a78);
const border = Color(0xffdfe7ea),
    mint = Color(0xffe5f6f1),
    paper = Color(0xfff6f8fa);
const night = Color(0xff071d24),
    lime = Color(0xffd4fa83),
    aqua = Color(0xff66ead1),
    dim = Color(0xffb7cdce);
const white = Colors.white;
const gap = SizedBox(width: 8, height: 8);
const space = SizedBox(width: 16, height: 16);
const line = Divider(height: 1, color: border);
const corners = BorderRadius.all(Radius.circular(16));
const smallCorners = BorderRadius.all(Radius.circular(11));

TextStyle type([
  double size = 14,
  FontWeight weight = FontWeight.w500,
  Color color = ink,
]) => TextStyle(
  fontFamily: 'Plus Jakarta Sans',
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.4,
  letterSpacing: size >= 24 ? -.9 : (size >= 17 ? -.35 : 0),
);
const bold = FontWeight.w700, heavy = FontWeight.w800, medium = FontWeight.w600;

ThemeData camelloTheme() {
  final shape = RoundedRectangleBorder(borderRadius: smallCorners);
  return ThemeData(
    fontFamily: 'Plus Jakarta Sans',
    scaffoldBackgroundColor: paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
      primary: teal,
      surface: white,
      onSurface: ink,
    ),
    dividerColor: border,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        backgroundColor: teal,
        foregroundColor: white,
        textStyle: type(14, bold),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: const BorderSide(color: border),
        textStyle: type(13, bold),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: type(13, bold)),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CustomPaint(size: const Size.square(38), painter: _Mark()),
      gap,
      Text('Camello', style: type(25, heavy).copyWith(letterSpacing: -1.25)),
    ],
  );
}

class _Mark extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 40);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 40, 40),
        const Radius.circular(12),
      ),
      Paint()..color = teal,
    );
    c.drawPath(
      Path()
        ..moveTo(7, 28)
        ..lineTo(14, 15)
        ..quadraticBezierTo(16, 12, 18, 15)
        ..lineTo(24, 26)
        ..moveTo(20, 20)
        ..lineTo(23, 15)
        ..quadraticBezierTo(25, 12, 27, 15)
        ..lineTo(34, 28),
      Paint()
        ..color = white
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    c.drawCircle(
      const Offset(30, 8),
      3,
      Paint()..color = const Color(0xffffd15a),
    );
  }

  @override
  bool shouldRepaint(_Mark old) => false;
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.onTap,
    this.padding = 20,
    this.selected = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double padding;
  final bool selected;

  @override
  Widget build(BuildContext context) => Material(
    color: white,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: corners,
      side: BorderSide(
        color: selected ? teal : border,
        width: selected ? 1.5 : 1,
      ),
    ),
    child: InkWell(
      onTap: onTap,
      hoverColor: const Color(0xfff9fdfc),
      child: Padding(padding: EdgeInsets.all(padding), child: child),
    ),
  );
}

IconData areaIcon(String area) => switch (area) {
  'Legal' => Icons.balance_rounded,
  'Talento humano y SST' => Icons.groups_outlined,
  'Salud' => Icons.medical_services_outlined,
  'Educación' => Icons.school_outlined,
  'Mercadeo, diseño y medios' => Icons.palette_outlined,
  'Tecnología y datos' => Icons.code_rounded,
  'Hotelería y cocina' => Icons.restaurant_rounded,
  'Logística y transporte' => Icons.local_shipping_outlined,
  'Administración y finanzas' => Icons.calculate_outlined,
  'Ventas y servicio al cliente' => Icons.storefront_outlined,
  'Producción y mantenimiento' => Icons.precision_manufacturing_outlined,
  'Ingeniería y construcción' => Icons.engineering_outlined,
  'Aseo y seguridad' => Icons.shield_outlined,
  _ => Icons.work_outline_rounded,
};

class CompanyMark extends StatelessWidget {
  const CompanyMark(this.job, {super.key});
  final Job job;

  @override
  Widget build(BuildContext context) {
    final unknown = job.company == 'Empresa no informada';
    final label = unknown ? job.portal : job.company;
    final words = label.split(' ').where((e) => e.isNotEmpty);
    final initials = words.length > 1
        ? words.take(2).map((w) => w[0]).join()
        : (label.length <= 3 ? label : label[0]);
    const palette = [
      Color(0xff2458c0),
      Color(0xff7956c7),
      Color(0xffbc4b20),
      Color(0xff027c78),
      Color(0xffad2976),
      Color(0xff215a8c),
    ];
    final color = switch (label) {
      'SGS' => const Color(0xffbe4a0a),
      'AECOM' => const Color(0xff215a8c),
      'Magneto' => const Color(0xff663cb1),
      'Computrabajo' => const Color(0xff2469c1),
      _ => palette[label.codeUnits.fold(0, (a, b) => a + b) % palette.length],
    };
    return Container(
      width: 50,
      height: 50,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: unknown ? mint : color.withValues(alpha: .10),
        borderRadius: const BorderRadius.all(Radius.circular(13)),
      ),
      child: unknown
          ? Icon(areaIcon(job.area), color: teal)
          : Text(
              initials.toUpperCase(),
              style: type(initials.length > 2 ? 16 : 19, heavy, color),
            ),
    );
  }
}

class Fact extends StatelessWidget {
  const Fact(this.icon, this.label, {super.key, this.highlight = false});
  final IconData icon;
  final String label;
  final bool highlight;
  @override
  Widget build(BuildContext context) {
    final color = highlight ? teal : const Color(0xff405868);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: highlight ? mint : const Color(0xfff2f5f8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: type(12.5, medium, color))),
        ],
      ),
    );
  }
}

Color portalColor(String portal) => switch (portal) {
  'LinkedIn' => const Color(0xff0a66c2),
  'Computrabajo' => const Color(0xff2362ac),
  'Magneto' => const Color(0xff6941c6),
  'elempleo.com' => const Color(0xff087b9b),
  'SmartRecruiters' => const Color(0xff0e766e),
  'Greenhouse' => const Color(0xff287448),
  'Lever' => const Color(0xffac4c21),
  'Cerrejón' => const Color(0xff86620a),
  'Teleperformance' => const Color(0xff6544ad),
  'Nu Colombia' => const Color(0xff820ad1),
  'Rappi' => const Color(0xffc44435),
  'Addi' => const Color(0xff1858b2),
  _ => const Color(0xff086b60),
};

class PortalBadge extends StatelessWidget {
  const PortalBadge(this.portal, {super.key});
  final String portal;

  @override
  Widget build(BuildContext context) {
    final color = portalColor(portal);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        border: Border.all(color: color.withValues(alpha: .22)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.language_rounded, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(child: Text(portal, style: type(12, bold, color))),
        ],
      ),
    );
  }
}

class JobSummary extends StatelessWidget {
  const JobSummary(
    this.job, {
    super.key,
    required this.saved,
    required this.toggle,
    this.expanded = false,
  });
  final Job job;
  final bool saved, expanded;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CompanyMark(job),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              job.title,
              style: type(expanded ? 21 : 17.5, bold),
              maxLines: expanded ? null : 2,
              overflow: expanded ? null : TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 9,
              runSpacing: 3,
              children: [
                if (job.hasCompany)
                  Text(job.company, style: type(13.5, bold, ink))
                else if (expanded)
                  Text(
                    'Empresa no informada',
                    style: type(13.5, medium, muted),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: muted,
                    ),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        job.city,
                        style: type(13.5, FontWeight.w500, muted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      IconButton(
        tooltip: saved ? 'Quitar de guardados' : 'Guardar empleo',
        onPressed: toggle,
        icon: Icon(
          saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
          color: saved ? teal : muted,
        ),
      ),
    ],
  );
}

class JobCard extends StatelessWidget {
  const JobCard({
    super.key,
    required this.job,
    required this.onOpen,
    required this.toggle,
    required this.saved,
    required this.compare,
    required this.selected,
    required this.today,
    this.step,
  });
  final Job job;
  final VoidCallback onOpen, toggle, compare;
  final bool selected, saved;
  final DateTime today;
  final String? step;
  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 600;
    final expired = job.expired(today);
    return Surface(
      padding: small ? 16 : 22,
      onTap: onOpen,
      selected: selected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (job.isPractice || step != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (job.isPractice)
                  Tag(Icons.school_rounded, job.field('practice')),
                if (step != null)
                  Fact(Icons.check_circle_outline, step!, highlight: true),
              ],
            ),
            const SizedBox(height: 12),
          ],
          JobSummary(job, saved: saved, toggle: toggle),
          const SizedBox(height: 14),
          Text(
            job.salary,
            style: job.salaryMin == null
                ? type(14, medium, muted)
                : type(18, heavy, teal),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (job.field('mode').isNotEmpty)
                Fact(
                  job.field('mode') == 'Remoto'
                      ? Icons.home_work_outlined
                      : Icons.domain_outlined,
                  job.field('mode'),
                ),
              // La etiqueta de práctica ya dice el tipo de contrato.
              if (job.field('contract').isNotEmpty &&
                  job.field('contract') != job.field('practice'))
                Fact(Icons.description_outlined, job.field('contract')),
              if (job.experienceLabel.isNotEmpty)
                Fact(Icons.timeline_rounded, job.experienceLabel),
              if (job.field('education').isNotEmpty)
                Fact(Icons.school_outlined, job.field('education')),
            ],
          ),
          const SizedBox(height: 16),
          line,
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      job.links.length > 1
                          ? '${job.portal} +${job.links.length - 1}'
                          : job.portal,
                      style: type(12.5, bold, portalColor(job.portal)),
                    ),
                    Text(
                      expired ? 'Vencida' : job.age(today),
                      style: type(12.5, medium, muted),
                    ),
                    if (job.expires != null && !expired)
                      Text(
                        'Cierra ${dateLabel(job.expires!)}',
                        style: type(12.5, medium, muted),
                      ),
                  ],
                ),
              ),
              if (small)
                IconButton(
                  tooltip: selected ? 'Quitar de la comparación' : 'Comparar',
                  onPressed: compare,
                  icon: Icon(
                    selected
                        ? Icons.check_box_rounded
                        : Icons.compare_arrows_rounded,
                    size: 20,
                    color: selected ? teal : muted,
                  ),
                )
              else
                TextButton.icon(
                  onPressed: compare,
                  style: TextButton.styleFrom(
                    foregroundColor: selected ? teal : muted,
                  ),
                  icon: Icon(
                    selected
                        ? Icons.check_box_rounded
                        : Icons.compare_arrows_rounded,
                    size: 18,
                  ),
                  label: Text(selected ? 'En comparación' : 'Comparar'),
                ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: onOpen,
                style: FilledButton.styleFrom(
                  backgroundColor: mint,
                  foregroundColor: teal,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                ),
                child: const Text('Ver oferta'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Etiqueta destacada con los colores de la portada.
class Tag extends StatelessWidget {
  const Tag(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: const ShapeDecoration(color: lime, shape: StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: night),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: type(12, heavy, night))),
      ],
    ),
  );
}
