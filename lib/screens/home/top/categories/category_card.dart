import 'package:frosty/constants.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/screens/home/top/categories/category_streams.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';

final _boxArtSize = RegExp(r'-(\{width\}x\{height\}|\d+x\d+)(?=\.\w+$)');

/// Asks for a category's picture in this size. An address that doesn't end in a
/// size has only one picture, and stays as it is.
String boxArtInSize(String url, {required int width, required int height}) =>
    url.replaceFirst(_boxArtSize, '-${width}x$height');

/// A tappable card widget that displays a category's box art and name under.
class CategoryCard extends StatelessWidget {
  final CategoryTwitch category;
  final bool isTappable;

  /// Called when a tap opens the category.
  final VoidCallback? onOpen;

  const CategoryCard({
    super.key,
    required this.category,
    this.isTappable = true,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    // Calculate the dimensions of the box art based on the current dimensions of the screen.
    final size = MediaQuery.of(context).size;
    final pixelRatio = MediaQuery.of(context).devicePixelRatio;
    final artWidth = (size.width * pixelRatio) ~/ 5;
    final artHeight = (artWidth * (4 / 3)).toInt();

    return InkWell(
      onTap: isTappable
          ? () {
              onOpen?.call();
              Navigator.push(
                context,
                MaterialPageRoute(
                  settings: const RouteSettings(
                    name: CategoryStreams.routeName,
                  ),
                  builder: (context) =>
                      CategoryStreams(categoryId: category.id),
                ),
              );
            }
          : null,
      child: Padding(
        padding: EdgeInsets.only(
          top: 8,
          bottom: 8,
          left: 16 + MediaQuery.of(context).padding.left,
          right: 16 + MediaQuery.of(context).padding.right,
        ),
        child: Row(
          spacing: 16,
          children: [
            SizedBox(
              width: 80,
              child: ClipRRect(
                borderRadius: kCardBorderRadius,
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: FrostyCachedNetworkImage(
                    imageUrl: boxArtInSize(
                      category.boxArtUrl,
                      width: artWidth,
                      height: artHeight,
                    ),
                    placeholder: (context, url) =>
                        const SkeletonLoader(borderRadius: kCardBorderRadius),
                    retriesOnUpdate: true,
                  ),
                ),
              ),
            ),
            Flexible(
              child: Text(
                category.name,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
