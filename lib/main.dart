import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'bots_premium.dart';
import 'config.dart';
import 'dashboard_premium.dart';
import 'deep_links.dart';
import 'developer_premium.dart';
import 'email_verify.dart';
import 'notifications.dart';
import 'plans_premium.dart';
import 'push.dart';
import 'realtime.dart';
import 'screens.dart';
import 'settings_premium.dart';
import 'update.dart';
import 'theme.dart';
import 'wallet_premium.dart';
import 'websites.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  final config = await AppConfig.load();
  // Push setup (Firebase + local notifications). Silently a
  // no-op when this build has no google-services.json, and it
  // never requests permission before login.
  await PushService.instance.initEarly();
  // yutahost:// deep links queue onto the same pending target
  // as push taps; HomeShell consumes it after login. Started
  // after push so the link that launched the app wins over a
  // stale initial push message.
  await DeepLinkService.instance.initEarly();
  runApp(BotHostingApp(config: config));
}

class BotHostingApp extends StatelessWidget {
  const BotHostingApp({super.key, required this.config});
  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bot Hosting',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: SplashScreen(config: config),
    );
  }
}

/// YUTA PYTHON HOSTING logo, decoded from the base64 text
/// asset (assets/logo_base64.txt, the same file Gradle turns
/// into the launcher mipmaps). Falls back to the gradient
/// robot tile until the asset loads or if it ever fails.
class AppLogo extends StatefulWidget {
  const AppLogo({super.key, this.size = 84, this.animate = true});
  final double size;
  final bool animate;

  @override
  State<AppLogo> createState() => _AppLogoState();
}

class _AppLogoState extends State<AppLogo> {
  static Uint8List? _cachedBytes;
  static Future<Uint8List?>? _loading;
  Uint8List? _bytes = _cachedBytes;

