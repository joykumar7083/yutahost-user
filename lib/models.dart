class BotInfo {
  const BotInfo({
    required this.id,
    required this.name,
    required this.status,
    this.planName = 'Starter',
    this.ramMb = 256,
    this.cpuPercent = 0,
    this.ramUsedMb = 0,
    this.uptime = '-',
    this.expiresAt = '-',
    this.isDemo = false,
    this.planId = 'starter',
    this.restartSchedule,
    this.autoRestart = true,
    this.startupFile = 'main.py',
    this.suspendReason,
    this.deleteAt,
    this.kind = 'bot',
    this.subdomain,
    this.url,
    this.docroot,
    this.dbName,
    this.dbUser,
    this.dbConfigured = false,
    this.webPortEnabled = false,
    this.webPort,
    this.containerPort = 5000,
    this.webUrl,
    this.webDomainPending = false,
    this.category = 'bot',
    this.egg = 'python_bot',
  });

  final String id;
  final String name;

  /// running | stopped | crashed | suspended | pending
  final String status;
  final String planName;
  final int ramMb;
  final double cpuPercent;
  final int ramUsedMb;
  final String uptime;
  final String expiresAt;
  final bool isDemo;
  final String planId;
  final String? restartSchedule;
  final bool autoRestart;
  final String startupFile;

  /// 'admin' | 'expired' | null. Admin-suspended servers cannot be
  /// renewed; expired-suspended servers can be renewed inside the
  /// 2-day grace window, after which the worker deletes them.
  final String? suspendReason;

  /// When an expired-suspended server will be deleted
  /// (expiry + 2 days), backend timestamp string.
  final String? deleteAt;

  /// 'bot' | 'website'. Websites reuse this model so plan,
  /// expiry, suspend and renew UI stay identical.
  final String kind;
  final String? subdomain;
  final String? url;
  final String? docroot;
  final String? dbName;
  final String? dbUser;
  final bool dbConfigured;

  /// Flask/FastAPI web port (bots only). [webPort] is the allocated
  /// host port, [containerPort] the port the app listens on inside
  /// the container (default 5000), [webUrl] the public URL when the
  /// domain/proxy is live. [webDomainPending] means the port is on
  /// but the public domain is not set up yet — show no fake URL.
  /// All default safely when an older backend sends none of them.
  final bool webPortEnabled;
  final int? webPort;
  final int containerPort;
  final String? webUrl;
  final bool webDomainPending;

  /// Hosting category: 'bot' | 'flask_api' | 'website'. Websites
  /// also carry kind == 'website'; older backends send neither
  /// category nor egg, so both default to a plain Python bot.
  final String category;

  /// Runtime egg: 'python_bot' | 'flask' | 'fastapi'.
  final String egg;

  bool get isWebsite => kind == 'website' || category == 'website';

  /// Flask/FastAPI egg counts too, so an older/partial payload
  /// that sends the egg but no category never hides the
  /// allocated port / URL.
  bool get isFlaskApi =>
      category == 'flask_api' || egg == 'flask' || egg == 'fastapi';

  /// "Bot Hosting" / "Flask API Hosting" / "Website".
  String get categoryLabel {
    if (isFlaskApi) return 'Flask API Hosting';
    switch (category) {
      case 'website':
        return 'Website';
      default:
        return 'Bot Hosting';
    }
  }

  /// "Python Bot" / "Flask" / "FastAPI" ("PHP / Laravel" for sites).
  String get eggLabel {
    if (isWebsite) return 'PHP / Laravel';
    switch (egg) {
      case 'flask':
        return 'Flask';
      case 'fastapi':
        return 'FastAPI';
      default:
        return 'Python Bot';
    }
  }

  bool get isRunning => status == 'running';
  bool get isSuspended => status.toLowerCase().contains('suspend');
  bool get isCrashed => status.toLowerCase() == 'crashed';

  /// Suspended by admin/billing: renew is blocked, contact support.
  /// A missing reason is treated as admin (safe default: no renew
  /// button for a suspension we do not understand).
  bool get isAdminSuspended =>
      isSuspended && suspendReason?.toLowerCase() != 'expired';

  /// Auto-suspended because the plan expired: renew is allowed
  /// until [deleteAt], then the server is deleted.
  bool get isExpiredSuspended =>
      isSuspended && suspendReason?.toLowerCase() == 'expired';

  /// Backend sends UTC timestamps like "2027-01-24 11:43:34"
  /// (no timezone marker), so naive values are treated as UTC.
  static DateTime? parseBackendUtc(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty || raw == '-' || raw.toLowerCase() == 'demo') {
      return null;
    }
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return null;
    if (parsed.isUtc) return parsed;
    return DateTime.utc(parsed.year, parsed.month, parsed.day,
        parsed.hour, parsed.minute, parsed.second);
  }

  /// Parsed expiry.
  DateTime? get expiresDate => parseBackendUtc(expiresAt);

  /// Parsed deletion time for an expired-suspended server.
  DateTime? get deleteDate => parseBackendUtc(deleteAt);

  /// Time left before deletion, e.g. "1d 5h" / "5h 12m" / "12m".
  /// Empty when there is no deletion time.
  String get deletionTimeLeft {
    final date = deleteDate;
    if (date == null) return '';
    final diff = date.difference(DateTime.now().toUtc());
    if (diff.inSeconds <= 0) return 'under a minute';
    if (diff.inDays >= 1) return '${diff.inDays}d ${diff.inHours % 24}h';
    if (diff.inHours >= 1) return '${diff.inHours}h ${diff.inMinutes % 60}m';
    if (diff.inMinutes >= 1) return '${diff.inMinutes}m';
    return 'under a minute';
  }

  /// "Deletes in 1d 5h" / "Deletes in 5h 12m" for list rows.
  String get deletionCountdown {
    final left = deletionTimeLeft;
    return left.isEmpty ? '' : 'Deletes in $left';
  }

  /// Nice countdown: "Expires in 29 days" / "Expires in 5h 12m" /
  /// "Expired". Falls back to the raw value when unparseable.
  String get expiryCountdown {
    final date = expiresDate;
    if (date == null) return expiresAt;
    final diff = date.difference(DateTime.now().toUtc());
    if (diff.inSeconds <= 0) return 'Expired';
    if (diff.inDays >= 2) return 'Expires in ${diff.inDays} days';
    if (diff.inDays == 1) return 'Expires in 1 day';
    if (diff.inHours >= 1) {
      return 'Expires in ${diff.inHours}h ${diff.inMinutes % 60}m';
    }
    if (diff.inMinutes >= 1) return 'Expires in ${diff.inMinutes}m';
    return 'Expires in under a minute';
  }

  bool get isExpired {
    final date = expiresDate;
    return date != null && !date.isAfter(DateTime.now().toUtc());
  }

  /// Small date label shown under the countdown, e.g. "24 Jan 2027".
  String get expiryDateLabel {
    final date = expiresDate;
    if (date == null) return '';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  static const Object _unset = Object();

  BotInfo copyWith({
    String? status,
    int? ramUsedMb,
    double? cpuPercent,
    String? uptime,
    String? startupFile,
    bool? autoRestart,
    String? expiresAt,
    String? suspendReason,
    String? deleteAt,
    bool? webPortEnabled,
    Object? webPort = _unset,
    int? containerPort,
    Object? webUrl = _unset,
    bool? webDomainPending,
    String? category,
    String? egg,
  }) =>
      BotInfo(
        id: id,
        name: name,
        status: status ?? this.status,
        planName: planName,
        ramMb: ramMb,
        cpuPercent: cpuPercent ?? this.cpuPercent,
        ramUsedMb: ramUsedMb ?? this.ramUsedMb,
        uptime: uptime ?? this.uptime,
        expiresAt: expiresAt ?? this.expiresAt,
        isDemo: isDemo,
        planId: planId,
        restartSchedule: restartSchedule,
        autoRestart: autoRestart ?? this.autoRestart,
        startupFile: startupFile ?? this.startupFile,
        suspendReason: suspendReason ?? this.suspendReason,
        deleteAt: deleteAt ?? this.deleteAt,
        kind: kind,
        subdomain: subdomain,
        url: url,
        docroot: docroot,
        dbName: dbName,
        dbUser: dbUser,
        dbConfigured: dbConfigured,
        webPortEnabled: webPortEnabled ?? this.webPortEnabled,
        webPort:
            identical(webPort, _unset) ? this.webPort : webPort as int?,
        containerPort: containerPort ?? this.containerPort,
        webUrl: identical(webUrl, _unset) ? this.webUrl : webUrl as String?,
        webDomainPending: webDomainPending ?? this.webDomainPending,
        category: category ?? this.category,
        egg: egg ?? this.egg,
      );

  factory BotInfo.fromJson(Map<String, dynamic> j) {
    final kind = '${j['kind'] ?? 'bot'}';
    final rawCategory = (j['category'] as String?)?.trim();
    final rawEgg = (j['egg'] as String?)?.trim();
    final category = (rawCategory == null || rawCategory.isEmpty)
        ? (kind == 'website'
            ? 'website'
            : (rawEgg == 'flask' || rawEgg == 'fastapi')
                ? 'flask_api'
                : 'bot')
        : rawCategory;
    final egg = (rawEgg == null || rawEgg.isEmpty)
        ? (category == 'flask_api' ? 'flask' : 'python_bot')
        : rawEgg;
    return BotInfo(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? 'Unnamed bot'}',
        status: '${j['status'] ?? 'stopped'}',
        planName: '${j['plan_name'] ?? j['plan'] ?? 'Starter'}',
        ramMb: (j['ram_mb'] as num?)?.toInt() ?? 256,
        cpuPercent: (j['cpu_percent'] as num?)?.toDouble() ?? 0,
        ramUsedMb: (j['ram_used_mb'] as num?)?.toInt() ?? 0,
        uptime: '${j['uptime'] ?? '-'}',
        expiresAt: '${j['expires_at'] ?? '-'}',
        planId: '${j['plan_id'] ?? 'starter'}',
        restartSchedule: j['restart_schedule'] as String?,
        autoRestart: j['auto_restart'] != false,
        startupFile: '${j['startup_file'] ?? 'main.py'}',
        suspendReason: j['suspend_reason'] as String?,
        deleteAt: j['delete_at'] as String?,
        kind: kind,
        subdomain: j['subdomain'] as String?,
        url: j['url'] as String?,
        docroot: j['docroot'] as String?,
        dbName: j['db_name'] as String?,
        dbUser: j['db_user'] as String?,
        dbConfigured: j['db_configured'] == true,
        webPortEnabled: j['web_port_enabled'] == true,
        // web_port is the source; allocated_port is an accepted
        // alias so the allocated port shows either way.
        webPort: ((j['web_port'] ?? j['allocated_port']) as num?)
            ?.toInt(),
        containerPort: (j['container_port'] as num?)?.toInt() ?? 5000,
        webUrl: (j['web_url'] as String?)?.trim().isEmpty ?? true
            ? null
            : (j['web_url'] as String).trim(),
        webDomainPending: j['web_domain_pending'] == true,
        category: category,
        egg: egg,
      );
  }

  static const List<BotInfo> demoBots = [
    BotInfo(
      id: 'demo-1',
      name: 'my-telegram-bot',
      status: 'running',
      planName: 'Starter',
      ramMb: 256,
      cpuPercent: 12,
      ramUsedMb: 96,
      uptime: '3d 4h',
      expiresAt: 'Demo',
      isDemo: true,
    ),
    BotInfo(
      id: 'demo-2',
      name: 'music-helper',
      status: 'stopped',
      planName: 'Pro',
      ramMb: 512,
      expiresAt: 'Demo',
      isDemo: true,
    ),
  ];
}

