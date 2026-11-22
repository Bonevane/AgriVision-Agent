import 'app/bootstrap.dart';
import 'app/flavor.dart';

/// Default entrypoint (plain `flutter run`) is the research build, matching
/// `default-flavor: research` in pubspec.yaml. The farmer build has its own
/// entrypoint, lib/main_farmer.dart.
void main() => bootstrap(FlavorConfig.research);
