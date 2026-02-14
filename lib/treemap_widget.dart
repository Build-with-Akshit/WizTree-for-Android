import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'file_info.dart';

class TreemapWidget extends StatefulWidget {
  final List<FileInfo> items;
  final int totalSize;
  final Function(FileInfo)? onTap;
  final Function(FileInfo)? onLongPress;
  final String? highlightExtension;
  final int freeSpaceBytes;

  const TreemapWidget({
    super.key,
    required this.items,
    required this.totalSize,
    this.onTap,
    this.onLongPress,
    this.highlightExtension,
    this.freeSpaceBytes = 0,
  });

  @override
  State<TreemapWidget> createState() => _TreemapWidgetState();
}

class _TreemapWidgetState extends State<TreemapWidget> {
  final TransformationController _transformController =
      TransformationController();
  List<_TreemapBlock> _blocks = [];
  int? _hoveredIndex;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _computeLayout(Size size) {
    if (widget.items.isEmpty || widget.totalSize == 0 || size.isEmpty) {
      _blocks = [];
      return;
    }

    final sorted = List<FileInfo>.from(widget.items)
      ..sort((a, b) => b.size.compareTo(a.size));

    final maxItems = sorted.length.clamp(0, 2000);
    final visible = sorted.sublist(0, maxItems);

    if (widget.freeSpaceBytes > 0) {
      visible.add(
        FileInfo(
          path: '__FREE_SPACE__',
          size: widget.freeSpaceBytes,
          isDir: false,
        ),
      );
    }

    final total = widget.totalSize + widget.freeSpaceBytes;
    _blocks = [];
    _squarifyInto(visible, Rect.fromLTWH(0, 0, size.width, size.height), total);
  }

  void _squarifyInto(List<FileInfo> items, Rect bounds, int total) {
    if (total <= 0 || bounds.width < 1 || bounds.height < 1) return;

    double x = bounds.left;
    double y = bounds.top;
    double w = bounds.width;
    double h = bounds.height;

    for (var item in items) {
      double fraction = item.size / total;
      if (fraction <= 0) continue;
      double area = w * h * fraction;

      double rw, rh;
      if (w >= h) {
        rw = (h > 0) ? (area / h).clamp(0, w) : 0;
        rh = h;
        _blocks.add(_TreemapBlock(Rect.fromLTWH(x, y, rw, rh), item));
        x += rw;
        w -= rw;
      } else {
        rh = (w > 0) ? (area / w).clamp(0, h) : 0;
        rw = w;
        _blocks.add(_TreemapBlock(Rect.fromLTWH(x, y, rw, rh), item));
        y += rh;
        h -= rh;
      }

      if (w < 0.5 && h < 0.5) break;
    }
  }

