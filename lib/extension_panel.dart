import 'package:flutter/material.dart';
import 'file_info.dart';

class ExtensionPanel extends StatelessWidget {
  final List<FileInfo> allFiles;
  final String? activeExtension;
  final Function(String?) onExtensionTap;

  const ExtensionPanel({
    super.key,
    required this.allFiles,
    required this.activeExtension,
    required this.onExtensionTap,
  });

  @override
  Widget build(BuildContext context) {
    final extMap = <String, _ExtInfo>{};
    for (var f in allFiles) {
      if (f.isDir) continue;
      final ext = f.extension.isEmpty ? '(no ext)' : '.${f.extension}';
      extMap.putIfAbsent(ext, () => _ExtInfo());
      extMap[ext]!.count++;
      extMap[ext]!.totalSize += f.size;
    }

    final sorted = extMap.entries.toList()
      ..sort((a, b) => b.value.totalSize.compareTo(a.value.totalSize));

    return Container(
      width: 280,
      color: const Color(0xFF1A1A2E),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 48, 8, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF2A2A3E))),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.extension_rounded,
                  color: Color(0xFF6C63FF),
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Extensions',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (activeExtension != null)
                  IconButton(
                    icon: const Icon(
                      Icons.clear_rounded,
                      color: Colors.white38,
                      size: 18,
                    ),
                    onPressed: () => onExtensionTap(null),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: sorted.length,
              physics: const BouncingScrollPhysics(),
              itemBuilder: (context, index) {
                final entry = sorted[index];
                final isActive = activeExtension == entry.key;
                final color = _getExtColor(entry.key);
                final pct = allFiles.fold<int>(
                  0,
                  (s, f) => s + (f.isDir ? 0 : f.size),
                );
                final percentage = pct > 0
                    ? (entry.value.totalSize / pct * 100)
                    : 0.0;

                return Material(
                  color: isActive
                      ? const Color(0xFF6C63FF).withValues(alpha: 0.15)
                      : Colors.transparent,
                  child: InkWell(
                    onTap: () => onExtensionTap(isActive ? null : entry.key),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.key,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isActive
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: isActive
                                        ? const Color(0xFF6C63FF)
                                        : Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Text(
                                      '${entry.value.count} files',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Colors.white38,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${percentage.toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: color.withValues(alpha: 0.7),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _formatSize(entry.value.totalSize),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Color _getExtColor(String ext) {
    final e = ext.replaceFirst('.', '').toLowerCase();
    switch (e) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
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
      case 'apk':
      case 'xapk':
        return const Color(0xFF2ECC71);
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return const Color(0xFFF39C12);
      case 'pdf':
        return const Color(0xFFE67E22);
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return const Color(0xFF1ABC9C);
      default:
        return const Color(0xFF566573);
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return "$bytes B";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KB";
    if (bytes < 1024 * 1024 * 1024)
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
  }
}

class _ExtInfo {
  int count = 0;
  int totalSize = 0;
}
