// Home and taking a photo. See harness.dart.
import 'package:flutter/material.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/screens/farmer/photo_guide_screen.dart';
import 'package:wheat_agent_mobile/screens/farmer/processing_screen.dart';
import 'package:wheat_agent_mobile/screens/scan_tab.dart';

import 'harness.dart';

const _home = 'Home';
const _photo = 'Taking a photo';

void main() => runScenes([
      Scene('06_home',
          section: _home,
          title: 'Home with a season so far',
          note: 'Today card, the scan button, the Advisor one tap away, my field, past scans with verdict chips.',
          settle: false,
          build: (c) async => frame(
              ScanTab(
                service: ValueNotifier(await c.io(c.f.service)),
                loadError: ValueNotifier(null),
                field: MyFieldController(c.f.field),
                onAsk: () {},
                now: clock,
              ),
              0)),
      Scene('07_home_first_day',
          section: _home,
          title: 'Home, first day',
          note: 'No history and no field yet: the field row invites the sowing date.',
          settle: false,
          build: (c) async => frame(
              ScanTab(
                service: ValueNotifier(await c.io(() => c.f.service(history: false))),
                loadError: ValueNotifier(null),
                field: MyFieldController(),
                onAsk: () {},
                now: clock,
              ),
              0)),
      Scene('08_home_loading',
          section: _home,
          title: 'Home while the models load',
          note: 'First seconds after opening: the scan button waits.',
          settle: false,
          build: (c) async => frame(
              ScanTab(service: ValueNotifier(null), loadError: ValueNotifier(null), onAsk: () {}, now: clock), 0)),
      Scene('09_guide',
          section: _photo,
          title: 'Photo guide',
          note: 'Shown before the first three photos, then from the ? button.',
          build: (c) async => const PhotoGuideScreen()),
      Scene('10_processing',
          section: _photo,
          title: 'Checking the photo',
          note: 'Full screen with the farmer\'s photo, three steps and a cancel. Offline.',
          settle: false,
          build: (c) async => ProcessingScreen(photo: c.f.photo, service: await c.io(c.f.service))),
      Scene('11_retake',
          section: _photo,
          title: 'Retake: unsure',
          note: 'The farmer\'s photo beside a good one.',
          build: (c) async => RetakeScreen(photo: c.f.photo, notALeaf: false)),
      Scene('12_retake_not_leaf',
          section: _photo,
          title: 'Retake: not a leaf',
          build: (c) async => RetakeScreen(photo: c.f.photo, notALeaf: true)),
    ]);
