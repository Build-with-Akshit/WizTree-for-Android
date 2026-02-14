import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'file_info.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const platform = MethodChannel('com.example.wiztree_android/fs');
  List<FileInfo> _files = [];
  bool _isLoading = false;
  String _status = "Ready to scan";
  bool _shizukuAlive = false;
  bool _shizukuGranted = false;
  bool _useShizuku = false;
  int _totalFiles = 0;
  int _totalDirs = 0;
  int _totalSize = 0;
  Duration _scanDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _checkShizukuStatus();
  }

  Future<void> _checkShizukuStatus() async {
    try {
      final result = await platform.invokeMethod('checkShizuku');
      setState(() {
        _shizukuAlive = result['alive'] ?? false;
        _shizukuGranted = result['granted'] ?? false;
        _useShizuku = _shizukuAlive && _shizukuGranted;
      });
    } catch (e) {
      setState(() {
        _shizukuAlive = false;
        _shizukuGranted = false;
      });
    }
  }

  Future<void> _requestShizukuPermission() async {
    try {
      final result = await platform.invokeMethod('requestShizukuPermission');
      if (result == true) {
        setState(() {
          _shizukuGranted = true;
          _useShizuku = true;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Shizuku permission granted!")),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Permission requested. Check Shizuku app."),
            ),
          );
        }
        await Future.delayed(const Duration(seconds: 3));
        await _checkShizukuStatus();
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message ?? "Shizuku error")));
      }
    }
  }

  Future<void> _scanStorage() async {
    if (!_useShizuku) {
      var status = await Permission.manageExternalStorage.status;
      if (!status.isGranted) {
        status = await Permission.manageExternalStorage.request();
        if (!status.isGranted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text("Permission required to scan storage"),
              ),
            );
          }
          return;
        }
      }
    }

    setState(() {
      _isLoading = true;
      _status = _useShizuku
          ? "Scanning entire filesystem with Shizuku..."
          : "Scanning /storage/emulated/0...";
      _files = [];
      _totalFiles = 0;
      _totalDirs = 0;
      _totalSize = 0;
    });

    final stopwatch = Stopwatch()..start();

    try {
      final String scanPath = _useShizuku ? "/" : "/storage/emulated/0";
      final List<dynamic> result = await platform.invokeMethod('scan', {
        'path': scanPath,
        'useShizuku': _useShizuku,
      });

      setState(() {
        _status = "Processing ${result.length} entries...";
      });
      await Future.delayed(const Duration(milliseconds: 50));

      final tree = _processFiles(result);
      stopwatch.stop();

      int files = 0;
      int dirs = 0;
      int totalSize = 0;
      for (var item in result) {
        if (item['isDir'] == true) {
          dirs++;
        } else {
          files++;
          totalSize += (item['size'] as num).toInt();
        }
      }

      setState(() {
        _files = tree;
        _isLoading = false;
        _totalFiles = files;
        _totalDirs = dirs;
        _totalSize = totalSize;
        _scanDuration = stopwatch.elapsed;
        _status = "Scan complete.";
      });
    } on PlatformException catch (e) {
      stopwatch.stop();
      setState(() {
        _isLoading = false;
        _status = "Error: ${e.message}";
      });
    } catch (e) {
      stopwatch.stop();
      setState(() {
        _isLoading = false;
        _status = "Error: $e";
      });
    }
  }

  List<FileInfo> _processFiles(List<dynamic> scannerResult) {
    Map<String, FileInfo> nodeMap = {};
    List<FileInfo> roots = [];

    for (var item in scannerResult) {
      final fileInfo = FileInfo.fromMap(item);
      nodeMap[fileInfo.path] = fileInfo;
    }

    for (var node in nodeMap.values) {
      String path = node.path;
      int lastSlash = path.lastIndexOf('/');
      if (lastSlash <= 0) {
        roots.add(node);
        continue;
      }

      String parentPath = path.substring(0, lastSlash);
      if (parentPath.isEmpty) parentPath = "/";

      if (nodeMap.containsKey(parentPath)) {
        nodeMap[parentPath]!.children.add(node);
      } else {
        roots.add(node);
      }
    }

    for (var root in roots) {
      root.calculateSize();
    }

    _sortTree(roots);
    return roots;
  }

  void _sortTree(List<FileInfo> nodes) {
    nodes.sort((a, b) => b.size.compareTo(a.size));
    for (var node in nodes) {
      if (node.isDir) {
        _sortTree(node.children);
      }
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return "$bytes B";
    if (bytes < 1024 * 1024) return "${(bytes / 1024).toStringAsFixed(1)} KB";
    if (bytes < 1024 * 1024 * 1024)
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("WizTree Android"),
        actions: [
          IconButton(
            onPressed: _checkShizukuStatus,
            icon: Icon(
              Icons.security,
              color: _shizukuAlive
                  ? (_shizukuGranted ? Colors.green : Colors.orange)
                  : Colors.red,
            ),
            tooltip: _shizukuAlive
                ? (_shizukuGranted
                      ? "Shizuku: Active"
                      : "Shizuku: Tap to grant")
                : "Shizuku: Not running",
          ),
        ],
      ),
      body: Column(
        children: [
          // Status bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _status,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    if (_useShizuku)
                      Chip(
                        label: const Text(
                          "Shizuku",
                          style: TextStyle(fontSize: 11),
                        ),
                        backgroundColor: Colors.green.shade100,
                        padding: EdgeInsets.zero,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      )
                    else
                      Chip(
                        label: const Text(
                          "Normal",
                          style: TextStyle(fontSize: 11),
                        ),
                        backgroundColor: Colors.blue.shade100,
                        padding: EdgeInsets.zero,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
                if (_totalFiles > 0 || _totalDirs > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      "$_totalDirs folders, $_totalFiles files, ${_formatSize(_totalSize)} total | ${_scanDuration.inSeconds}s",
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: Colors.grey),
                    ),
                  ),
              ],
            ),
          ),

          // Shizuku banner if not connected
          if (!_shizukuAlive)
            MaterialBanner(
              content: const Text(
                "Shizuku not detected. Install & start Shizuku for full filesystem access.",
              ),
              leading: const Icon(Icons.info_outline, color: Colors.orange),
              actions: [
                TextButton(
                  onPressed: _checkShizukuStatus,
                  child: const Text("REFRESH"),
                ),
              ],
            )
          else if (!_shizukuGranted)
            MaterialBanner(
              content: const Text(
                "Shizuku is running. Grant permission to enable root-level scanning.",
              ),
              leading: const Icon(Icons.lock_open, color: Colors.green),
              actions: [
                TextButton(
                  onPressed: _requestShizukuPermission,
                  child: const Text("GRANT"),
                ),
              ],
            ),

          // Loading indicator
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text("Scanning filesystem..."),
                ],
              ),
            ),

          // File tree
          if (!_isLoading)
            Expanded(
              child: _files.isEmpty
                  ? const Center(child: Text("Tap the scan button to start"))
                  : ListView.builder(
                      itemCount: _files.length,
                      itemBuilder: (context, index) =>
                          FileTreeItem(node: _files[index]),
                    ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isLoading ? null : _scanStorage,
        icon: const Icon(Icons.radar),
        label: const Text("Scan"),
      ),
    );
  }
}

