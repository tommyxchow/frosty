import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';

import '../support/cases.dart';

/// The word Twitch uses for each kind of line.
const _commands = {
  Command.privateMessage: 'PRIVMSG',
  Command.clearChat: 'CLEARCHAT',
  Command.clearMessage: 'CLEARMSG',
  Command.notice: 'NOTICE',
  Command.userNotice: 'USERNOTICE',
  Command.roomState: 'ROOMSTATE',
  Command.userState: 'USERSTATE',
  Command.globalUserState: 'GLOBALUSERSTATE',
  Command.none: 'unknown',
};

/// What moderators have done to [message], as the cases write it.
Map<String, Object?> _moderated(IRCMessage message) {
  final seconds = message.tags['ban-duration'];
  return switch (message.command) {
    Command.notice => {'state': 'notice', 'text': message.message},
    final command => {
      'id': message.tags['id'],
      'state': switch (command) {
        Command.clearMessage => 'deleted',
        Command.clearChat => seconds == null ? 'banned' : 'timed out',
        _ => 'normal',
      },
      if (seconds != null) 'seconds': int.parse(seconds),
    },
  };
}

void main() {
  runCases('irc/lines', (c) {
    final message = IRCMessage.fromString(c.given['line']);
    expect({
      'command': _commands[message.command],
      'user': message.user,
      'text': message.message,
      'channelId': message.sourceChannelId,
    }, c.then);
  });

  runCases('irc/tags', (c) {
    expect(IRCMessage.fromString(c.given['line']).tags, c.then['tags']);
  });

  runCases('irc/text', (c) {
    final message = IRCMessage.fromString(c.given['line']);
    expect({
      'text': message.message,
      'words': message.split,
      'action': message.action,
    }, c.then);
  });

  runCases('irc/emotes', (c) {
    final emotes = IRCMessage.fromString(c.given['line']).localEmotes!;
    expect({
      for (final MapEntry(key: word, value: emote) in emotes.entries)
        word: {'image': emote.url, 'kind': emote.type.name},
    }, c.then['emotes']);
  });

  runCases('irc/unreadable-lines', (c) {
    bool readable;
    try {
      IRCMessage.fromString(c.given['line']);
      readable = true;
    } catch (_) {
      readable = false;
    }
    expect(readable, c.then['readable']);
  });

  runCases('irc/mentions', (c) {
    final message = IRCMessage.fromString(
      c.given['line'],
      userLogin: c.given['signedInAs'],
    );
    expect(message.mention, c.then['mentioned']);
  });

  runCases('irc/moderation', (c) {
    List<IRCMessage> read(List<dynamic> lines) => [
      for (final line in lines) IRCMessage.fromString(line),
    ];
    final shown = read(c.given['shown']);
    final waiting = read(c.given['waiting']);

    for (final line in read(c.when)) {
      final apply = line.command == Command.clearChat
          ? IRCMessage.clearChat
          : IRCMessage.clearMessage;
      apply(messages: shown, bufferedMessages: waiting, ircMessage: line);
    }

    expect({
      'shown': [for (final message in shown) _moderated(message)],
      'waiting': [for (final message in waiting) _moderated(message)],
    }, c.then);
  });

  runCases('irc/room-state', (c) {
    var room = const ROOMSTATE();
    for (final line in c.when) {
      room = room.fromIRCMessage(IRCMessage.fromString(line));
    }
    expect({
      'emoteOnly': room.emoteOnly,
      'followersOnly': room.followersOnly,
      'uniqueOnly': room.r9k,
      'slowSeconds': room.slowMode,
      'subscribersOnly': room.subMode,
    }, c.then);
  });

  runCases('irc/user-state', (c) {
    var me = const USERSTATE();
    for (final line in c.when) {
      me = me.fromIRCMessage(IRCMessage.fromString(line));
      // Chat builds my own messages from the line the server sent last.
      expect(me.raw, line);
    }
    expect({
      'color': me.color,
      'displayName': me.displayName,
      'moderator': me.mod,
      'subscriber': me.subscriber,
    }, c.then);
  });

  test('a notice the app writes itself can offer something to tap', () {
    var retried = false;
    final notice = IRCMessage.createNotice(
      message: 'Lost the connection',
      actionLabel: 'Retry',
      actionCallback: () => retried = true,
    );
    expect(
      (notice.command, notice.message, notice.actionLabel),
      (Command.notice, 'Lost the connection', 'Retry'),
    );
    notice.actionCallback!();
    expect(retried, isTrue);
  });
}
