import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design_system/design_system.dart';
import 'mp_whole_words.dart';

/// A line the person should not miss: why something did not go through, or
/// what is happening to it. Spoken when it appears.
class MpNotice extends StatelessWidget {
  const MpNotice(this.text, {super.key, this.icon = LucideIcons.info});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: c.annattoDeep),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: MpWholeWords(
              text,
              style: MpTypography.body().copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}