class FileTreeItem extends StatelessWidget {
  final FileInfo node;
  final int depth;

  const FileTreeItem({super.key, required this.node, this.depth = 0});

  @override
  Widget build(BuildContext context) {
    if (!node.isDir) {
      return Padding(
        padding: EdgeInsets.only(left: depth * 16.0),
        child: ListTile(
          leading: Icon(
            _getFileIcon(node.name),
            size: 20,
            color: _getFileColor(node.name),
          ),
          title: Text(node.name, style: const TextStyle(fontSize: 13)),
          trailing: Text(
            _formatSize(node.size),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          dense: true,
          visualDensity: VisualDensity.compact,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: depth * 16.0),
      child: ExpansionTile(
        leading: const Icon(Icons.folder, color: Colors.amber, size: 20),
        title: Text(
          node.name,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
          "${node.children.length} items",
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
        trailing: Text(
          _formatSize(node.size),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        ),
        children: node.children
            .map((child) => FileTreeItem(node: child, depth: depth + 1))
            .toList(),
      ),
    );
  }

  IconData _getFileIcon(String name) {
    final ext = name.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
      case 'bmp':
        return Icons.image;
      case 'mp4':
      case 'mkv':
      case 'avi':
      case 'mov':
        return Icons.movie;
      case 'mp3':
      case 'wav':
      case 'flac':
      case 'aac':
      case 'ogg':
        return Icons.audiotrack;
      case 'pdf':
        return Icons.picture_as_pdf;
      case 'apk':
        return Icons.android;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Icons.archive;
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return Icons.description;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart;
      case 'db':
      case 'sqlite':
        return Icons.storage;
      default:
        return Icons.insert_drive_file;
    }
  }

  Color _getFileColor(String name) {
    final ext = name.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'gif':
      case 'webp':
        return Colors.purple;
      case 'mp4':
      case 'mkv':
      case 'avi':
        return Colors.red;
      case 'mp3':
      case 'wav':
      case 'flac':
        return Colors.blue;
      case 'pdf':
        return Colors.redAccent;
      case 'apk':
        return Colors.green;
      case 'zip':
      case 'rar':
      case '7z':
        return Colors.orange;
      default:
        return Colors.grey;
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