class HostingPlan {
  const HostingPlan({
    required this.id,
    required this.name,
    required this.priceBdt,
    required this.ramMb,
    required this.cpu,
    required this.diskGb,
    required this.features,
    this.popular = false,
  });

  final String id;
  final String name;
  final int priceBdt;
  final int ramMb;
  final String cpu;
  final int diskGb;
  final List<String> features;
  final bool popular;

  /// Display prices only. The backend MUST set the real price from
  /// [id] when creating an order; the app never sends a plan price.
  static const List<HostingPlan> all = [
    HostingPlan(
      id: 'starter',
      name: 'Starter',
      priceBdt: 150,
      ramMb: 256,
      cpu: '0.5 vCPU',
      diskGb: 2,
      features: [
        '1 Python / Telegram bot',
        '256 MB RAM, isolated container',
        'Auto restart on crash',
        'Live logs',
        'Env variables',
      ],
    ),
    HostingPlan(
      id: 'pro',
      name: 'Pro',
      priceBdt: 250,
      ramMb: 512,
      cpu: '1 vCPU',
      diskGb: 5,
      popular: true,
      features: [
        '1 Python / Telegram bot',
        '512 MB RAM, isolated container',
        'Auto restart on crash',
        'Live logs + longer history',
        'Env variables',
        'Priority support',
      ],
    ),
    HostingPlan(
      id: 'plus',
      name: 'Plus',
      priceBdt: 450,
      ramMb: 1024,
      cpu: '2 vCPU',
      diskGb: 10,
      features: [
        '1 Python / Telegram bot',
        '1 GB RAM, isolated container',
        'Auto restart on crash',
        'Live logs + longer history',
        'Env variables',
        'Priority support',
      ],
    ),
  ];
}

