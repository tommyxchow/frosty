import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/screens/home/load_error.dart';
import 'package:frosty/screens/home/reload_when_stale.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:frosty/screens/home/top/categories/categories_store.dart';
import 'package:frosty/screens/home/top/categories/category_card.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_scrollbar.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class Categories extends StatefulWidget {
  final ScrollController scrollController;

  /// Whether this is the open one of the lists that someone swipes between.
  final bool isOpen;

  /// The clock, which a test can set.
  final DateTime Function() now;

  const Categories({
    super.key,
    required this.scrollController,
    this.isOpen = true,
    this.now = DateTime.now,
  });

  @override
  State<Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<Categories>
    with AutomaticKeepAliveClientMixin {
  late final _categoriesStore = CategoriesStore(
    authStore: context.read<AuthStore>(),
    twitchApi: context.read<TwitchApi>(),
    now: widget.now,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return ReloadWhenStale(
      scrollController: widget.scrollController,
      isOpen: widget.isOpen,
      reloadIfStale: _categoriesStore.checkLastTimeRefreshedAndUpdate,
      onScrollEnd: _categoriesStore.retryFailedPage,
      child: _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight;

    return RefreshIndicator.adaptive(
      edgeOffset: topPadding,
      onRefresh: () async {
        HapticFeedback.lightImpact();
        await _categoriesStore.refreshCategories();

        if (_categoriesStore.error case final error? when context.mounted) {
          showLoadError(context, error);
        }
      },
      child: Observer(
        builder: (_) {
          Widget? statusWidget;

          if (_categoriesStore.categories.isEmpty) {
            if (_categoriesStore.isLoading && _categoriesStore.error == null) {
              // Show skeleton loaders while loading
              return CustomScrollView(
                controller: widget.scrollController,
                slivers: [
                  const SliverTopPadding(extraTopPadding: kToolbarHeight),
                  SliverList.builder(
                    itemCount: 10,
                    itemBuilder: (context, index) =>
                        const CategorySkeletonLoader(),
                  ),
                  const SliverBottomPadding(),
                ],
              );
            } else {
              statusWidget = AlertMessage(
                message: _categoriesStore.error ?? 'No top categories',
                vertical: true,
                action: _categoriesStore.error == null
                    ? null
                    : RetryButton(
                        isLoading: _categoriesStore.isLoading,
                        onPressed: _categoriesStore.refreshCategories,
                      ),
              );
            }
          }

          if (statusWidget != null) {
            return CustomScrollView(
              slivers: [
                SliverFillRemaining(child: Center(child: statusWidget)),
              ],
            );
          }

          return FrostyScrollbar(
            controller: widget.scrollController,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + kToolbarHeight,
              bottom: 64 + MediaQuery.of(context).padding.bottom,
            ),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              controller: widget.scrollController,
              slivers: [
                const SliverTopPadding(extraTopPadding: kToolbarHeight),
                SliverList.builder(
                  itemCount: _categoriesStore.categories.length,
                  itemBuilder: (context, index) {
                    if (index > _categoriesStore.categories.length - 10 &&
                        _categoriesStore.hasMore &&
                        !_categoriesStore.nextPageFailed) {
                      _categoriesStore.getCategories();
                    }
                    return CategoryCard(
                      key: ValueKey(_categoriesStore.categories[index].id),
                      category: _categoriesStore.categories[index],
                    );
                  },
                ),
                if (_categoriesStore.nextPageFailed)
                  SliverMessage(
                    _categoriesStore.error,
                    action: RetryButton(
                      isLoading: _categoriesStore.isLoading,
                      onPressed: _categoriesStore.getCategories,
                    ),
                  ),
                const SliverBottomPadding(),
              ],
            ),
          );
        },
      ),
    );
  }
}
