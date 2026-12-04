import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'design.dart';
import 'user_tokens.dart';
import 'user_localization.dart';

class EarnCategoryTile extends StatelessWidget {
  const EarnCategoryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: userLine),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: accent, size: 23),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: growthInk,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: userMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: const Color(0xff8a779d),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Presentation for the Earn page; task availability remains server-derived.
class EarnHero extends StatelessWidget {
  const EarnHero({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });
  final String title, subtitle, actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => GrowthHero(
    title: title,
    subtitle: subtitle,
    icon: Icons.explore_outlined,
    action: FilledButton.icon(
      onPressed: onAction,
      icon: const Icon(Icons.grid_view_rounded, size: 18),
      label: Text(actionLabel),
    ),
  );
}

class EarnSectionHeader extends StatelessWidget {
  const EarnSectionHeader({super.key, required this.title, this.count});
  final String title;
  final int? count;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            color: growthInk,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (count != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xffede5fa),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            '$count',
            style: const TextStyle(
              color: growthPurple,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
    ],
  );
}

/// Visual shell for a task. Actions and status are supplied by the existing flow.
class EarnTaskCard extends StatelessWidget {
  const EarnTaskCard({
    super.key,
    required this.icon,
    required this.title,
    required this.reward,
    required this.link,
    required this.saveTooltip,
    required this.saved,
    required this.onSave,
    required this.actions,
    this.extras,
    this.avatar,
    this.status,
    this.statusTone,
    this.disabledMessage,
  });

  final IconData icon;
  final String title, reward, link, saveTooltip;
  final bool saved;
  final VoidCallback? onSave;
  final Widget actions;
  final Widget? extras, avatar, status;
  final Color? statusTone;
  final String? disabledMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = statusTone ?? growthPurple;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: Colors.white,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: userLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [Color(0xff291a56), Color(0xff5732a1)],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  avatar ?? TaskCampaignAvatar(icon: icon),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xffffe8ac),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Text(
                              reward,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: const Color(0xff61400c),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: saveTooltip,
                    onPressed: onSave,
                    selectedIcon: const Icon(Icons.bookmark_rounded),
                    isSelected: saved,
                    icon: const Icon(Icons.bookmark_border_rounded),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: .15),
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white54,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: userCanvas,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.link_rounded,
                        color: growthPurple,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          link,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: userMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (status != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tone == userTeal
                              ? Icons.check_circle_outline
                              : Icons.info_outline,
                          color: tone,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: DefaultTextStyle.merge(
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: tone,
                              fontWeight: FontWeight.w700,
                            ),
                            child: status!,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (disabledMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    disabledMessage!,
                    style: const TextStyle(color: Color(0xff755315)),
                  ),
                ],
                if (extras != null) ...[const SizedBox(height: 10), extras!],
                const SizedBox(height: 10),
                const Divider(height: 1, color: userLine),
                const SizedBox(height: 8),
                actions,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The task icon remains visible while a photo is unavailable.
class TaskCampaignAvatar extends StatefulWidget {
  const TaskCampaignAvatar({super.key, required this.icon, this.load});
  final IconData icon;
  final Future<Uint8List?> Function()? load;

  @override
  State<TaskCampaignAvatar> createState() => _TaskCampaignAvatarState();
}

class _TaskCampaignAvatarState extends State<TaskCampaignAvatar> {
  late final future = widget.load?.call();

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Colors.white.withValues(alpha: .15),
      child: Icon(widget.icon, color: Colors.white, size: 24),
    );
    return SizedBox.square(
      dimension: 50,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: FutureBuilder<Uint8List?>(
          future: future,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            return bytes == null
                ? fallback
                : Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 160,
                    semanticLabel: userText(
                      context,
                      'Campaign owner profile photo',
                      'Campaign ഉടമയുടെ പ്രൊഫൈൽ ഫോട്ടോ',
                    ),
                    errorBuilder: (_, _, _) => fallback,
                  );
          },
        ),
      ),
    );
  }
}
