import 'package:flutter/widgets.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:provider/provider.dart';

/// Holds every picture in [child] still while moving emotes are turned off.
///
/// It goes around the whole app, so that no sheet, menu or text box is missed.
/// Nothing but pictures reads this from [MediaQuery]: other animations follow
/// the phone's own setting.
class StillPictures extends StatelessWidget {
  final Widget child;

  const StillPictures({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.of(context);
    return Observer(
      builder: (context) => MediaQuery(
        data: phone.copyWith(
          disableAnimations:
              phone.disableAnimations ||
              !context.read<SettingsStore>().animateEmotes,
        ),
        child: child,
      ),
    );
  }
}