class OrderInfo {
  const OrderInfo({
    required this.id,
    required this.status,
    this.paymentUrl,
    this.amountBdt,
  });

  final String id;

  /// pending | paid | failed | cancelled | expired
  final String status;
  final String? paymentUrl;
  final num? amountBdt;

  bool get isPaid => status == 'paid';
  bool get isFinal =>
      status == 'paid' ||
      status == 'failed' ||
      status == 'cancelled' ||
      status == 'expired';

  factory OrderInfo.fromJson(Map<String, dynamic> j) => OrderInfo(
        id: '${j['order_id'] ?? j['id'] ?? ''}',
        status: '${j['status'] ?? 'pending'}',
        paymentUrl: (j['payment_url'] ?? j['checkout_url']) as String?,
        amountBdt: j['amount'] as num?,
      );
}

class UserInfo {
  const UserInfo({
    required this.name,
    required this.email,
    this.balanceBdt = 0,
    this.planName = 'No plan',
    this.isDemo = false,
    this.planId,
    this.planExpiresAt,
    this.autoRenew = false,
    this.trialUsed = false,
    this.referralCode,
    this.pendingPlanId,
    this.telegramLinked = false,
    this.emailVerified = false,
    this.emailNotifications = true,
    this.emailConfigured = false,
    this.emailRequired = false,
  });

