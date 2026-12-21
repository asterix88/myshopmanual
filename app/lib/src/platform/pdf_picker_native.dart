import 'package:flutter/foundation.dart';

import 'picked_pdf.dart';

export 'picked_pdf.dart';

/// Not on the phone: Kelola manual is a page of the web app.
Future<List<PickedPdf>> pickPdfs({bool multiple = true}) async => const [];

/// Not on the phone; see [pickPdfs].
VoidCallback watchPdfDrops({
  required ValueChanged<bool> onDragging,
  required ValueChanged<List<PickedPdf>> onDrop,
}) =>
    () {};
