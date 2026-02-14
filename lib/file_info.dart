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

  String get name => path.split('/').last.isEmpty ? path : path.split('/').last;

  void calculateSize() {
    if (!isDir) return;
    int sum = 0;
    for (var child in children) {
      if (child.isDir) child.calculateSize();
      sum += child.size;
    }
    size = sum;
  }
}
