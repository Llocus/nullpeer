import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../calls/widgets/device_bar.dart';
import 'account_menus.dart';

class ProfileBar extends ConsumerWidget {
  const ProfileBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(ownIdentityProvider);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(left: 8, right: 8, top: 10, bottom: bottom > 0 ? bottom : 10),
      color: AppColors.serverBackground,
      child: InkWell(
        key: const ValueKey('profile_bar'),
        onTap: () => showProfileMenu(context),
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              const OwnAvatar(radius: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  own.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              const DeviceButtons(),
            ],
          ),
        ),
      ),
    );
  }
}
