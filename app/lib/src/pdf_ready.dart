import 'package:flutter/widgets.dart';

import 'widgets/excavator_loader.dart';

/// Completes once PDFium can open PDFs: at once on the phone; on the web it
/// loads in the background while the first page shows (see main.dart).
/// Every PDF opens after it.
Future<void> pdfReady = Future.value();

/// [child], a PDF viewer, once [pdfReady]; the loader until then.
class AfterPdfReady extends StatelessWidget {
  const AfterPdfReady({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: pdfReady,
    builder: (context, snapshot) =>
        snapshot.connectionState == ConnectionState.done ? child : const Center(child: ExcavatorLoader()),
  );
}
