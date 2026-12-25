import 'package:frosty/models/emotes.dart';
import 'package:json_annotation/json_annotation.dart';

part 'events.g.dart';

@JsonSerializable()
class SevenTVEvent {
  final int op;
  @JsonKey(includeIfNull: false)
  final int? t;
  final SevenTVEventData d;

  const SevenTVEvent({required this.op, this.t, required this.d});

  factory SevenTVEvent.fromJson(Map<String, dynamic> json) =>
      _$SevenTVEventFromJson(json);

  Map<String, dynamic> toJson() => _$SevenTVEventToJson(this);
}

@JsonSerializable()
class SevenTVEventData {
  final String? type;
  final Map<String, String>? condition;
  @JsonKey(includeToJson: false)
  final SevenTVEventEmoteSetBody? body;

  const SevenTVEventData({required this.type, this.condition, this.body});

  factory SevenTVEventData.fromJson(Map<String, dynamic> json) =>
      _$SevenTVEventDataFromJson(json);

  Map<String, dynamic> toJson() => _$SevenTVEventDataToJson(this);
}

@JsonSerializable(createToJson: false, fieldRename: FieldRename.snake)
class SevenTVEventUpdatedEmote {
  final Emote7TV? value;
  final Emote7TV? oldValue;

  const SevenTVEventUpdatedEmote({this.value, this.oldValue});

  factory SevenTVEventUpdatedEmote.fromJson(Map<String, dynamic> json) =>
      _$SevenTVEventUpdatedEmoteFromJson(json);
}

/// An emote that goes by another name in this channel now.
class SevenTVEventRename {
  final String from;
  final String to;

  const SevenTVEventRename({required this.from, required this.to});
}

/// The renames in the `updated` list of an emote set. It also holds other
/// changes, like a new name for the set itself.
List<SevenTVEventRename> _renamesFromJson(List<dynamic>? changes) => [
  for (final change in changes ?? const [])
    if (change case {
      'key': 'emotes',
      'old_value': {'name': final String from},
      'value': {'name': final String to},
    } when from != to)
      SevenTVEventRename(from: from, to: to),
];

@JsonSerializable(createToJson: false)
class SevenTVEventEmoteSetBody {
  final Owner7TV actor;
  final List<SevenTVEventUpdatedEmote>? pushed;
  final List<SevenTVEventUpdatedEmote>? pulled;
  @JsonKey(name: 'updated', fromJson: _renamesFromJson)
  final List<SevenTVEventRename> renamed;

  const SevenTVEventEmoteSetBody({
    required this.actor,
    this.pushed,
    this.pulled,
    this.renamed = const [],
  });

  factory SevenTVEventEmoteSetBody.fromJson(Map<String, dynamic> json) =>
      _$SevenTVEventEmoteSetBodyFromJson(json);
}
