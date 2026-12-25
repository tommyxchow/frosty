import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_scrollbar.dart';
import 'package:material_ui/material_ui.dart';

class SettingsMutedWords extends StatefulWidget {
  final SettingsStore settingsStore;
  const SettingsMutedWords({super.key, required this.settingsStore});

  @override
  State<SettingsMutedWords> createState() => _SettingsMutedWordsState();
}

class _SettingsMutedWordsState extends State<SettingsMutedWords> {
  late final SettingsStore settingsStore;
  final TextEditingController textController = TextEditingController();
  final FocusNode textFieldFocusNode = FocusNode();

  @override
  void initState() {
    settingsStore = widget.settingsStore;
    super.initState();
  }

  void addMutedWord(String text) {
    _mute(text);

    textController.clear();
    textFieldFocusNode.unfocus();
  }

  /// Adds [word] unless it is blank or already there. Chat ignores case and the
  /// spaces around it, so those don't make it another word.
  void _mute(String word) {
    String plain(String word) => word.trim().toLowerCase();
    if (plain(word).isEmpty) return;
    if (settingsStore.mutedWords.any((other) => plain(other) == plain(word))) {
      return;
    }
    settingsStore.mutedWords = [...settingsStore.mutedWords, word];
  }

  void removeMutedWord(int index) {
    settingsStore.mutedWords = [...settingsStore.mutedWords..removeAt(index)];
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      trailing: const Icon(Icons.edit),
      title: const Text('Muted keywords'),
      onTap: () => showModalBottomSheetWithProperFocus(
        isScrollControlled: true,
        context: context,
        builder: (context) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.8,
          // Messages show inside the sheet, which covers those of the page.
          child: ScaffoldMessenger(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: Observer(
                builder: (context) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: TextField(
                          controller: textController,
                          focusNode: textFieldFocusNode,
                          onSubmitted: (value) {
                            addMutedWord(value);
                          },
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: 'Enter keywords to mute',
                            hintMaxLines: 5,
                            suffixIcon: ValueListenableBuilder(
                              valueListenable: textController,
                              builder: (context, typed, _) => IconButton(
                                tooltip: typed.text.isEmpty
                                    ? 'Cancel'
                                    : 'Add keyword',
                                onPressed: () =>
                                    addMutedWord(textController.text),
                                icon: const Icon(Icons.check),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (settingsStore.mutedWords.isEmpty)
                        const Expanded(
                          child: AlertMessage(
                            message: 'No muted keywords',
                            vertical: true,
                          ),
                        ),
                      Expanded(
                        child: FrostyScrollbar(
                          child: ListView.builder(
                            itemCount: settingsStore.mutedWords.length,
                            itemBuilder: (context, index) {
                              return ListTile(
                                title: Text(
                                  settingsStore.mutedWords.elementAt(index),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  onPressed: () {
                                    final word = settingsStore.mutedWords
                                        .elementAt(index);
                                    removeMutedWord(index);
                                    // The keyboard would cover the offer to undo.
                                    textFieldFocusNode.unfocus();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: AlertMessage(
                                          message: "Removed '$word'",
                                          centered: false,
                                        ),
                                        // One with a button stays forever otherwise.
                                        persist: false,
                                        action: SnackBarAction(
                                          label: 'Undo',
                                          textColor: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                          onPressed: () => _mute(word),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    textController.dispose();
    textFieldFocusNode.dispose();
    super.dispose();
  }
}
