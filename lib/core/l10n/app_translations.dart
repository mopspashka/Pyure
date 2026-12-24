import 'locales/locales_core.dart';
import 'locales/locales_north_east.dart';
import 'locales/locales_west.dart';
import 'locales/locales_world.dart';

/// Полный словарь переводов интерфейса Pyure для всех 20 поддерживаемых языков.
const Map<String, Map<String, String>> kAppTranslations = {
  ...kLocalesCore,
  ...kLocalesWest,
  ...kLocalesNorthEast,
  ...kLocalesWorld,
};