  final String name;
  final String email;
  final num balanceBdt;
  final String planName;
  final bool isDemo;
  final String? planId;
  final String? planExpiresAt;
  final bool autoRenew;
  final bool trialUsed;
  final String? referralCode;
  final String? pendingPlanId;
  final bool telegramLinked;

  /// Email verification state from the backend. [emailConfigured]
  /// is false when the server has no mail setup: then there is no
  /// banner and no restriction. [emailRequired] is true only when
  /// verification is configured AND this account is unverified;
  /// buying/creating is restricted until verified, existing
  /// servers keep working.
  final bool emailVerified;
  final bool emailNotifications;
  final bool emailConfigured;
  final bool emailRequired;

  /// Parsed plan expiry (naive backend timestamps are UTC, same
  /// convention as [BotInfo.expiresDate]).
  DateTime? get planExpiryDate {
    final raw = (planExpiresAt ?? '').trim();
    if (raw.isEmpty || raw == '-') return null;
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return null;
    if (parsed.isUtc) return parsed;
    return DateTime.utc(parsed.year, parsed.month, parsed.day,
        parsed.hour, parsed.minute, parsed.second);
  }

  /// True when the account has a plan that has not expired yet.
  /// Used by Create Server: a new empty server runs on this plan.
  bool get hasActivePlan {
    final id = (planId ?? '').trim().toLowerCase();
    if (id.isEmpty || id == 'none') return false;
    final expiry = planExpiryDate;
    return expiry == null || expiry.isAfter(DateTime.now().toUtc());
  }

