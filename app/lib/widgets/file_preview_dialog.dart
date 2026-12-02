import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import 'app_widgets.dart';

String cleanPreviewFileName(String raw) {
  final base = raw.split('/').last;
  return base.replaceFirst(RegExp(r'^\d{10,}_'), '');
}

String fileExtensionOf(String raw) {
  final clean = cleanPreviewFileName(raw).toLowerCase();
  final dot = clean.lastIndexOf('.');
  if (dot == -1 || dot == clean.length - 1) return '';
  return clean.substring(dot + 1);
}

IconData fileTypeIcon(String raw) {
  switch (fileExtensionOf(raw)) {
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
    case 'webp':
    case 'bmp':
      return Icons.image_outlined;
    case 'eps':
    case 'ai':
    case 'svg':
      return Icons.draw_outlined;
    case 'pdf':
      return Icons.picture_as_pdf_outlined;
    case 'txt':
    case 'md':
    case 'csv':
    case 'json':
    case 'log':
    case 'xml':
    case 'html':
      return Icons.description_outlined;
    case 'mp4':
    case 'mov':
    case 'webm':
    case 'mkv':
    case 'avi':
    case 'm4v':
      return Icons.play_circle_outline_rounded;
    default:
      return Icons.insert_drive_file_outlined;
  }
}

Future<void> showFilePreviewDialog(
  BuildContext context, {
  required QueuedFile file,
  String? recipientSummary,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _FilePreviewDialog(
      file: file,
      recipientSummary: recipientSummary,
    ),
  );
}

class _FilePreviewDialog extends StatefulWidget {
  final QueuedFile file;
  final String? recipientSummary;

  const _FilePreviewDialog({
    required this.file,
    this.recipientSummary,
  });

  @override
  State<_FilePreviewDialog> createState() => _FilePreviewDialogState();
}

class _FilePreviewDialogState extends State<_FilePreviewDialog> {
  bool _loading = false;
  String? _error;
  String? _textContent;
  Uint8List? _extractedImageBytes;
  Map<String, String> _meta = const {};

  String get _cleanName => cleanPreviewFileName(widget.file.name);
  String get _ext => fileExtensionOf(widget.file.name);
  String get _url => widget.file.url.trim().isNotEmpty
      ? widget.file.url.trim()
      : R2Service.buildObjectUrl(widget.file.name);

  bool get _isImage =>
      const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'}.contains(_ext);
  bool get _isText => const {
        'txt',
        'md',
        'csv',
        'json',
        'log',
        'xml',
        'html',
        'svg',
      }.contains(_ext);
  bool get _isVector => const {'eps', 'ai'}.contains(_ext);
  bool get _isPdf => _ext == 'pdf';
  bool get _isVideo =>
      const {'mp4', 'mov', 'webm', 'mkv', 'avi', 'm4v'}.contains(_ext);

  @override
  void initState() {
    super.initState();
    if (_isText) {
      _loadTextPreview();
    } else if (_isVector) {
      _loadVectorPreview();
    } else if (_isPdf) {
      _loadPdfMeta();
    }
  }

