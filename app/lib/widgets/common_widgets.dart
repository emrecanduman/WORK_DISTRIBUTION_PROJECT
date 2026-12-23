import 'package:flutter/material.dart';

import 'package:gorev_akis/core/theme.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.size = 32,
  });

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final code = initialsFor(name);
    final bg = avatarColorFor(name);
    return Semantics(
      label: name,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
        ),
        child: Text(
          code,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.36,
          ),
        ),
      ),
    );
  }
}

class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.isMember});

  final bool isMember;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isMember ? GorevColors.limeAccent : GorevColors.viewerBannerBg,
        borderRadius: BorderRadius.circular(20),
        border: isMember ? null : Border.all(color: GorevColors.border),
      ),
      child: Text(
        isMember ? 'Üyesin' : 'İzleyicisin',
        style: const TextStyle(
          color: GorevColors.forestDark,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class OverdueBadge extends StatelessWidget {
  const OverdueBadge({super.key, required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: GorevColors.dangerBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        days == 0 ? '! 1 günden az gecikti' : '! $days gün gecikti',
        style: const TextStyle(
          color: GorevColors.dangerText,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.message,
    this.isError = false,
    this.icon,
  });

  final String message;
  final bool isError;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isError ? GorevColors.dangerBg : GorevColors.viewerBannerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isError ? GorevColors.dangerText.withValues(alpha: 0.35) : GorevColors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ?? (isError ? Icons.error_outline : Icons.visibility_outlined),
            size: 18,
            color: isError ? GorevColors.dangerText : GorevColors.forestDark,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: isError ? GorevColors.dangerText : GorevColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FloatingBottomNav extends StatelessWidget {
  const FloatingBottomNav({
    super.key,
    required this.currentIndex,
    required this.unreadCount,
    required this.onTabSelected,
    this.showAddButton = false,
    this.onAddPressed,
  });

  final int currentIndex;
  final int unreadCount;
  final ValueChanged<int> onTabSelected;
  final bool showAddButton;
  final VoidCallback? onAddPressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: GorevColors.forestDark,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavPillItem(
                      icon: Icons.grid_view_rounded,
                      label: 'Projeler',
                      selected: currentIndex == 0,
                      onTap: () => onTabSelected(0),
                    ),
                    _NavPillItem(
                      icon: Icons.notifications_none_rounded,
                      label: 'Bildirimler',
                      selected: currentIndex == 1,
                      badgeCount: unreadCount,
                      onTap: () => onTabSelected(1),
                    ),
                    _NavPillItem(
                      icon: Icons.group_outlined,
                      label: 'Ekip',
                      selected: currentIndex == 2,
                      onTap: () => onTabSelected(2),
                    ),
                  ],
                ),
              ),
            ),
            if (showAddButton && onAddPressed != null) ...[
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Yeni iş ekle',
                child: SizedBox(
                  width: 54,
                  height: 54,
                  child: Material(
                    color: GorevColors.limeAccent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onAddPressed,
                      child: const Icon(
                        Icons.add,
                        color: GorevColors.forestDark,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final color = selected ? GorevColors.limeAccent : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: color, size: 22),
                  if (badgeCount > 0)
                    Positioned(
                      right: -8,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD9381E),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badgeCount > 9 ? '9+' : '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
