import 'package:flutter/material.dart';

const authInk = Color(0xff211449);
const authMuted = Color(0xff716789);
const authPurple = Color(0xff5424d7);
const authBorder = Color(0xffe7e1f2);

/// Shared presentation for the administrator's authentication dialogs.
class AdminAuthDialog extends StatelessWidget {
  const AdminAuthDialog({
    super.key,
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.content,
    required this.actions,
    this.step,
  });

  final IconData icon;
  final String eyebrow, title, description;
  final Widget content;
  final List<Widget> actions;
  final int? step;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xffeee9ff),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(icon, color: authPurple, size: 24),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          eyebrow.toUpperCase(),
                          style: const TextStyle(
                            color: authPurple,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ),
                      if (step != null)
                        Text(
                          '0${step! + 1} / 03',
                          style: const TextStyle(
                            color: authMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    style: const TextStyle(
                      color: authInk,
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    description,
                    style: const TextStyle(
                      color: authMuted,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                  if (step != null) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        for (var i = 0; i < 3; i++)
                          Expanded(
                            child: Container(
                              height: 4,
                              margin: EdgeInsets.only(right: i == 2 ? 0 : 6),
                              decoration: BoxDecoration(
                                color: i <= step!
                                    ? authPurple
                                    : const Color(0xffeeeaf5),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  content,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
            child: Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: actions,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

InputDecoration adminAuthField(String label, IconData icon, {Widget? suffix}) =>
    InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20, color: authMuted),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xfff8f7fb),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: authBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: authBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: authPurple, width: 1.5),
      ),
    );