  Future<void> _loadTextPreview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await http.get(Uri.parse(_url));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final bytes = resp.bodyBytes;
      final capped = bytes.length > 150000 ? bytes.sublist(0, 150000) : bytes;
      final decoded = utf8.decode(capped, allowMalformed: true);
      if (!mounted) return;
      setState(() {
        _textContent = bytes.length > 150000
            ? '$decoded\n\n... (preview truncated at 150 KB)'
            : decoded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load text preview: $e';
        _loading = false;
      });
    }
  }

  Future<void> _loadVectorPreview() async {
    if (widget.file.sizeBytes > 20 * 1024 * 1024) {
      setState(() {
        _meta = {
          'Format': _ext.toUpperCase(),
          'Size': widget.file.formattedSize,
          'Note': 'Large vector file (> 20 MB) — open externally to inspect.',
        };
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await http.get(Uri.parse(_url));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final bytes = resp.bodyBytes;
      final latin = latin1.decode(
        bytes.length > 250000 ? bytes.sublist(0, 250000) : bytes,
        allowInvalid: true,
      );

      final info = <String, String>{
        'Format': _ext == 'ai' ? 'Adobe Illustrator (.ai)' : 'Encapsulated PostScript (.eps)',
        'File Size': widget.file.formattedSize,
      };

      final titleM = RegExp(r'%%Title:\s*(.+)').firstMatch(latin);
      if (titleM != null) info['Title'] = titleM.group(1)!.trim();

      final creatorM = RegExp(r'%%Creator:\s*(.+)').firstMatch(latin);
      if (creatorM != null) info['Creator'] = creatorM.group(1)!.trim();

      final bboxM = RegExp(
              r'%%(?:HiRes)?BoundingBox:\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)')
          .firstMatch(latin);
      if (bboxM != null) {
        final x1 = double.tryParse(bboxM.group(1)!) ?? 0;
        final y1 = double.tryParse(bboxM.group(2)!) ?? 0;
        final x2 = double.tryParse(bboxM.group(3)!) ?? 0;
        final y2 = double.tryParse(bboxM.group(4)!) ?? 0;
        final wPt = (x2 - x1).abs();
        final hPt = (y2 - y1).abs();
        final wIn = (wPt / 72.0).toStringAsFixed(2);
        final hIn = (hPt / 72.0).toStringAsFixed(2);
        info['Artboard'] =
            '${wPt.toStringAsFixed(0)} × ${hPt.toStringAsFixed(0)} pt ($wIn × $hIn in)';
      }

      final colorsM = RegExp(r'%%DocumentProcessColors:\s*(.+)').firstMatch(latin);
      if (colorsM != null) info['Colors'] = colorsM.group(1)!.trim();

      if (latin.startsWith('%PDF-')) {
        info['PDF Compatible'] = 'Yes (Embedded PDF stream)';
      }

      Uint8List? thumb = _extractXmpThumbnail(bytes);
      thumb ??= _extractEmbeddedJpegOrPng(bytes);

      if (!mounted) return;
      setState(() {
        _meta = info;
        _extractedImageBytes = thumb;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not inspect vector file: $e';
        _loading = false;
      });
    }
  }

  Uint8List? _extractXmpThumbnail(Uint8List bytes) {
    try {
      final fullLatin = latin1.decode(
        bytes.length > 2000000 ? bytes.sublist(0, 2000000) : bytes,
        allowInvalid: true,
      );
      final m = RegExp(
        r'<xmpGImg:image>([\s\S]*?)</xmpGImg:image>',
        caseSensitive: false,
      ).firstMatch(fullLatin);
      if (m == null) return null;
      var b64 = m
          .group(1)!
          .replaceAll('&#xA;', '')
          .replaceAll('&#10;', '')
          .replaceAll(RegExp(r'\s+'), '');
      if (b64.length < 64) return null;
      final decoded = base64Decode(b64);
      if (decoded.length > 100 && decoded[0] == 0xFF && decoded[1] == 0xD8) {
        return decoded;
      }
    } catch (_) {}
    return null;
  }

  Uint8List? _extractEmbeddedJpegOrPng(Uint8List bytes) {
    // Look for embedded JPEG SOI (FF D8 FF) .. EOI (FF D9)
    final limit = bytes.length - 4;
    for (int i = 0; i < limit; i++) {
      if (bytes[i] == 0xFF &&
          bytes[i + 1] == 0xD8 &&
          bytes[i + 2] == 0xFF &&
          (bytes[i + 3] == 0xE0 ||
              bytes[i + 3] == 0xE1 ||
              bytes[i + 3] == 0xDB ||
              bytes[i + 3] == 0xEE)) {
        for (int j = i + 4; j < bytes.length - 1; j++) {
          if (bytes[j] == 0xFF && bytes[j + 1] == 0xD9) {
            final len = j + 2 - i;
            if (len >= 1024 && len <= 5 * 1024 * 1024) {
              return Uint8List.sublistView(bytes, i, j + 2);
            }
            break;
          }
        }
      }
    }
    return null;
  }

  Future<void> _loadPdfMeta() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resp = await http.get(Uri.parse(_url));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final bytes = resp.bodyBytes;
      final head = latin1.decode(
        bytes.length > 400000 ? bytes.sublist(0, 400000) : bytes,
        allowInvalid: true,
      );
      final verM = RegExp(r'%PDF-(\d\.\d)').firstMatch(head);
      final pageMatches = RegExp(r'/Type\s*/Page\b').allMatches(head).length;
      final info = <String, String>{
        'Format': 'PDF Document (.pdf)',
        'File Size': widget.file.formattedSize,
        if (verM != null) 'PDF Version': verM.group(1)!,
        if (pageMatches > 0) 'Estimated Pages': '$pageMatches',
      };
      if (!mounted) return;
      setState(() {
        _meta = info;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _meta = {
          'Format': 'PDF Document (.pdf)',
          'File Size': widget.file.formattedSize,
        };
        _loading = false;
      });
    }
  }

  Future<void> _openExternally() async {
    final uri = Uri.tryParse(_url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      showMsg(context, 'Could not open external viewer for $_cleanName',
          error: true);
    }
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _url));
    if (mounted) showMsg(context, 'Direct file link copied.');
  }

  Widget _buildMetaTable(ColorScheme cs, Color muted) {
    if (_meta.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withOpacity(0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outline.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _meta.entries.map((e) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 115,
                  child: Text(
                    e.key,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    e.value,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBody(ColorScheme cs, Color muted) {
    if (_loading) {
      return const SizedBox(
        height: 220,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Loading preview...', style: TextStyle(fontSize: 12.5)),
            ],
          ),
        ),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, color: cs.error, size: 36),
            const SizedBox(height: 10),
            Text(_error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: cs.error)),
          ],
        ),
      );
    }

    if (_isImage) {
      return Container(
        height: 360,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outline.withOpacity(0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 5.0,
          child: Image.network(
            _url,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              final val = progress.expectedTotalBytes != null
                  ? progress.cumulativeBytesLoaded /
                      progress.expectedTotalBytes!
                  : null;
              return Center(child: CircularProgressIndicator(value: val));
            },
            errorBuilder: (context, err, _) => Center(
              child: Text(
                'Image preview unavailable ($err)',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
          ),
        ),
      );
    }

    if (_isText) {
      return Container(
        height: 340,
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withOpacity(0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outline.withOpacity(0.45)),
        ),
        child: SingleChildScrollView(
          child: SelectableText(
            _textContent ?? '',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
        ),
      );
    }

    if (_isVector) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_extractedImageBytes != null) ...[
            Container(
              height: 280,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outline.withOpacity(0.4)),
              ),
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.memory(
                  _extractedImageBytes!,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ] else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
              decoration: BoxDecoration(
                color: cs.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.primary.withOpacity(0.3)),
              ),
              child: Column(
                children: [
                  Icon(Icons.draw_rounded, size: 40, color: cs.primary),
                  const SizedBox(height: 8),
                  Text(
                    '${_ext.toUpperCase()} Vector Artwork',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'No embedded raster thumbnail found in this vector file. Inspect artboard specs below or open externally.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _buildMetaTable(cs, muted),
        ],
      );
    }

    if (_isPdf) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.redAccent.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.redAccent.withOpacity(0.35)),
            ),
            child: Column(
              children: [
                const Icon(Icons.picture_as_pdf_rounded,
                    size: 46, color: Colors.redAccent),
                const SizedBox(height: 10),
                Text(
                  _cleanName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _openExternally,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Open PDF Preview'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildMetaTable(cs, muted),
        ],
      );
    }

    if (_isVideo) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        decoration: BoxDecoration(
          color: cs.primary.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.primary.withOpacity(0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_circle_filled_rounded,
                size: 54, color: cs.primary),
            const SizedBox(height: 10),
            Text(
              _cleanName,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const SizedBox(height: 4),
            Text(
              '${_ext.toUpperCase()} Video · ${widget.file.formattedSize}',
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: _openExternally,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: const Text('Play Video in Player'),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withOpacity(0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline.withOpacity(0.45)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(fileTypeIcon(widget.file.name), size: 42, color: cs.primary),
          const SizedBox(height: 10),
          Text(
            _cleanName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            '${_ext.isEmpty ? "FILE" : _ext.toUpperCase()} · ${widget.file.formattedSize}',
            style: TextStyle(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _openExternally,
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open in Browser'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
      title: Row(
        children: [
          Icon(fileTypeIcon(widget.file.name), color: cs.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _cleanName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    if (_ext.isNotEmpty) _ext.toUpperCase(),
                    widget.file.formattedSize,
                    if (widget.recipientSummary != null &&
                        widget.recipientSummary!.isNotEmpty)
                      'To: ${widget.recipientSummary}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: _buildBody(cs, muted),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _copyLink,
          icon: const Icon(Icons.link_rounded, size: 17),
          label: const Text('Copy Link'),
        ),
        OutlinedButton.icon(
          onPressed: _openExternally,
          icon: const Icon(Icons.open_in_new_rounded, size: 17),
          label: const Text('Open'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
