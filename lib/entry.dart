import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'design.dart';
import 'details.dart';
import 'jobs.dart';
import 'resume_view.dart';
import 'profession_picker.dart';

class ProfileError extends StateError {
  ProfileError(this.status, super.message);
  final int status;
}

class Account {
  Account(this.api);
  final JobApi api;
  String storage = '', error = '';
  Json? user;
  final views = <String>{};

  int _revision = 0;
  void accept(Json data) {
    _revision++;
    storage = data['storage'] ?? '';
    user = data['user'] as Json?;
    views
      ..clear()
      ..addAll((user?['views'] as List? ?? []).cast<String>());
  }

  Future<void> restore() async {
    try {
      final revision = _revision;
      final data = await api.get('/api/session');
      if (_revision == revision) accept(data);
    } catch (_) {
      error = 'El servidor no está disponible. Inténtalo de nuevo.';
    }
  }

  Future<Json> post(String action, Json data) => _request(action, data);

  Future<Json> _request(
    String action,
    Json data, [
    Future<void>? cancel,
  ]) async {
    final client = http.Client();
    try {
      final request =
          http.AbortableRequest(
              'POST',
              Uri.base.resolve('/api/$action'),
              abortTrigger: cancel,
            )
            ..headers.addAll({
              'Content-Type': 'application/json',
              'X-Camello': '1',
            })
            ..bodyBytes = utf8.encode(jsonEncode(data));
      final res = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 35));
      final response = jsonDecode(utf8.decode(res.bodyBytes)) as Json;
      if (res.statusCode != 200) {
        throw ProfileError(
          res.statusCode,
          response['message'] ?? 'No se pudo completar la solicitud.',
        );
      }
      return response;
    } finally {
      client.close();
    }
  }

  Future<void> signIn(
    bool register,
    Json values,
    Completer<void> cancel,
  ) async {
    final data = await _request(
      register ? 'register' : 'login',
      values,
      cancel.future,
    );
    if (cancel.isCompleted) return;
    if (data['user'] case {'uid': String uid} when uid.isNotEmpty) {
      accept(data);
    } else {
      throw const FormatException();
    }
  }

  Future<void> logout() async {
    await post('logout', {});
    _revision++;
    user = null;
    views.clear();
  }
}

class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.api, required this.builder});
  final JobApi api;
  final Widget Function(
    Account account,
    Future<void> Function() logout,
    void Function(bool create) openProfile,
    SearchResults market,
  )
  builder;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> {
  late final account = Account(widget.api);
  late final market = SearchResults(widget.api);
  bool inside = false;
  @override
  void initState() {
    super.initState();
    account.restore().then((_) {
      if (!mounted || inside || profileOpen) return;
      final form = ResumeView.form;
      setState(() {
        inside = account.user != null || ResumeView.load(null) != null;
      });
      if (account.user == null && (form == 'login' || form == 'register')) {
        openProfile(form == 'register');
      }
    });
    if (ResumeView.load(null) == null) update();
  }

  Future<void> update() async {
    await market.search('', '');
    while (mounted &&
        !inside &&
        account.user == null &&
        (market.loading || market.error != null)) {
      await Future<void>.delayed(const Duration(seconds: 4));
      if (mounted && !inside && account.user == null) {
        await market.search('', '', poll: true);
      }
    }
  }

  @override
  void dispose() {
    market.dispose();
    super.dispose();
  }

  Future<void> logout() async {
    try {
      await account.logout();
      ResumeView.clear();
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'No se pudo cerrar la sesión. Vuelve a intentar.');
      }
    }
  }

  bool profileOpen = false;

  /// El perfil es opcional. Lo guardado antes de crearlo pasa a la cuenta.
  void openProfile(bool create) {
    if (profileOpen) return;
    profileOpen = true;
    ResumeView.rememberForm(create);
    var register = create;
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (context) => StatefulBuilder(
              builder: (context, refresh) => Registration(
                account: account,
                register: register,
                switchMode: (mode) => mode == null
                    ? Navigator.pop(context)
                    : refresh(() {
                        register = mode;
                        ResumeView.rememberForm(mode);
                      }),
                success: () async {
                  final navigator = Navigator.of(context);
                  final guest = Notebook();
                  final own = Notebook(account.user!['uid'] as String);
                  if (await guest.restore() && await own.restore()) {
                    own.merge(guest);
                    if (await own.store()) await Notebook().store();
                  }
                  if (!mounted) return;
                  if (context.mounted &&
                      ModalRoute.of(context)?.isCurrent == true) {
                    navigator.pop();
                  }
                  setState(() => inside = true);
                },
              ),
            ),
          ),
        )
        .whenComplete(() {
          profileOpen = false;
          ResumeView.rememberForm(null);
        });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 370,
      ),
      reverseDuration: const Duration(milliseconds: 150),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(.025, 0), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
      ),
      child: inside || account.user != null
          ? KeyedSubtree(
              key: ValueKey(account.user?['uid'] ?? 'sin-perfil'),
              child: widget.builder(account, logout, openProfile, market),
            )
          : Landing(
              market: market,
              open: () => setState(() => inside = true),
              signIn: () => openProfile(false),
            ),
    );
  }
}

