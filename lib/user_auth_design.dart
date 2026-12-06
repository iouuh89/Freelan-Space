import 'package:flutter/material.dart';

import 'design.dart';
import 'user_tokens.dart';

/// Shared visual heading for sign-in and account creation.
class UserAuthHero extends StatelessWidget {
  const UserAuthHero({super.key, required this.title, required this.subtitle});

  final String title, subtitle;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('user_auth_hero'),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [Color(0xff27144f), Color(0xff5123a4), Color(0xff7046c6)],
        stops: [0, .68, 1],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x242f116d),
          blurRadius: 22,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        children: [
          PositionedDirectional(
            end: -34,
            top: -60,
            child: ExcludeSemantics(
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x33ffffff)),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Color(0xffeee7ff),
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const ExcludeSemantics(child: UserOrbitMark(size: 54)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A softly bordered surface that groups the existing authentication controls.
class UserAuthFormPanel extends StatelessWidget {
  const UserAuthFormPanel({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('user_auth_form_panel'),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: userLine),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0f21183f),
          blurRadius: 20,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
