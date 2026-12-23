import 'package:flutter/material.dart';

import '../../core/constants/platform_constants.dart';
import '../../services/platform_visibility_service.dart';
import '../widgets/platform_card.dart';

/// Settings → Manage Apps → Manage Platforms: the user picks which platforms
/// appear on the hub. Their choice always wins over Remote Config.
class ManagePlatformsPage extends StatelessWidget {
  const ManagePlatformsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = PlatformVisibilityService.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Platforms'),
        centerTitle: true,
      ),
      body: ValueListenableBuilder(
        valueListenable: service.visible,
        builder: (context, _, __) => ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Choose which platforms appear on your hub.',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
            ),
            for (final platform in PlatformConstants.all)
              SwitchListTile(
                secondary: Icon(
                  PlatformCard.iconFor(platform.icon),
                  color: platform.color is Color
                      ? platform.color as Color
                      : Colors.white70,
                ),
                title: Text(platform.name),
                value: service.isVisible(platform),
                onChanged: (shown) => service.setVisible(platform, shown),
              ),
          ],
        ),
      ),
    );
  }
}
