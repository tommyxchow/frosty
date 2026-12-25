import 'package:dio/dio.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/models/emotes.dart';

/// The 7TV service for making API calls.
class SevenTVApi extends BaseApiClient {
  SevenTVApi(Dio dio) : super(dio, sevenTVUrl);

  @override
  String get service => '7TV';

  /// Returns a map of global 7TV emotes to their URL.
  Future<List<Emote>> getEmotesGlobal() async {
    final data = await get<JsonMap>('/emote-sets/global');

    return readReply(() {
      final decoded = data['emotes'] as JsonList;
      final emotes = decoded.map((emote) => Emote7TV.fromJson(emote));

      return emotes
          .map((emote) => Emote.from7TV(emote, EmoteType.sevenTVGlobal))
          // The app can't show every kind of picture 7TV has.
          .where((emote) => emote.url.isNotEmpty)
          .toList();
    });
  }

  /// Returns a tuple containing the emote set ID and a map of a channel's 7TV
  /// emotes to their URL. The ID is null when the channel uses no set.
  Future<(String?, List<Emote>)> getEmotesChannel({required String id}) async {
    final data = await get<JsonMap>('/users/twitch/$id');

    return readReply(() {
      final emoteSet = data['emote_set'] as JsonMap?;
      if (emoteSet == null) return (null, <Emote>[]);

      final emoteSetId = emoteSet['id'] as String;
      final emotes = (emoteSet['emotes'] as JsonList? ?? const []).map(
        (emote) => Emote7TV.fromJson(emote),
      );

      return (
        emoteSetId,
        emotes
            .map((emote) => Emote.from7TV(emote, EmoteType.sevenTVChannel))
            .where((emote) => emote.url.isNotEmpty)
            .toList(),
      );
    });
  }
}
