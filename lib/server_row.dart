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

  static const _orange = Color(0xFFEA580C);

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
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          decoration: BoxDecoration(
            color: _adminSuspended
                ? const Color(0xFFFEF2F2)
                : _expiredSuspended
                    ? const Color(0xFFFFF7ED)
                    : selected
                        ? AppColors.blue.withValues(alpha: 0.05)
                        : AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _adminSuspended
                  ? const Color(0xFFFECACA)
                  : _expiredSuspended
                      ? const Color(0xFFFED7AA)
                      : selected
                          ? AppColors.blue
                          : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0B1220).withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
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
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (_adminSuspended ||
                                  _expiredSuspended ||
                                  _crashed
                              ? color
                              : AppColors.blue)
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _adminSuspended
                          ? Icons.lock_outline_rounded
                          : _expiredSuspended
                              ? Icons.timer_off_outlined
                              : _crashed
                                  ? Icons.error_outline_rounded
                                  : Icons.terminal_outlined,
                      color: _adminSuspended ||
                              _expiredSuspended ||
                              _crashed
                          ? color
                          : AppColors.blue,
                      size: 22,
                    ),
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
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: ramFrac,
                    minHeight: 5,
                    backgroundColor: const Color(0xFFEEF0F3),
                    color: AppColors.blue,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusPill(Color color) {
    final status = bot.status;
    final label = _expiredSuspended
        ? 'Expired'
        : status.isEmpty
            ? 'Unknown'
            : status[0].toUpperCase() + status.substring(1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
