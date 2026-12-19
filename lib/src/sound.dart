/// A short sound loaded with `XrKit.loadSound`, ready to play.
///
/// Valid until it is unloaded or the XR session ends; after that, load it
/// again.
class XrSound {
  const XrSound(this.id, this.source);

  /// Host-side sound id.
  final int id;

  /// The asset key or file path it was loaded from, for diagnostics.
  final String source;

  @override
  bool operator ==(Object other) =>
      other is XrSound && other.id == id && other.source == source;

  @override
  int get hashCode => Object.hash(id, source);

  @override
  String toString() => 'XrSound($id, $source)';
}

/// One playback of an [XrSound], returned by `XrKit.playSound`.
class XrSoundStream {
  const XrSoundStream({required this.id, required this.spatial, this.anchorId});

  /// Host-side stream id, for `XrKit.stopSound`.
  final int id;

  /// True when the system places the sound in space. False when spatial
  /// audio isn't available and it plays as plain stereo.
  final bool spatial;

  /// The anchor it plays at, or null for the main panel.
  final String? anchorId;

  @override
  bool operator ==(Object other) =>
      other is XrSoundStream &&
      other.id == id &&
      other.spatial == spatial &&
      other.anchorId == anchorId;

  @override
  int get hashCode => Object.hash(id, spatial, anchorId);

  @override
  String toString() =>
      'XrSoundStream($id, ${spatial ? 'spatial' : 'stereo'}, '
      'at ${anchorId ?? 'main panel'})';
}
