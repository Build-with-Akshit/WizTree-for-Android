import 'package:flutter/material.dart';
import 'file_info.dart';

class TreemapWidget extends StatelessWidget {
  final List<FileInfo> items;
  final int totalSize;
  final Function(FileInfo)? onTap;

  const TreemapWidget({
    super.key,
    required this.items,
    required this.totalSize,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty || totalSize == 0) {
      return const Center(
        child: Text(
          'No data to display',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    final sorted = List<FileInfo>.from(items)
      ..sort((a, b) => b.size.compareTo(a.size));

    final top = sorted.take(30).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final rects = _squarify(
          top,
          Rect.fromLTWH(0, 0, constraints.maxWidth, constraints.maxHeight),
          totalSize,
        );
        return Stack(
          children: List.generate(rects.length, (i) {
            final rect = rects[i];
            final item = top[i];
            final color = _getColor(item);
            return Positioned(
              left: rect.left,
              top: rect.top,
              width: rect.width,
              height: rect.height,
              child: GestureDetector(
                onTap: () => onTap?.call(item),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: color.withValues(alpha: 0.3),
                      width: 0.5,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: rect.width > 60 && rect.height > 30
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (rect.height > 45)
                                  Text(
                                    _formatSize(item.size),
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.7,
                                      ),
                                      fontSize: 10,
                                    ),
                                  ),
                              ],
                            )
                          : rect.width > 30
                          ? Center(
                              child: Icon(
                                item.isDir
                                    ? Icons.folder
                                    : Icons.insert_drive_file,
                                color: Colors.white54,
                                size: 12,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }

  List<Rect> _squarify(List<FileInfo> items, Rect bounds, int total) {
    if (items.isEmpty || total == 0) return [];

    List<Rect> rects = [];
    double x = bounds.left;
    double y = bounds.top;
    double w = bounds.width;
    double h = bounds.height;

    for (var item in items) {
      double fraction = item.size / total;
      if (fraction <= 0) continue;

      double area = w * h * fraction;

      if (w >= h) {
        double itemW = area / h;
        if (itemW > w) itemW = w;
        rects.add(Rect.fromLTWH(x, y, itemW, h));
        x += itemW;
        w -= itemW;
      } else {
        double itemH = area / w;
        if (itemH > h) itemH = h;
        rects.add(Rect.fromLTWH(x, y, w, itemH));
        y += itemH;
        h -= itemH;
      }
    }

    return rects;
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
}
