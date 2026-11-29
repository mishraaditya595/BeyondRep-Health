/// A one-time message about a program the cloud changed under this phone.
class ProgramNotice {
  const ProgramNotice({
    required this.programUuid,
    required this.kind,
    required this.programName,
  });

  final String programUuid;

  /// `deleted_elsewhere` or `kept_both`.
  final String kind;
  final String programName;

  String get text => kind == 'deleted_elsewhere'
      ? '$programName was deleted on another device.'
      : '$programName changed on another device. We kept both versions.';
}
