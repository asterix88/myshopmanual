import 'package:flutter/foundation.dart';

import 'picked_file.dart';

export 'picked_file.dart';

/// Not on the phone: Kelola manual is a page of the web app.
Future<List<PickedFile>> pickFiles(FileKind kind, {bool multiple = true}) async => const [];

/// Not on the phone; see [pickFiles].
VoidCallback watchFileDrops({required ValueChanged<bool> onDragging, required ValueChanged<List<PickedFile>> onDrop}) =>
    () {};