  FileInfo? _hitTest(Offset localPosition) {
    final matrix = _transformController.value;
    final inverse = Matrix4.inverted(matrix);
    final transformed = MatrixUtils.transformPoint(inverse, localPosition);

    for (int i = _blocks.length - 1; i >= 0; i--) {
      if (_blocks[i].rect.contains(transformed)) {
        return _blocks[i].item;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty || widget.totalSize == 0) {
      return const Center(
        child: Text(
          'No data to display',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _computeLayout(size);

        return GestureDetector(
          onTapUp: (details) {
            final item = _hitTest(details.localPosition);
            if (item != null && item.path != '__FREE_SPACE__')
              widget.onTap?.call(item);
          },
          onLongPressStart: (details) {
            final item = _hitTest(details.localPosition);
            if (item != null && item.path != '__FREE_SPACE__')
              widget.onLongPress?.call(item);
          },
          onDoubleTap: () {
            _transformController.value = Matrix4.identity();
          },
          child: InteractiveViewer(
            transformationController: _transformController,
            minScale: 1.0,
            maxScale: 20.0,
            boundaryMargin: const EdgeInsets.all(100),
            child: CustomPaint(
              size: size,
              painter: _TreemapPainter(
                blocks: _blocks,
                hoveredIndex: _hoveredIndex,
                highlightExtension: widget.highlightExtension,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TreemapBlock {
  final Rect rect;
  final FileInfo item;
  const _TreemapBlock(this.rect, this.item);
}

class _TreemapPainter extends CustomPainter {
  final List<_TreemapBlock> blocks;
  final int? hoveredIndex;
  final String? highlightExtension;

  _TreemapPainter({
    required this.blocks,
    this.hoveredIndex,
    this.highlightExtension,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5
      ..color = const Color(0xFF0F0F1A);

    for (int i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final rect = block.rect.deflate(0.5);
      if (rect.width < 0.5 || rect.height < 0.5) continue;

      final isFreeSpace = block.item.path == '__FREE_SPACE__';
      final color = isFreeSpace
          ? const Color(0xFF95A5A6)
          : _getColor(block.item);

      bool dimmed = false;
      if (highlightExtension != null && !isFreeSpace) {
        final ext = block.item.extension.isEmpty
            ? '(no ext)'
            : '.${block.item.extension}';
        if (ext != highlightExtension) dimmed = true;
      }

      fillPaint.color = dimmed
          ? color.withValues(alpha: 0.15)
          : (i == hoveredIndex
                ? color.withValues(alpha: 1.0)
                : color.withValues(alpha: 0.82));

      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, borderPaint);

      if (isFreeSpace) {
        _drawLabel(
          canvas,
          rect,
          FileInfo(path: 'Free Space', size: block.item.size, isDir: false),
        );
      } else {
        _drawLabel(canvas, rect, block.item);
      }
    }
  }

  void _drawLabel(Canvas canvas, Rect rect, FileInfo item) {
    if (rect.width < 40 || rect.height < 18) return;

    final name = item.name;
    final sizeText = _formatSize(item.size);

    final nameParagraph = _buildParagraph(
      name,
      11.0,
      FontWeight.w600,
      rect.width - 6,
    );

    final nameHeight = nameParagraph.height;
    canvas.save();
    canvas.clipRect(rect.deflate(2));
    canvas.drawParagraph(nameParagraph, Offset(rect.left + 3, rect.top + 2));

    if (rect.height > nameHeight + 18 && rect.width > 30) {
      final sizeParagraph = _buildParagraph(
        sizeText,
        9.0,
        FontWeight.w400,
        rect.width - 6,
        color: const Color(0xBBFFFFFF),
      );
      canvas.drawParagraph(
        sizeParagraph,
        Offset(rect.left + 3, rect.top + nameHeight + 2),
      );
    }

    canvas.restore();
  }

  ui.Paragraph _buildParagraph(
    String text,
    double fontSize,
    FontWeight weight,
    double maxWidth, {
    Color color = const Color(0xFFFFFFFF),
  }) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              maxLines: 1,
              ellipsis: '…',
              textAlign: TextAlign.left,
            ),
          )
          ..pushStyle(
            ui.TextStyle(color: color, fontSize: fontSize, fontWeight: weight),
          )
          ..addText(text);

    final paragraph = builder.build();
    paragraph.layout(ui.ParagraphConstraints(width: maxWidth));
    return paragraph;
  }

  Color _getColor(FileInfo item) {
    if (item.isDir) return const Color(0xFF4A90D9);
    switch (item.extension) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
      case 'bmp':
      case 'heic':
        return const Color(0xFF9B59B6);
      case 'mp4':
      case 'mkv':
      case 'avi':
      case 'mov':
      case '3gp':
        return const Color(0xFFE74C3C);
      case 'mp3':
      case 'wav':
      case 'flac':
      case 'aac':
      case 'ogg':
      case 'm4a':
        return const Color(0xFF3498DB);
      case 'pdf':
        return const Color(0xFFE67E22);
      case 'apk':
      case 'xapk':
        return const Color(0xFF2ECC71);
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return const Color(0xFFF39C12);
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return const Color(0xFF1ABC9C);
      case 'xls':
      case 'xlsx':
      case 'csv':
        return const Color(0xFF27AE60);
      case 'db':
      case 'sqlite':
        return const Color(0xFF8E44AD);
      case 'so':
      case 'dex':
      case 'jar':
        return const Color(0xFF7F8C8D);
      default:
        return const Color(0xFF566573);
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return "$bytes B";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KB";
    if (bytes < 1024 * 1024 * 1024) {
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    }
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
  }

  @override
  bool shouldRepaint(covariant _TreemapPainter old) {
    return old.blocks != blocks ||
        old.hoveredIndex != hoveredIndex ||
        old.highlightExtension != highlightExtension;
  }
}