  static Future<Uint8List?> _loadBytes() async {
    try {
      final text =
          await rootBundle.loadString('assets/logo_base64.txt');
      final bytes =
          base64Decode(text.replaceAll(RegExp(r'\s+'), ''));
      _cachedBytes = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (_bytes == null) {
      _loading ??= _loadBytes();
      _loading!.then((bytes) {
        if (mounted && bytes != null) {
          setState(() => _bytes = bytes);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final radius = BorderRadius.circular(size * 0.24);
    final logo = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: 0.30),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: _bytes != null
            ? Image.memory(
                _bytes!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              )
            : Container(
                decoration: const BoxDecoration(
                  gradient: AppColors.gradient,
                ),
                child: Icon(Icons.smart_toy_outlined,
                    color: Colors.white, size: size * 0.52),
              ),
      ),
    );
    if (!widget.animate) return logo;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: logo,
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.config});
  final AppConfig config;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 1500), () async {
      if (!mounted) return;
      // If a backend + saved token exist, try to restore the session.
      if (widget.config.hasBackend) {
        final api = ApiClient(widget.config);
        await api.loadToken();
        try {
          final user = await api.me();
          if (!mounted) return;
          final session = Session(config: widget.config, user: user)
            ..api = api;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => HomeShell(session: session)),
          );
          return;
        } catch (_) {
          // Fall through to login; never block entry on a failed read.
        }
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => AuthScreen(config: widget.config)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppLogo(),
              const SizedBox(height: 22),
              const FadeSlideIn(
                child: Text('Bot Hosting',
                    style:
                        TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              ),
              const SizedBox(height: 6),
              const FadeSlideIn(
                delayMs: 90,
                child: Text(
                  'Python / Telegram bots, online 24/7',
                  style: TextStyle(color: AppColors.muted),
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: 150,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: const LinearProgressIndicator(
                    minHeight: 5,
                    color: AppColors.blue,
                    backgroundColor: AppColors.cardBorder,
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

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.config});
  final AppConfig config;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late AppConfig _config = widget.config;
  bool _isLogin = true;
  bool _busy = false;
  bool _showPassword = false;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _referral = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _referral.dispose();
    _password.dispose();
    super.dispose();
  }

  void _enter(Session session) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => HomeShell(session: session)),
    );
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (!_isLogin && _name.text.trim().isEmpty) {
      showMessage(context, 'Enter your name.', type: ToastType.error);
      return;
    }
    if (!email.contains('@') || password.length < 6) {
      showMessage(
          context, 'Enter a valid email and a password of 6+ characters.',
          type: ToastType.error);
      return;
    }
    if (!_config.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    setState(() => _busy = true);
    try {
      final api = ApiClient(_config);
      final user = _isLogin
          ? await api.login(email, password)
          : await api.register(_name.text.trim(), email, password,
              referralCode: _referral.text.trim());
      if (!mounted) return;
      final session = Session(config: _config, user: user)..api = api;
      if (!_isLogin && user.emailRequired) {
        // Register already sent a code. Verify now, or skip and
        // land on home with the banner (buy/create restricted
        // until verified, existing servers keep working).
        await openVerifyEmail(
          context,
          session: session,
          allowSkip: true,
          codeAlreadySent: true,
        );
        if (!mounted) return;
      }
      _enter(session);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Login failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 34, 22, 28),
            children: [
              const Center(child: AppLogo(size: 76)),
              const SizedBox(height: 18),
              const Center(
                child: Text('Bot Hosting',
                    style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text)),
              ),
              const SizedBox(height: 5),
              const Center(
                child: Text(
                  'Host your Python / Telegram bot 24/7',
                  style: TextStyle(color: AppColors.muted),
                ),
              ),
              const SizedBox(height: 28),
              GlassCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppColors.bg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: _authTab('Login', _isLogin)),
                          Expanded(child: _authTab('Register', !_isLogin)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (!_isLogin) ...[
                      TextField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 13),
                    ],
                    if (!_isLogin) ...[
                      TextField(
                        controller: _referral,
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Referral code (optional)',
                          prefixIcon: Icon(Icons.card_giftcard_outlined),
                        ),
                      ),
                      const SizedBox(height: 13),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        hintText: 'you@example.com',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                    ),
                    const SizedBox(height: 13),
                    TextField(
                      controller: _password,
                      obscureText: !_showPassword,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    GradientButton(
                      label: _isLogin ? 'Login' : 'Create Account',
                      icon: _isLogin
                          ? Icons.login_outlined
                          : Icons.person_add_outlined,
                      loading: _busy,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _authTab(String label, bool selected) {
    return GestureDetector(
      onTap: () => setState(() => _isLogin = label == 'Login'),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          gradient: selected ? AppColors.gradient : null,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.muted,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.session});
  final Session session;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with WidgetsBindingObserver {
  int _tab = 0;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  bool _handlingTarget = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Realtime notification events drive the Home bell badge.
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((event) {
      NotificationCenter.applyRealtimeEvent(event);
    });
    // A push tap may have queued a deep link before login; run
    // it now that home is ready, and keep listening for later
    // background taps while logged in.
    PushService.instance.pendingTarget.addListener(_onPendingTarget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Silent update check on launch; dialog only if a newer
      // version is published (force update blocks until installed).
      checkAppUpdate(context, widget.session);
      // Badge + push registration after login / session restore
      // (permission is requested here, never before login).
      NotificationCenter.refresh(widget.session.api);
      PushService.instance.onLoggedIn(widget.session.api);
      _onPendingTarget();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _eventsSub?.cancel();
    PushService.instance.pendingTarget.removeListener(_onPendingTarget);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Reconcile the badge whenever the app comes back to front;
    // pushes may have arrived while it was backgrounded.
    if (state == AppLifecycleState.resumed) {
      NotificationCenter.refresh(widget.session.api);
    }
  }

  void _onPendingTarget() {
    final target = PushService.instance.pendingTarget.value;
    if (target == null || _handlingTarget || !mounted) return;
    _handlingTarget = true;
    PushService.instance.pendingTarget.value = null;
    // Mark the in-app copy read when the payload identified it.
    final notificationId = target.notificationId;
    if (notificationId != null) {
      widget.session.api
          .markNotificationRead(notificationId)
          .then((_) => NotificationCenter.refresh(widget.session.api))
          .catchError((Object _) {});
    }
    if (target.isRootTarget) {
      // Reveal the shell: close any pushed screen (settings,
      // notifications, detail) sitting above it, so a tab
      // switch is visible and notifications opens fresh
      // instead of stacking a second copy.
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    openNotificationTarget(
      context,
      session: widget.session,
      goTo: _goTo,
      screen: target.screen,
      botId: target.botId,
      ticketId: target.ticketId,
    ).whenComplete(() {
      _handlingTarget = false;
      // A second tap may have queued while this one was opening.
      _onPendingTarget();
    });
  }

  void _goTo(int tab) => setState(() => _tab = tab);

  Future<void> _logout() async {
    widget.session.realtime.stop();
    // Unregister this device first, while the auth token is
    // still valid, so the next account gets no old pushes.
    await PushService.instance.onLogout(widget.session.api);
    NotificationCenter.setUnread(0);
    await widget.session.api.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
          builder: (_) => AuthScreen(config: widget.session.config)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final pages = <Widget>[
      DashboardPremiumScreen(session: session, goTo: _goTo),
      BotsPremiumScreen(session: session, goTo: _goTo),
      WebsitesScreen(session: session, goTo: _goTo),
      PlansPremiumScreen(session: session),
      WalletPremiumScreen(session: session),
      DeveloperPremiumScreen(session: session),
    ];

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        title: Row(
          children: [
            const AppLogo(size: 34, animate: false),
            const SizedBox(width: 10),
            const Text('YutaHost'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => SettingsPremiumScreen(session: session)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout_outlined),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: PageBackground(
        child: IndexedStack(index: _tab, children: pages),
      ),
      // Floating glass pill nav (mockup): gradient bubble slides
      // behind the selected tab. Tab order is fixed everywhere:
      // 0 Home, 1 Bots, 2 Websites, 3 Plans, 4 Wallet, 5 Developer.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: FloatingPillNav(
            index: _tab,
            onTap: _goTo,
            items: const [
              NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
              NavItem(
                  Icons.smart_toy_outlined, Icons.smart_toy_rounded, 'Bots'),
              NavItem(
                  Icons.language_outlined, Icons.language_rounded, 'Websites'),
              NavItem(Icons.workspace_premium_outlined,
                  Icons.workspace_premium_rounded, 'Plans'),
              NavItem(Icons.account_balance_wallet_outlined,
                  Icons.account_balance_wallet_rounded, 'Wallet'),
              NavItem(Icons.code_outlined, Icons.code_rounded, 'Developer'),
            ],
          ),
        ),
      ),
    );
  }
}
