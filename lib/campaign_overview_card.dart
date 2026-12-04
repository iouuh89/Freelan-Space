import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'user_localization.dart';
import 'user_tokens.dart';

class CampaignOverviewCard extends StatelessWidget {
  const CampaignOverviewCard({
    super.key,
    required this.title,
    required this.icon,
    required this.status,
    required this.statusKey,
    required this.progressLabel,
    required this.link,
    required this.countedLabel,
    required this.progress,
    this.orderId,
    required this.details,
    required this.actions,
  });

  final String title, status, statusKey, link, countedLabel;
  final IconData icon;
  final String progressLabel;
  final String? orderId;
  final double progress;
  final List<Widget> details, actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusIcon = switch (statusKey) {
      'completed' => Icons.check_circle_outline,
      'cancelled' => Icons.cancel_outlined,
      'paused' => Icons.pause_circle_outline,
      _ => Icons.bolt_outlined,
    };
    final statusColor = switch (statusKey) {
      'completed' => const Color(0xffb8f5dd),
      'cancelled' => const Color(0xffffd8e2),
      'paused' => const Color(0xffffe1ac),
      _ => const Color(0xffe0d4ff),
    };
    final order = orderId;
    final purple = theme.colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: userLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xff291a56), Color(0xff5732a1)],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 14,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: Colors.white, size: 22),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(statusIcon, size: 16, color: statusColor),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              status,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: statusColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: userCanvas,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (order != null)
                          Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  'Order ID: $order',
                                  textDirection: TextDirection.ltr,
                                  style: theme.textTheme.labelLarge,
                                ),
                              ),
                              IconButton(
                                tooltip: userText(
                                  context,
                                  'Copy order ID',
                                  'Order ID കോപ്പി ചെയ്യുക',
                                ),
                                icon: Icon(
                                  Icons.copy_rounded,
                                  size: 18,
                                  color: purple,
                                ),
                                onPressed: () async {
                                  var copied = false;
                                  try {
                                    await Clipboard.setData(
                                      ClipboardData(text: order),
                                    );
                                    copied = true;
                                  } on PlatformException {
                                    // Manual selection remains available.
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          copied
                                              ? userText(
                                                  context,
                                                  'Order ID copied',
                                                  'Order ID കോപ്പി ചെയ്തു',
                                                )
                                              : userText(
                                                  context,
                                                  'Could not copy the order ID',
                                                  'Order ID കോപ്പി ചെയ്യാനായില്ല',
                                                ),
                                        ),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.link_rounded, size: 18, color: purple),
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
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(progressLabel, style: theme.textTheme.labelLarge),
                    Text(
                      '${(progress * 100).round()}%',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: purple,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(10),
                  backgroundColor: const Color(0xffeee8f8),
                  semanticsLabel: countedLabel,
                ),
                const SizedBox(height: 6),
                Text(
                  countedLabel,
                  style: theme.textTheme.bodySmall?.copyWith(color: userMuted),
                ),
                ...details,
                Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CampaignMetricGrid extends StatelessWidget {
  const CampaignMetricGrid({super.key, required this.metrics});
  final List<({IconData icon, Color color, String label, String value})>
  metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      const gap = 6.0;
      final columns = ((constraints.maxWidth + gap) / (108 * scale + gap))
          .floor()
          .clamp(1, metrics.length);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      final theme = Theme.of(context);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final metric in metrics)
            SizedBox(
              width: width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: metric.color.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        children: [
                          Icon(metric.icon, color: metric.color, size: 16),
                          Text(
                            metric.value,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: metric.color,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        metric.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: userInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