Widget wordmark() => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    const Icon(Icons.stacked_line_chart_rounded, color: lime, size: 34),
    gap,
    Text(
      'Camello',
      style: type(25, heavy, white).copyWith(letterSpacing: -1.25),
    ),
  ],
);

Widget catalogInfo(BuildContext context, SearchResults market) => IconButton(
  tooltip: 'Acerca del catálogo',
  onPressed: () => panel(context, Coverage(market)),
  style: IconButton.styleFrom(backgroundColor: Colors.white10),
  icon: const Icon(Icons.info_outline_rounded, color: aqua, size: 23),
);

class Landing extends StatelessWidget {
  const Landing({
    super.key,
    required this.market,
    required this.open,
    required this.signIn,
  });
  final SearchResults market;
  final VoidCallback open, signIn;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 900;
    final pad = narrow ? 22.0 : math.max(38.0, (size.width - 1220) / 2);
    final hero = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_on_outlined, size: 17, color: aqua),
            gap,
            Flexible(
              child: Text(
                'EMPLEO EN COLOMBIA',
                style: type(11, bold, aqua).copyWith(letterSpacing: 2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Tu próximo empleo,\n'),
                const TextSpan(
                  text: 'en un solo lugar.',
                  style: TextStyle(color: lime),
                ),
              ],
            ),
            style: type(
              68,
              heavy,
              white,
            ).copyWith(height: 1.10, letterSpacing: -3.3),
          ),
        ),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Text(
            'Camello reúne ofertas de toda Colombia. Busca por sector o ciudad, compara y guarda vacantes con tu perfil. Aquí no se publican ofertas directamente. Te postulas en el sitio original.',
            style: type(
              narrow ? 15 : 18,
              FontWeight.w500,
              dim,
            ).copyWith(height: 1.6),
          ),
        ),
        const SizedBox(height: 32),
        FilledButton(
          onPressed: open,
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            backgroundColor: lime,
            foregroundColor: night,
            padding: EdgeInsets.symmetric(
              vertical: 20,
              horizontal: narrow ? 19 : 26,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Iniciar mi búsqueda',
                  style: type(16, heavy, night),
                ),
              ),
              space,
              const Icon(Icons.arrow_forward_rounded, size: 22),
            ],
          ),
        ),
      ],
    );
    final chart = ListenableBuilder(
      listenable: market,
      builder: (_, _) => Pulse(market: market),
    );
    return Scaffold(
      backgroundColor: night,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Container(
            constraints: BoxConstraints(minHeight: size.height),
            padding: EdgeInsets.symmetric(horizontal: pad),
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(.64, -.17),
                radius: .75,
                colors: [Color(0xff103f41), night],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: narrow ? 78 : 96,
                  child: Row(
                    children: [
                      wordmark(),
                      const Spacer(),
                      if (!narrow) ...[
                        TextButton(
                          onPressed: () => panel(context, HowItWorks()),
                          child: Text(
                            'Cómo funciona',
                            style: type(14, medium, white),
                          ),
                        ),
                        space,
                        catalogInfo(context, market),
                        space,
                      ],
                      OutlinedButton(
                        onPressed: signIn,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          side: const BorderSide(color: Color(0xff496267)),
                        ),
                        child: Text(
                          narrow ? 'Ingresar' : 'Iniciar sesión',
                          style: type(14, bold, white),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(color: Color(0xff274148), height: 1),
                if (narrow) ...[
                  const SizedBox(height: 34),
                  hero,
                  SizedBox(
                    height: math.min(440.0, size.width * .9),
                    child: chart,
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => panel(context, HowItWorks()),
                        child: Text(
                          'Cómo funciona',
                          style: type(13, bold, white),
                        ),
                      ),
                      catalogInfo(context, market),
                    ],
                  ),
                ] else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(515.0, size.height - 253),
                    ),
                    child: Row(
                      children: [
                        Expanded(flex: 53, child: hero),
                        Expanded(
                          flex: 47,
                          child: SizedBox(
                            height: math.min(
                              620.0,
                              math.max(490.0, size.height - 270),
                            ),
                            child: chart,
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(color: Color(0xff274148), height: 1),
                const SizedBox(height: 26),
                Text(
                  'Consulta la vigencia y los requisitos en la publicación original antes de postularte.',
                  style: type(13, medium, dim),
                ),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HowItWorks extends StatelessWidget {
  const HowItWorks({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          dialogTitle(context, 'Cómo funciona'),
          for (final entry in const {
            '01   Define tu búsqueda':
                'Elige profesión, ciudad y condiciones. También puedes empezar por las ofertas del día.',
            '02   Revisa cada oportunidad':
                'Comprobamos origen, fecha, enlace y vigencia declarada. No podemos confirmar cuántas personas aplicaron ni si el empleador responderá.',
            '03   Decide y haz seguimiento':
                'Las fichas que abres se marcan como vistas. Compara hasta tres, postúlate en el portal original y registra tu avance.',
          }.entries) ...[
            space,
            Text(entry.key, style: type(16, bold, teal)),
            gap,
            Text(entry.value, style: type(14, medium, muted)),
          ],
        ],
      ),
    ),
  );
}

class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.market});
  final SearchResults market;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      controller.forward();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final market = widget.market;
    final cities = <String, int>{};
    for (final j in market.jobs) {
      if (j.city != 'Colombia') {
        cities.update(j.city, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final top = cities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final ready =
        market.jobs.isNotEmpty ||
        !market.loading && !market.busy && market.error == null;
    return LayoutBuilder(
      builder: (context, b) {
        final d = math.min(b.maxWidth, b.maxHeight);
        final scale = d < 370 ? 0.76 : 1.0;
        return Center(
          child: SizedBox.square(
            dimension: d,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: Orbit(
                        controller,
                        top
                            .take(3)
                            .map(
                              (e) => e.value / math.max(1, market.jobs.length),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ready ? '${market.jobs.length}' : '···',
                      style: type(d * .14, heavy, white).copyWith(height: 1.1),
                    ),
                    Text(
                      ready
                          ? 'ofertas disponibles'
                          : market.error == null
                          ? 'consultando…'
                          : 'sin conexión',
                      style: type(14 * scale, bold, dim),
                    ),
                    if (ready && (market.loading || market.incomplete))
                      Text('Muestra parcial', style: type(11, medium, lime)),
                  ],
                ),
                if (ready)
                  for (var i = 0; i < math.min(3, top.length); i++)
                    Align(
                      alignment: const [
                        Alignment(.79, -.78),
                        Alignment(-.98, .42),
                        Alignment(.74, .81),
                      ][i],
                      child: FadeTransition(
                        opacity: controller,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14 * scale,
                            vertical: 11 * scale,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xf111363b),
                            border: Border.all(color: const Color(0xff446064)),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.circle,
                                size: 9 * scale,
                                color: [lime, aqua, const Color(0xff9cbaff)][i],
                              ),
                              gap,
                              Flexible(
                                child: Text(
                                  top[i].key,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(13 * scale, medium, white),
                                ),
                              ),
                              gap,
                              Text(
                                '${top[i].value}',
                                style: type(14 * scale, heavy, white),
                              ),
                            ],
                          ),
                        ),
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

/// Tres arcos de participación sobre una retícula radial. El tramo tenue
/// representa las demás ubicaciones del catálogo.
class Orbit extends CustomPainter {
  Orbit(this.progress, this.weights) : super(repaint: progress);
  final Animation<double> progress;
  final List<double> weights;
  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeOutCubic.transform(progress.value);
    final c = size.center(Offset.zero), r = size.width / 2;
    final p = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(
        c,
        r * (.48 + i * .1),
        p
          ..strokeWidth = .7
          ..color = const Color(0x223ed8b5),
      );
    }
    for (var i = 0; i < 96; i++) {
      final angle = 2 * math.pi * i / 96;
      final v = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        c + v * r * .443,
        c + v * r * (i % 4 == 0 ? 0.475 : .46),
        p
          ..strokeWidth = 1
          ..color = const Color(0x795c9f9a),
      );
    }
    final dot = Paint();
    for (var band = 0; band < 34; band++) {
      final depth = band / 34;
      for (var i = 0; i < 186; i++) {
        final a = 2 * math.pi * i / 186;
        final wave =
            math.sin(a * 3 + depth * 3.5 + t * 1.2) * .079 +
            math.cos(a * 5 - depth * 3) * .038;
        final rr = r * (.63 + depth * .23 + wave) * (.7 + .3 * t);
        final strength =
            .18 + .7 * math.pow(math.cos(a * 2.5 + depth * 1.7), 2);
        final color = Color.lerp(
          aqua,
          lime,
          .5 + .5 * math.sin(a * 2 + depth * 3),
        )!;
        canvas.drawCircle(
          c + Offset(math.cos(a), math.sin(a)) * rr,
          r * (.0021 + depth * .0023),
          dot..color = color.withValues(alpha: strength * t),
        );
      }
    }
    final circle = Rect.fromCircle(center: c, radius: r * .404);
    p
      ..strokeWidth = r * .027
      ..color = const Color(0xff24464a)
      ..strokeCap = StrokeCap.butt;
    canvas.drawCircle(c, r * .404, p);
    var start = -math.pi * .5;
    for (var i = 0; i < weights.length; i++) {
      final arc = weights[i] * math.pi * 2 * t;
      canvas.drawArc(
        circle,
        start,
        math.max(0.0, arc - .019),
        false,
        p..color = [lime, aqua, const Color(0xff9cbaff)][i],
      );
      start += arc;
    }
  }

  @override
  bool shouldRepaint(Orbit old) => true;
}

class Registration extends StatefulWidget {
  const Registration({
    super.key,
    required this.account,
    required this.register,
    required this.switchMode,
    required this.success,
  });
  final Account account;
  final bool register;
  final ValueChanged<bool?> switchMode;
  final Future<void> Function() success;
  @override
  State<Registration> createState() => _RegistrationState();
}

class _RegistrationState extends State<Registration> {
  final name = TextEditingController(),
      profession = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController();
  bool consent = false, hidden = true;
  String error = '';
  TextEditingController? invalid;
  final nameFocus = FocusNode(),
      emailFocus = FocusNode(),
      passwordFocus = FocusNode();
  Completer<void>? pending;
  bool get busy => pending != null;
  int edits = 0;

  void cancel() {
    pending?.complete();
    pending = null;
  }

  @override
  void dispose() {
    cancel();
    for (final node in [nameFocus, emailFocus, passwordFocus]) {
      node.dispose();
    }
    for (final c in [name, profession, email, password]) {
      c.dispose();
    }
    super.dispose();
  }

  FocusNode? focusFor(TextEditingController c) => c == name
      ? nameFocus
      : c == email
      ? emailFocus
      : c == password
      ? passwordFocus
      : null;

  void edited() {
    edits++;
    if (error.isEmpty) return;
    setState(() {
      invalid = null;
      error = '';
    });
  }

  void report(String message, [TextEditingController? target]) {
    setState(() {
      error = message;
      invalid = target;
    });
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || invalid != target) return;
      final node = focusFor(target);
      node?.requestFocus();
      if (node?.context != null) {
        Scrollable.ensureVisible(node!.context!, alignment: .45);
      }
    });
  }

  bool validate() {
    final fullName = name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final address = email.text.trim();
    final length = password.text.runes.length;
    if (widget.register &&
        (fullName.runes.length > 100 ||
            RegExp(r'\p{L}', unicode: true).allMatches(fullName).length < 2 ||
            !RegExp(r"^[\p{L} '’\-]+$", unicode: true).hasMatch(fullName))) {
      report('Usa letras en tu nombre y un máximo de 100 caracteres.', name);
    } else if (address.runes.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
      report('Escribe un correo válido, por ejemplo nombre@correo.com.', email);
    } else if (length == 0) {
      report('Escribe tu contraseña.', password);
    } else if (length > 128 || (widget.register && length < 12)) {
      report(
        widget.register
            ? 'Usa entre 12 y 128 caracteres.'
            : 'Usa hasta 128 caracteres.',
        password,
      );
    } else if (widget.register && !consent) {
      report('Acepta el tratamiento de datos para crear tu perfil.');
    } else {
      return true;
    }
    return false;
  }

  Future<void> recover() async {
    final address = await showDialog<String>(
      context: context,
      builder: (_) =>
          RecoveryDialog(account: widget.account, initial: email.text.trim()),
    );
    if (!mounted || address == null) return;
    email.text = address;
    password.clear();
    edited();
    passwordFocus.requestFocus();
  }

  Future<void> send() async {
    if (busy || !validate()) return;
    final attempt = Completer<void>();
    final revision = edits;
    setState(() {
      pending = attempt;
      error = '';
      invalid = null;
    });
    try {
      await widget.account.signIn(widget.register, {
        'email': email.text.trim(),
        'password': password.text,
        if (widget.register) ...{
          'name': name.text.trim(),
          'profession': profession.text.trim(),
          'consent': consent,
        },
      }, attempt);
      if (mounted && pending == attempt) await widget.success();
    } catch (e) {
      if (!mounted || pending != attempt) return;
      if (revision != edits) {
        report(
          'El envío anterior falló. Vuelve a enviar los datos corregidos.',
        );
      } else if (e is ProfileError && e.status == 409 && widget.register) {
        report(
          'Este correo ya tiene una cuenta. Inicia sesión o usa otro correo.',
          email,
        );
      } else if (e is ProfileError && e.status == 401 && !widget.register) {
        password.clear();
        report('Revisa el correo y vuelve a escribir la contraseña.', password);
      } else if (e is ProfileError) {
        report(e.message);
      } else {
        report(
          'No se pudo confirmar la sesión. Revisa tu conexión y vuelve a intentarlo.',
        );
      }
    } finally {
      if (mounted && pending == attempt) setState(cancel);
    }
  }

  Widget field(
    String label,
    TextEditingController c,
    TextInputType kind, {
    bool secret = false,
  }) => Padding(
    key: ObjectKey(c),
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
      keyboardType: kind,
      obscureText: secret && hidden,
      enableSuggestions: !secret,
      autocorrect: false,
      focusNode: focusFor(c),
      onChanged: (_) => edited(),
      textInputAction: secret ? TextInputAction.done : TextInputAction.next,
      // Evita desconectar el teclado web al enviar con Enter.
      onEditingComplete: secret ? () {} : null,
      onSubmitted: secret ? (_) => send() : null,
      style: type(14, medium),
      decoration: InputDecoration(
        labelText: label,
        errorText: invalid == c ? error : null,
        errorMaxLines: 4,
        filled: true,
        fillColor: white,
        border: const OutlineInputBorder(borderRadius: smallCorners),
        enabledBorder: const OutlineInputBorder(
          borderRadius: smallCorners,
          borderSide: BorderSide(color: border),
        ),
        suffixIcon: secret
            ? IconButton(
                tooltip: 'Mostrar u ocultar contraseña',
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              )
            : null,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final create = widget.register;
    return Scaffold(
      backgroundColor: night,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-.48, -.53),
            radius: 1.05,
            colors: [Color(0xff166357), night],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 510),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        wordmark(),
                        TextButton.icon(
                          onPressed: () {
                            cancel();
                            widget.switchMode(null);
                          },
                          icon: const Icon(Icons.west_rounded, color: dim),
                          label: Text('Volver', style: type(13, bold, white)),
                        ),
                      ],
                    ),
                    space,
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xffd7f5ea), white, Color(0xffe6efee)],
                        ),
                        border: Border.all(color: white),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55001519),
                            blurRadius: 48,
                            offset: Offset(0, 18),
                          ),
                        ],
                      ),
                      padding: EdgeInsets.all(
                        MediaQuery.sizeOf(context).width < 500 ? 18 : 32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            create ? 'Crea tu perfil' : 'Qué bueno verte',
                            style: type(27, heavy),
                          ),
                          gap,
                          Text(
                            create
                                ? 'Guarda ofertas en tu perfil. Si indicas tu profesión, la usaremos en «Ofertas para mí».'
                                : 'Ingresa para continuar tu búsqueda.',
                            style: type(14, medium, muted),
                          ),
                          if (widget.account.storage == 'Local') ...[
                            gap,
                            Text(
                              'Modo local · El perfil se guarda solo en este equipo.',
                              style: type(12, bold, teal),
                            ),
                          ],
                          space,
                          if (create)
                            field('Nombre completo', name, TextInputType.name),
                          if (create)
                            ProfessionPicker(
                              controller: profession,
                              onChanged: edited,
                            ),
                          field(
                            'Correo electrónico',
                            email,
                            TextInputType.emailAddress,
                          ),
                          field(
                            create
                                ? 'Contraseña · mínimo 12 caracteres'
                                : 'Contraseña',
                            password,
                            TextInputType.visiblePassword,
                            secret: true,
                          ),
                          if (!create)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: busy ? null : recover,
                                child: const Text('¿Olvidaste tu contraseña?'),
                              ),
                            ),
                          if (create) ...[
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: consent,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                'Autorizo guardar mi perfil y el historial de ofertas abiertas para personalizar la búsqueda.',
                                style: type(12.5, medium),
                              ),
                              onChanged: (v) {
                                edited();
                                setState(() => consent = v == true);
                              },
                            ),
                            gap,
                          ],
                          if (error.isNotEmpty && invalid == null) ...[
                            Text(
                              error,
                              style: type(13, bold, Colors.red.shade800),
                            ),
                            gap,
                          ],
                          FilledButton(
                            onPressed: busy ? null : send,
                            child: Text(
                              busy
                                  ? 'Un momento…'
                                  : create
                                  ? 'Crear perfil'
                                  : 'Ingresar a Camello',
                            ),
                          ),
                          gap,
                          TextButton(
                            onPressed: () {
                              cancel();
                              setState(() {
                                error = '';
                                invalid = null;
                                hidden = true;
                                password.clear();
                              });
                              widget.switchMode(!create);
                              if (create && email.text.isNotEmpty) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && !widget.register) {
                                    passwordFocus.requestFocus();
                                  }
                                });
                              }
                            },
                            child: Text(
                              create
                                  ? 'Ya tengo cuenta · Iniciar sesión'
                                  : 'Crear una cuenta',
                            ),
                          ),
                        ],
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
}

