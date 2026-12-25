import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/home/home_store.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:frosty/screens/home/top/categories/categories.dart';
import 'package:frosty/widgets/blurred_container.dart';
import 'package:material_ui/material_ui.dart';

class TopSection extends StatefulWidget {
  final HomeStore homeStore;

  /// The clock, which a test can set.
  final DateTime Function() now;

  const TopSection({
    super.key,
    required this.homeStore,
    this.now = DateTime.now,
  });

  @override
  State<TopSection> createState() => _TopSectionState();
}

class _TopSectionState extends State<TopSection>
    with SingleTickerProviderStateMixin {
  late final _tabBarController = TabController(length: 2, vsync: this);

  @override
  void initState() {
    super.initState();
    _tabBarController.addListener(
      () => widget.homeStore.topSectionCurrentIndex = _tabBarController.index,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: Observer(
            builder: (_) {
              final openIndex = widget.homeStore.topSectionCurrentIndex;
              return TabBarView(
                controller: _tabBarController,
                children: [
                  StreamsList(
                    listType: ListType.top,
                    scrollController:
                        widget.homeStore.topSectionScrollControllers[0],
                    isOpen: openIndex == 0,
                    now: widget.now,
                  ),
                  Categories(
                    scrollController:
                        widget.homeStore.topSectionScrollControllers[1],
                    isOpen: openIndex == 1,
                    now: widget.now,
                  ),
                ],
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: BlurredContainer(
            gradientDirection: GradientDirection.up,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top,
              left: MediaQuery.of(context).padding.left,
              right: MediaQuery.of(context).padding.right,
            ),
            child: TabBar(
              isScrollable: true,
              controller: _tabBarController,
              tabs: const [
                Tab(child: Text('Streams')),
                Tab(child: Text('Categories')),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _tabBarController.dispose();
    super.dispose();
  }
}
