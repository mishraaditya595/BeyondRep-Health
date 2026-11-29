/// A one-time message about a program the cloud changed under this phone.
class ProgramNotice {
  const ProgramNotice({
    required this.programUuid,
    required this.kind,
    required this.programName,
    this.detail = '',
  });

  final String programUuid;

  /// `deleted_elsewhere` or `kept_both`.
  final String kind;
  final String programName;

  /// `kept_both`: the name of the copy of this phone's version.
  final String detail;

  String get text {
    if (kind == 'deleted_elsewhere') {
      return '$programName was deleted on another device.';
    }
    final both =
        '$programName changed on another device. '
        'We kept both versions.';
    return detail.isEmpty ? both : '$both Your copy is named $detail.';
  }
}
