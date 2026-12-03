import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

/// The localization delegates for the app and its tests: the app's own
/// texts plus Material, Cupertino and widgets texts from `material_ui`.
///
/// Use this instead of `AppLocalizations.localizationsDelegates`: the
/// generated list (`flutter gen-l10n`) still takes the delegates from
/// `flutter_localizations`, whose `MaterialLocalizations` type is not the one
/// the `material_ui` widgets look up since Flutter 3.50.1.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