class RecoveryDialog extends StatefulWidget {
  const RecoveryDialog({
    super.key,
    required this.account,
    required this.initial,
  });
  final Account account;
  final String initial;
  @override
  State<RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<RecoveryDialog> {
  late final email = TextEditingController(text: widget.initial);
  final code = TextEditingController(), password = TextEditingController();
  bool pending = false, done = false;
  String error = '';
  bool get local => widget.account.storage == 'Local';
  bool get firebase => widget.account.storage == 'Firebase Auth';

  @override
  void dispose() {
    email.dispose();
    code.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (pending) return;
    final address = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      setState(() => error = 'Escribe un correo válido.');
      return;
    }
    if (local &&
        (code.text.trim().isEmpty ||
            password.text.runes.length < 12 ||
            password.text.runes.length > 128)) {
      setState(
        () => error =
            'Ingresa el código y una contraseña de 12 a 128 caracteres.',
      );
      return;
    }
    setState(() {
      pending = true;
      error = '';
    });
    try {
      await widget.account.post('recover', {
        'email': address,
        if (local) ...{'code': code.text.trim(), 'password': password.text},
      });
      if (mounted) setState(() => done = true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ProfileError
              ? e.message
              : 'No pudimos contactar al servidor. Vuelve a intentar.',
        );
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: white,
    surfaceTintColor: Colors.transparent,
    scrollable: true,
    insetPadding: const EdgeInsets.all(16),
    icon: const Icon(Icons.lock_reset_rounded, size: 34, color: teal),
    title: Text('Recuperar contraseña', style: type(21, heavy)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (done)
            Text(
              local
                  ? 'Contraseña actualizada. Inicia sesión con tu nueva clave.'
                  : 'Si existe una cuenta para ese correo, recibirás un enlace. Revisa también la carpeta de spam.',
              style: type(14, medium),
            )
          else if (!local && !firebase)
            Text(
              'Pide ayuda al administrador de esta instalación para recuperar el acceso.',
              style: type(14, medium),
            )
          else ...[
            Text(
              local
                  ? 'En el equipo donde se guarda el perfil, abre una terminal en la carpeta de Camello y ejecuta este comando. El código dura 15 minutos.'
                  : 'Te enviaremos un enlace para elegir una contraseña nueva.',
              style: type(14, medium, muted),
            ),
            if (local) ...[
              gap,
              SelectableText(
                'python -m backend.recover',
                style: type(14, bold, teal),
              ),
            ],
            space,
            TextField(
              controller: email,
              readOnly: pending,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Correo de la cuenta',
              ),
            ),
            if (local) ...[
              gap,
              TextField(
                controller: code,
                readOnly: pending,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Código de recuperación',
                ),
              ),
              gap,
              TextField(
                controller: password,
                readOnly: pending,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Nueva contraseña',
                  helperText: 'De 12 a 128 caracteres',
                ),
              ),
            ],
            if (error.isNotEmpty) ...[
              gap,
              Text(error, style: type(13, bold, Colors.red.shade800)),
            ],
          ],
        ],
      ),
    ),
    actions: [
      if (!done)
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      if (done || local || firebase)
        FilledButton(
          onPressed: pending
              ? null
              : done
              ? () => Navigator.pop(context, email.text.trim())
              : submit,
          child: Text(
            done
                ? 'Volver a ingresar'
                : pending
                ? 'Un momento…'
                : local
                ? 'Cambiar contraseña'
                : 'Enviar enlace',
          ),
        ),
    ],
  );
}
