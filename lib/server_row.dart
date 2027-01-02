import 'package:flutter/material.dart';

import 'models.dart';
import 'screens.dart';
import 'theme.dart';

/// Pterodactyl-panel style server row: one separated card per server
/// with a terminal icon tile, name, plan, expiry countdown, status
/// pill, CPU/RAM usage with a RAM bar, and a chevron. Used by the
/// dashboard "Your servers" list and the Bots tab so both look the
/// same. Suspended servers are red-tinted.
class ServerRow extends StatelessWidget {
  const ServerRow({
    super.key,
    required this.bot,
    required this.onTap,
    this.onLongPress,
    this.selectMode = false,
    this.selected = false,
  });

  final BotInfo bot;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectMode;
  final bool selected;

  bool get _suspended => bot.isSuspended;
  bool get _adminSuspended => bot.isAdminSuspended;
  bool get _expiredSuspended => bot.isExpiredSuspended;
  bool get _crashed => bot.isCrashed;

  static const _orange = Color(0xFFC77400);

  @override
  Widget build(BuildContext context) {
    final suspended = _suspended;
    final color = _adminSuspended
        ? AppColors.red
        : _expiredSuspended
            ? _orange
            : statusColor(bot.status);
    final ramFrac = bot.ramMb == 0
        ? 0.0
        : (bot.ramUsedMb / bot.ramMb).clamp(0.0, 1.0).toDouble();
    final countdownColor = _adminSuspended || bot.isExpired
        ? AppColors.red
        : (_expiredSuspended || _crashed)
            ? _orange
            : AppColors.muted;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
          decoration: BoxDecoration(
            color: _adminSuspended
                ? const Color(0xFFFFEEF0)
                : _expiredSuspended
                    ? const Color(0xFFFFF3E0)
                    : selected
                        ? AppColors.blue.withValues(alpha: 0.05)
                        : AppColors.card,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _adminSuspended
                  ? const Color(0xFFFFD3DB)
                  : _expiredSuspended
                      ? const Color(0xFFFFE0B8)
                      : selected
                          ? AppColors.blue
                          : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
            boxShadow: AppColors.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selectMode) ...[
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? AppColors.blue : AppColors.card,
                        border: Border.all(
                          color: selected
                              ? AppColors.blue
                              : AppColors.cardBorder,
                          width: 1.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 14)
                          : null,
                    ),
                    const SizedBox(width: 12),
                  ],
                  if (_adminSuspended || _expiredSuspended || _crashed)
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        _adminSuspended
                            ? Icons.lock_outline_rounded
                            : _expiredSuspended
                                ? Icons.timer_off_outlined
                                : Icons.error_outline_rounded,
                        color: color,
                        size: 22,
                      ),
                    )
                  else
                    IconTile(
                      icon: bot.isWebsite
                          ? Icons.language_outlined
                          : bot.isFlaskApi
                              ? Icons.api_outlined
                              : Icons.smart_toy_outlined,
                      gradient: bot.isWebsite
                          ? const LinearGradient(
                              colors: [Color(0xFF2FD08C), Color(0xFF7BE3B0)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : AppColors.gradient,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bot.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _adminSuspended
                              ? '${bot.planName} · Suspended — tap to inspect'
                              : _expiredSuspended
                                  ? '${bot.planName} · Expired · '
                                      '${bot.deletionCountdown} — renew to keep'
                                  : _crashed
                                      ? '${bot.planName} · Crashed · '
                                          '${bot.expiryCountdown}'
                                      : '${bot.planName} · ${bot.expiryCountdown}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: countdownColor,
                            fontSize: 12,
                            fontWeight: (_expiredSuspended ||
                                    _crashed ||
                                    (bot.isExpired && !suspended))
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _categoryLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11.5,
                          ),
                        ),
                        if (bot.isFlaskApi) ...[
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.router_outlined,
                                size: 14,
                                color: bot.webPort == null
                                    ? AppColors.amber
                                    : AppColors.blue,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  _flaskLine,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: bot.webPort == null
                                        ? AppColors.amber
                                        : AppColors.blue,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _statusPill(color),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right_rounded,
                      color: AppColors.muted, size: 20),
                ],
              ),
              if (!suspended) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.speed_outlined,
                        size: 14, color: AppColors.muted),
                    const SizedBox(width: 5),
                    Text(
                      'CPU ${bot.cpuPercent.toStringAsFixed(1)}%',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 11.5),
                    ),
                    const SizedBox(width: 14),
                    const Icon(Icons.memory_outlined,
                        size: 14, color: AppColors.muted),
                    const SizedBox(width: 5),
                    Text(
                      'RAM ${bot.ramUsedMb} / ${bot.ramMb} MB',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 11.5),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                SoftBar(fraction: ramFrac),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Category/egg subtitle. The allocated port gets its own
  /// prominent line below (see [_flaskLine]), never the
  /// container port.
  String get _categoryLine => '${bot.categoryLabel} · ${bot.eggLabel}';

  /// Allocated port + public URL for Flask API servers, or an
  /// honest pending / not-allocated state. Shown regardless of
  /// the web-port toggle or domain-pending flag, so an
  /// allocated port is never hidden.
  String get _flaskLine {
    final url = (bot.webUrl ?? '').trim();
    if (bot.webPort != null) {
      return url.isNotEmpty
          ? 'Port ${bot.webPort} · $url'
          : 'Port ${bot.webPort} · Domain setup pending';
    }
    if (url.isNotEmpty) return url;
    return 'Port not allocated yet — open server to enable';
  }

  Widget _statusPill(Color color) {
    final status = bot.status;
    final label = _expiredSuspended
        ? 'Expired'
        : status.isEmpty
            ? 'Unknown'
            : status[0].toUpperCase() + status.substring(1);
    return StatusPill(label: label, color: color);
  }
}
