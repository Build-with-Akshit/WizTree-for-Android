class FileInfo {
  final String path;
  int size;
  final bool isDir;
  List<FileInfo> children;

  FileInfo({
    required this.path,
    required this.size,
    required this.isDir,
    List<FileInfo>? children,
  }) : children = children ?? [];

  factory FileInfo.fromMap(Map<dynamic, dynamic> map) {
    return FileInfo(
      path: map['path'] as String,
      size: (map['size'] as num).toInt(),
      isDir: map['isDir'] as bool,
    );
  }

  String get name {
    final last = path.split('/').last;
    return last.isEmpty ? path : last;
  }

  String get extension {
    if (isDir) return '';
    final parts = name.split('.');
    return parts.length > 1 ? parts.last.toLowerCase() : '';
  }

  double get percentage {
    return 0;
  }

  void calculateSize() {
    if (!isDir) return;
    int sum = 0;
    for (var child in children) {
      if (child.isDir) child.calculateSize();
      sum += child.size;
    }
    size = sum;
  }

  double percentageOf(int totalSize) {
    if (totalSize == 0) return 0;
    return (size / totalSize) * 100;
  }
}
