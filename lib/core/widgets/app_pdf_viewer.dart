import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../theme/app_theme.dart';

/// Fast, non-blocking PDF preview widget built directly on [Printing.raster] +
/// [PdfRasterImage]. Unlike `PdfPreview`, it avoids PNG encode/decode overhead,
/// eliminates double startup timers, caches pages across window resize / full-screen
/// transitions, and degrades cleanly in headless tests.
class AppPdfViewer extends StatefulWidget {
  final Future<Uint8List> Function() buildPdf;
  final Object versionKey;
  final String fileName;
  final double dpi;
  final double maxPageWidth;
  final bool allowPrinting;

  const AppPdfViewer({
    super.key,
    required this.buildPdf,
    required this.versionKey,
    this.fileName = 'document.pdf',
    this.dpi = 115,
    this.maxPageWidth = 860,
    this.allowPrinting = true,
  });

  @override
  State<AppPdfViewer> createState() => _AppPdfViewerState();
}

class _AppPdfViewerState extends State<AppPdfViewer> {
  final ScrollController _scrollCtrl = ScrollController();
  final List<_RenderedPdfPage> _pages = [];
  Uint8List? _docBytes;
  Object? _error;
  bool _loading = true;
  bool _rasterUnavailable = false;
  double _zoom = 1.0;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AppPdfViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.versionKey != widget.versionKey) {
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    _evictPages(_pages);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _evictPages(List<_RenderedPdfPage> list) {
    for (final p in list) {
      p.provider.evict();
    }
  }

  Future<void> _load() async {
    final myGen = ++_generation;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _rasterUnavailable = false;
      });
    }

    Uint8List bytes;
    try {
      bytes = await widget.buildPdf();
    } catch (e) {
      if (!mounted || myGen != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      return;
    }

    if (!mounted || myGen != _generation) return;
    setState(() => _docBytes = bytes);

    try {
      final info = await Printing.info().timeout(const Duration(seconds: 2));
      if (!mounted || myGen != _generation) return;
      if (!info.canRaster) {
        setState(() {
          _rasterUnavailable = true;
          _loading = false;
        });
        return;
      }
    } on MissingPluginException {
      if (!mounted || myGen != _generation) return;
      setState(() {
        _rasterUnavailable = true;
        _loading = false;
      });
      return;
    } on TimeoutException {
      if (!mounted || myGen != _generation) return;
      setState(() {
        _rasterUnavailable = true;
        _loading = false;
      });
      return;
    }

    final nextPages = <_RenderedPdfPage>[];
    var replacedOld = false;
    try {
      await for (final raster in Printing.raster(bytes, dpi: widget.dpi).timeout(const Duration(seconds: 20))) {
        if (!mounted || myGen != _generation) {
          _evictPages(nextPages);
          return;
        }
        nextPages.add(
          _RenderedPdfPage(
            provider: PdfRasterImage(raster),
            width: raster.width,
            height: raster.height,
          ),
        );
        if (!replacedOld) {
          replacedOld = true;
          _evictPages(_pages);
          _pages
            ..clear()
            ..addAll(nextPages);
        } else {
          _pages.add(nextPages.last);
        }
        if (mounted && (nextPages.length == 1 || nextPages.length % 4 == 0)) {
          setState(() {});
        }
      }
      if (!mounted || myGen != _generation) return;
      if (!replacedOld) {
        _evictPages(_pages);
        _pages.clear();
      }
      setState(() => _loading = false);
    } on MissingPluginException {
      if (!mounted || myGen != _generation) return;
      _evictPages(_pages);
      _pages.clear();
      setState(() {
        _rasterUnavailable = true;
        _loading = false;
      });
    } on PlatformException catch (e) {
      if (!mounted || myGen != _generation) return;
      _evictPages(_pages);
      _pages.clear();
      setState(() {
        _error = e;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || myGen != _generation) return;
      _evictPages(_pages);
      _pages.clear();
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _printPdf() async {
    final bytes = _docBytes;
    if (bytes == null) return;
    try {
      await Printing.layoutPdf(
        name: widget.fileName,
        onLayout: (_) async => bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to open print dialog: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final hasPages = _pages.isNotEmpty;
    final sizeKb = _docBytes == null ? null : (_docBytes!.length / 1024).toStringAsFixed(0);

    return Container(
      color: const Color(0xFFD1D5DB),
      child: Column(
        children: [
          if (_loading && hasPages) LinearProgressIndicator(minHeight: 2, color: accent),
          Expanded(
            child: _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Unable to render PDF preview: $_error',
                        style: const TextStyle(color: AppTheme.dangerRed, fontWeight: FontWeight.w600),
                      ),
                    ),
                  )
                : _rasterUnavailable && _docBytes != null
                    ? Center(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                            child: Text('PDF ready ($sizeKb KB)', style: const TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      )
                    : !hasPages
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(color: accent),
                                const SizedBox(height: 10),
                                Text(
                                  _docBytes == null ? 'Generating PDF...' : 'Rendering preview...',
                                  style: const TextStyle(color: Color(0xFF334155), fontWeight: FontWeight.w600, fontSize: 12.5),
                                ),
                              ],
                            ),
                          )
                        : Scrollbar(
                            controller: _scrollCtrl,
                            thumbVisibility: true,
                            child: ListView.builder(
                              controller: _scrollCtrl,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                              itemCount: _pages.length,
                              itemBuilder: (ctx, i) {
                                final p = _pages[i];
                                return Center(
                                  child: RepaintBoundary(
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 14),
                                      constraints: BoxConstraints(maxWidth: widget.maxPageWidth * _zoom),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        boxShadow: const [
                                          BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3)),
                                        ],
                                      ),
                                      child: AspectRatio(
                                        aspectRatio: p.width / p.height,
                                        child: Image(
                                          image: p.provider,
                                          fit: BoxFit.contain,
                                          filterQuality: FilterQuality.medium,
                                          gaplessPlayback: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
          // Bottom action & zoom bar
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            color: const Color(0xFF0F172A),
            child: Row(
              children: [
                Text(
                  hasPages
                      ? '${_pages.length} page${_pages.length == 1 ? '' : 's'}${sizeKb != null ? '  |  $sizeKb KB' : ''}'
                      : (sizeKb != null ? '$sizeKb KB' : 'Preparing PDF...'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w500),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Zoom Out',
                  icon: const Icon(Icons.zoom_out_rounded, color: Colors.white70, size: 19),
                  onPressed: _zoom <= 0.6 ? null : () => setState(() => _zoom = (_zoom - 0.15).clamp(0.6, 2.0)),
                ),
                TextButton(
                  onPressed: () => setState(() => _zoom = 1.0),
                  child: Text('${(_zoom * 100).round()}%', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
                IconButton(
                  tooltip: 'Zoom In',
                  icon: const Icon(Icons.zoom_in_rounded, color: Colors.white70, size: 19),
                  onPressed: _zoom >= 2.0 ? null : () => setState(() => _zoom = (_zoom + 0.15).clamp(0.6, 2.0)),
                ),
                const SizedBox(width: 8),
                if (widget.allowPrinting)
                  IconButton(
                    tooltip: 'Print PDF',
                    icon: const Icon(Icons.print_rounded, color: Colors.white, size: 20),
                    onPressed: _docBytes == null ? null : _printPdf,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RenderedPdfPage {
  final PdfRasterImage provider;
  final int width;
  final int height;

  const _RenderedPdfPage({
    required this.provider,
    required this.width,
    required this.height,
  });
}

