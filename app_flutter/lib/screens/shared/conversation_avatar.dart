import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';
import '../../utils/avatar_image.dart';

Uri? conversationAvatarUri(Object? rawSeed) {
  final seed = rawSeed?.toString().trim();
  if (seed == null || seed.isEmpty) return null;
  final anonymousSeed = sha256.convert(utf8.encode(seed)).toString();
  return Uri.https('api.dicebear.com', '/10.x/notionists/png', {
    'seed': anonymousSeed,
    'size': '128',
    'backgroundColor': 'f2e9fc',
  });
}

class ConversationAvatar extends StatelessWidget {
  const ConversationAvatar({
    super.key,
    required this.url,
    this.seed,
    this.radius = ConversationAppearance.conversationAvatarRadius,
    this.isOnline = false,
  });

  final Object? url;
  final Object? seed;
  final double radius;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final generatedUri = conversationAvatarUri(seed);
    final image =
        avatarImageProvider(url?.toString()) ??
        (generatedUri == null
            ? null
            : avatarImageProvider(generatedUri.toString()));
    final fallback = ColoredBox(
      color: ConversationAppearance.primarySoft,
      child: Center(
        child: Icon(
          Icons.person_outline_rounded,
          color: ConversationAppearance.primary,
          size: radius * 0.9,
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(ConversationAppearance.avatarPlainInset),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: ConversationAppearance.border,
        boxShadow: [ConversationAppearance.avatarShadow],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: radius * 2,
              child: image == null
                  ? fallback
                  : Image(
                      image: image,
                      fit: BoxFit.cover,
                      frameBuilder: (context, child, frame, synchronousLoad) =>
                          frame != null || synchronousLoad ? child : fallback,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
          ),
          if (isOnline)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: ConversationAppearance.avatarOnlineSize,
                height: ConversationAppearance.avatarOnlineSize,
                decoration: BoxDecoration(
                  color: ConversationAppearance.online,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: ConversationAppearance.surface,
                    width: ConversationAppearance.avatarOnlineBorderWidth,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
