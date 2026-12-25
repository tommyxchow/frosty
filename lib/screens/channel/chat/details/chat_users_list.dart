import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/animated_scroll_border.dart';
import 'package:frosty/widgets/frosty_scrollbar.dart';
import 'package:frosty/widgets/scroll_to_top_button.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';

class ChattersList extends StatefulWidget {
  final ChatDetailsStore chatDetailsStore;
  final ChatStore chatStore;
  final String userLogin;

  const ChattersList({
    super.key,
    required this.chatDetailsStore,
    required this.chatStore,
    required this.userLogin,
  });

  @override
  State<ChattersList> createState() => _ChattersListState();
}

class _ChattersListState extends State<ChattersList> {
  /// A copy, so that a name stays in its row when someone new writes. Taken
  /// again when the filter changes or the list is pulled down.
  late List<String> _names;
  late int _chatterCount;
  late final ReactionDisposer _disposeFilter;

  /// The name that takes the most room, so its row is tall enough for all.
  /// Kept, since the list is built on every frame while the keyboard opens.
  String? _widestName;

  void _updateNames() {
    _names = widget.chatDetailsStore.filteredUsers.toList();
    _widestName = null;
    _chatterCount = widget.chatDetailsStore.chatUsers.length;
  }

  @override
  void initState() {
    super.initState();
    _updateNames();
    _disposeFilter = reaction(
      (_) => widget.chatDetailsStore.filterText,
      (_) => setState(_updateNames),
    );
  }

  String _findWidestName(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final widths = <int, double>{};
    double widthOf(int letter) => widths[letter] ??= TextPainter.computeWidth(
      text: TextSpan(text: String.fromCharCode(letter), style: style),
      textDirection: Directionality.of(context),
    );

    var widest = '';
    var most = 0.0;
    for (final name in _names) {
      final width = name.codeUnits.fold(0.0, (sum, c) => sum + widthOf(c));
      if (width > most) (widest, most) = (name, width);
    }
    return widest;
  }

  Widget _buildName(String login) => InkWell(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(login),
    ),
    onTap: () => ChatUserModal.lookUp(
      context,
      login: login,
      chatStore: widget.chatStore,
      onFailed: (reason) {
        // The list covers the notification, but leave a sheet opened since then.
        if (ModalRoute.isCurrentOf(context) ?? false) {
          Navigator.of(context).popUntil((route) => route is! PopupRoute);
        }
        widget.chatStore.updateNotification(reason);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Observer(
              builder: (context) {
                return TextField(
                  controller: widget.chatDetailsStore.textController,
                  focusNode: widget.chatDetailsStore.textFieldFocusNode,
                  autocorrect: false,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.filter_list_rounded),
                    hintText: 'Filter chatters',
                    suffixIcon:
                        widget.chatDetailsStore.textFieldFocusNode.hasFocus ||
                            widget.chatDetailsStore.filterText.isNotEmpty
                        ? IconButton(
                            tooltip: widget.chatDetailsStore.filterText.isEmpty
                                ? 'Cancel'
                                : 'Clear',
                            onPressed: () {
                              if (widget.chatDetailsStore.filterText.isEmpty) {
                                widget.chatDetailsStore.textFieldFocusNode
                                    .unfocus();
                              }
                              widget.chatDetailsStore.textController.clear();
                            },
                            icon: const Icon(Icons.close_rounded),
                          )
                        : null,
                  ),
                );
              },
            ),
          ),
          AnimatedScrollBorder(
            scrollController: widget.chatDetailsStore.scrollController,
          ),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: () async {
                HapticFeedback.lightImpact();

                setState(_updateNames);
              },
              child: Stack(
                alignment: AlignmentDirectional.bottomCenter,
                children: [
                  FrostyScrollbar(
                    controller: widget.chatDetailsStore.scrollController,
                    child: Observer(
                      builder: (context) {
                        return CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          controller: widget.chatDetailsStore.scrollController,
                          slivers: [
                            if (widget.chatDetailsStore.filterText.isEmpty)
                              SliverPadding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Text(
                                    Intl.plural(
                                      _chatterCount,
                                      one: '1 chatter found',
                                      other:
                                          '${NumberFormat().format(_chatterCount)} chatters found',
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18.0,
                                    ),
                                  ),
                                ),
                              ),
                            if (_chatterCount == 0)
                              const SliverFillRemaining(
                                hasScrollBody: false,
                                child: AlertMessage(
                                  message: 'No chatters found',
                                ),
                              )
                            else if (_names.isEmpty)
                              const SliverFillRemaining(
                                hasScrollBody: false,
                                child: AlertMessage(
                                  message: 'No matching chatters',
                                ),
                              )
                            else
                              SliverPadding(
                                padding: EdgeInsets.only(
                                  bottom: context.safePaddingBottom,
                                ),
                                // One height for every row, so going far down
                                // doesn't lay out all the names in between.
                                sliver: SliverPrototypeExtentList.builder(
                                  prototypeItem: _buildName(
                                    _widestName ??= _findWidestName(context),
                                  ),
                                  itemBuilder: (context, index) =>
                                      _buildName(_names[index]),
                                  itemCount: _names.length,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  Observer(
                    builder: (context) => AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: widget.chatDetailsStore.showJumpButton
                          ? ScrollToTopButton(
                              scrollController:
                                  widget.chatDetailsStore.scrollController,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _disposeFilter();
    widget.chatDetailsStore.showJumpButton = false;
    super.dispose();
  }
}
