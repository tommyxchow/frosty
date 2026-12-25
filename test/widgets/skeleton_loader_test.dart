import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  final placeholders = <String, Widget>{
    'channel': const ChannelSkeletonLoader(),
    'category': const CategorySkeletonLoader(),
    'stream': const StreamCardSkeletonLoader(),
    'stream without a picture': const StreamCardSkeletonLoader(
      showThumbnail: false,
      showCategory: false,
    ),
    'large stream': const LargeStreamCardSkeletonLoader(),
    'large stream without a picture': const LargeStreamCardSkeletonLoader(
      showThumbnail: false,
      showCategory: false,
    ),
  };

  // Something that doesn't fit throws in a test.
  placeholders.forEach((name, placeholder) {
    testWidgets('the loading placeholder of a $name fits every screen', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        final list = Scaffold(
          body: ListView(children: [for (var i = 0; i < 20; i++) placeholder]),
        );
        await app.show(list, size: const Size(320, 568));
        await app.show(list, size: phoneLandscape);
        await app.show(list, textScale: 2, rightToLeft: true, dark: true);
        expect(find.byType(SkeletonLoader), findsWidgets);
      });
    });
  });

  testWidgets('a loading channel list looks like live channels first, with two '
      'lines on the first four rows and one on the rest', (tester) async {
    await withApp(tester, (app) async {
      Future<List<int>> lines({required bool subtitles}) async {
        await app.show(
          Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < 6; i++)
                  ChannelSkeletonLoader(
                    key: Key('row $i'),
                    index: i,
                    showSubtitle: subtitles,
                  ),
              ],
            ),
          ),
        );
        return [
          for (var i = 0; i < 6; i++)
            find
                .descendant(
                  of: find.byKey(Key('row $i')),
                  matching: find.byType(SkeletonText),
                )
                .evaluate()
                .length,
        ];
      }

      expect(await lines(subtitles: true), [2, 2, 2, 2, 1, 1]);
      expect(await lines(subtitles: false), [1, 1, 1, 1, 1, 1]);
    });
  });
}
