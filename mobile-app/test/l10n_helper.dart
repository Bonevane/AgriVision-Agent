import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:wheat_agent_mobile/l10n/app_localizations.dart';

/// MaterialApp with the app's translations, as bootstrap() sets it up.
Widget localizedApp(Widget home, {Locale locale = const Locale('en'), ThemeData? theme}) => MaterialApp(
      locale: locale,
      theme: theme,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );
