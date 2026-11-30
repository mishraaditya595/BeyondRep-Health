import 'package:objectbox/objectbox.dart';

/// The user's training preferences on this phone. At most one row. Local
/// only: never part of the cloud payload, export or restore.
@Entity()
class TrainingPreferenceEntity {
  @Id()
  int id = 0;

  /// Equipment the user has available; empty means no filter.
  List<String> equipment;

  TrainingPreferenceEntity({this.id = 0, this.equipment = const []});
}
