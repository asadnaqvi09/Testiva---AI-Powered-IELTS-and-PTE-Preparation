import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdfx/pdfx.dart';
import '../../../../widgets/app_theme.dart';

/// In-app PDF viewer with native rendering and a close (X) button.
class PdfViewerScreen extends StatefulWidget {
  final String url;
  final String title;

  const PdfViewerScreen({
    super.key,
    required this.url,
    this.title = 'Study Material',
  });

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  PdfControllerPinch? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPdf());
  }

  Future<void> _loadPdf() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final response = await http
          .get(Uri.parse(widget.url))
          .timeout(const Duration(seconds: 20));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Download failed (${response.statusCode})');
      }

      final bytes = response.bodyBytes;
      if (bytes.isEmpty) {
        throw Exception('PDF file is empty');
      }

      final controller = PdfControllerPinch(
        document: PdfDocument.openData(Uint8List.fromList(bytes)),
      );

      if (!mounted) {
        controller.dispose();
        return;
      }

      setState(() {
        _controller?.dispose();
        _controller = controller;
        _loading = false;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Timed out while loading the PDF. Check your connection and try again.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: AppTheme.appBarBg(context),
        elevation: 0,
        title: Text(
          widget.title,
          style: TextStyle(
            color: AppTheme.primaryText(context),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        leading: IconButton(
          icon: Icon(Icons.close, color: AppTheme.primaryText(context)),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Close',
        ),
        actions: [
          if (_error != null)
            IconButton(
              icon: Icon(Icons.refresh, color: AppTheme.iconColor(context)),
              onPressed: () => unawaited(_loadPdf()),
              tooltip: 'Retry',
            ),
        ],
      ),
      body: Stack(
        children: [
          if (_controller != null && !_loading && _error == null)
            PdfViewPinch(controller: _controller!),
          if (_loading)
            const Center(child: CircularProgressIndicator()),
          if (_error != null && !_loading)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not open document',
                      style: TextStyle(
                        color: AppTheme.primaryText(context),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.secondaryText(context)),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => unawaited(_loadPdf()),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
