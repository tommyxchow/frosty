import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/services/profile_pictures.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class ProfilePicture extends StatelessWidget {
  final String userLogin;
  final double radius;

  const ProfilePicture({super.key, required this.userLogin, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final diameter = radius * 2;
    final placeholderColor = Theme.of(context).colorScheme.surfaceContainer;

    return ClipOval(
      child: FutureBuilder<String>(
        // Someone else starts without a picture, not with the last person's.
        key: ValueKey(userLogin),
        initialData: ProfilePictures.known(userLogin),
        future: ProfilePictures.urlOf(userLogin, context.read<TwitchApi>()),
        builder: (context, snapshot) {
          return snapshot.hasData
              ? FrostyCachedNetworkImage(
                  width: diameter,
                  height: diameter,
                  imageUrl: snapshot.data!,
                  placeholder: (context, url) =>
                      ColoredBox(color: placeholderColor),
                )
              : Container(
                  color: placeholderColor,
                  width: diameter,
                  height: diameter,
                );
        },
      ),
    );
  }
}