  UserInfo copyWith({
    num? balanceBdt,
    String? planName,
    String? email,
    bool? emailVerified,
    bool? emailNotifications,
    bool? emailConfigured,
    bool? emailRequired,
  }) =>
      UserInfo(
        name: name,
        email: email ?? this.email,
        balanceBdt: balanceBdt ?? this.balanceBdt,
        planName: planName ?? this.planName,
        isDemo: isDemo,
        planId: planId,
        planExpiresAt: planExpiresAt,
        autoRenew: autoRenew,
        trialUsed: trialUsed,
        referralCode: referralCode,
        pendingPlanId: pendingPlanId,
        telegramLinked: telegramLinked,
        emailVerified: emailVerified ?? this.emailVerified,
        emailNotifications: emailNotifications ?? this.emailNotifications,
        emailConfigured: emailConfigured ?? this.emailConfigured,
        emailRequired: emailRequired ?? this.emailRequired,
      );

  factory UserInfo.fromJson(Map<String, dynamic> j) {
    final verified = j['email_verified'] == true;
    final configured = j['email_configured'] == true;
    return UserInfo(
        name: '${j['name'] ?? 'User'}',
        email: '${j['email'] ?? ''}',
        balanceBdt: (j['balance'] as num?) ?? 0,
        planName: '${j['plan_name'] ?? j['plan'] ?? 'No plan'}',
        planId: j['plan_id'] as String?,
        planExpiresAt: j['plan_expires_at'] as String?,
        autoRenew: j['auto_renew'] == true,
        trialUsed: j['trial_used'] == true,
        referralCode: j['referral_code'] as String?,
        pendingPlanId: j['pending_plan_id'] as String?,
        telegramLinked: j['telegram_linked'] == true,
        emailVerified: verified,
        emailNotifications: j['email_notifications'] != false,
        emailConfigured: configured,
        // Older backends send none of the email fields: then
        // configured is false and nothing is required (no fake
        // restriction). If only email_required is missing, derive
        // it from configured + unverified.
        emailRequired: j['email_required'] is bool
            ? j['email_required'] as bool
            : (configured && !verified),
      );
  }

  static const UserInfo demo = UserInfo(
    name: 'Demo User',
    email: 'demo@example.com',
    balanceBdt: 0,
    planName: 'Demo',
    isDemo: true,
    emailVerified: true,
  );
}

/// One in-app notification from GET /api/notifications.
/// [data] carries the tap target:
/// {screen: bot|wallet|ticket|home|plans, bot_id?, ticket_id?}.
/// Every field defaults safely so an older/partial backend payload
/// can never crash the notifications screen.
class AppNotification {
  const AppNotification({
    required this.id,
    this.type = 'info',
    this.title = '',
    this.body = '',
    this.data = const {},
    this.read = false,
    this.createdAt = '',
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool read;

  /// Backend timestamp string (naive values are UTC, same
  /// convention as [BotInfo.parseBackendUtc]).
  final String createdAt;

  String get screen => '${data['screen'] ?? 'home'}';

  String? get botId {
    final v = data['bot_id'];
    if (v == null || '$v'.trim().isEmpty) return null;
    return '$v';
  }

  String? get ticketId {
    final v = data['ticket_id'];
    if (v == null || '$v'.trim().isEmpty) return null;
    return '$v';
  }

  DateTime? get createdDate => BotInfo.parseBackendUtc(createdAt);

  /// "just now" / "5m ago" / "3h ago" / "2d ago" / "12 Jan 2027".
  String get timeAgo {
    final date = createdDate;
    if (date == null) return '';
    final diff = DateTime.now().toUtc().difference(date);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) {
      return diff.inDays == 1 ? '1d ago' : '${diff.inDays}d ago';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final local = date.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  AppNotification copyWith({bool? read}) => AppNotification(
        id: id,
        type: type,
        title: title,
        body: body,
        data: data,
        read: read ?? this.read,
        createdAt: createdAt,
      );

  factory AppNotification.fromJson(Map<String, dynamic> j) {
    final rawData = j['data'];
    return AppNotification(
      id: '${j['id'] ?? ''}',
      type: '${j['type'] ?? 'info'}',
      title: '${j['title'] ?? ''}',
      body: '${j['body'] ?? ''}',
      data: rawData is Map<String, dynamic>
          ? rawData
          : rawData is Map
              ? rawData.map((k, v) => MapEntry('$k', v))
              : const {},
      read: j['read'] == true,
      createdAt: '${j['created_at'] ?? ''}',
    );
  }
}
