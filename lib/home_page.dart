import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'file_info.dart';
import 'treemap_widget.dart';
import 'extension_panel.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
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
  bool _showTreemap = false;
  String _scanPath = '/storage/emulated/0';
  late AnimationController _pulseController;
  String? _highlightExtension;
  int _storageFreeBytes = 0;
  int _storageTotalBytes = 0;
  List<FileInfo> _flatFiles = [];
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  final List<Map<String, String>> _scanTargets = [
    {'name': 'Internal Storage', 'path': '/storage/emulated/0'},
    {'name': 'Root /', 'path': '/'},
    {'name': 'System', 'path': '/system'},
    {'name': 'Data', 'path': '/data'},
    {'name': 'sdcard', 'path': '/sdcard'},
    {'name': 'Storage', 'path': '/storage'},
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _checkShizukuStatus();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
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
            SnackBar(
              content: const Text("Shizuku permission granted!"),
              backgroundColor: const Color(0xFF2ECC71),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text("Permission requested. Check Shizuku app."),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          );
        }
        await Future.delayed(const Duration(seconds: 3));
        await _checkShizukuStatus();
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? "Shizuku error"),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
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
              SnackBar(
                content: const Text("Permission required to scan storage"),
                backgroundColor: Colors.orange,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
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
          ? "Scanning $_scanPath with Shizuku..."
          : "Scanning $_scanPath...";
      _files = [];
      _totalFiles = 0;
      _totalDirs = 0;
      _totalSize = 0;
    });

    final stopwatch = Stopwatch()..start();

    try {
      final Uint8List rawBytes = await platform.invokeMethod('scan', {
        'path': _scanPath,
        'useShizuku': _useShizuku,
      });

      setState(() {
        _status =
            "Parsing ${(rawBytes.length / 1024).toStringAsFixed(0)} KB...";
      });
      await Future.delayed(const Duration(milliseconds: 50));

      final flatList = _parseBinaryScanResult(rawBytes);
      final tree = _buildTree(flatList);
      stopwatch.stop();

      int files = 0;
      int dirs = 0;
      int totalSize = 0;
      for (var item in flatList) {
        if (item.isDir) {
          dirs++;
        } else {
          files++;
          totalSize += item.size;
        }
      }

      int freeBytes = 0;
      int totalBytes = 0;
      try {
        final storageInfo = await platform.invokeMethod('getStorageInfo', {
          'path': _scanPath,
        });
        freeBytes = (storageInfo['free'] as num).toInt();
        totalBytes = (storageInfo['total'] as num).toInt();
      } catch (_) {}

      setState(() {
        _files = tree;
        _flatFiles = flatList;
        _isLoading = false;
        _totalFiles = files;
        _totalDirs = dirs;
        _totalSize = totalSize;
        _scanDuration = stopwatch.elapsed;
        _storageFreeBytes = freeBytes;
        _storageTotalBytes = totalBytes;
        _highlightExtension = null;
        _status = "Scan complete";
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

  List<FileInfo> _parseBinaryScanResult(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final List<FileInfo> items = [];
    int offset = 0;

    while (offset + 13 <= bytes.length) {
      final type = data.getUint8(offset);
      offset += 1;
      final size = data.getInt64(offset, Endian.big);
      offset += 8;
      final pathLen = data.getInt32(offset, Endian.big);
      offset += 4;

      if (offset + pathLen > bytes.length) break;

      final path = utf8.decode(bytes.sublist(offset, offset + pathLen));
      offset += pathLen;

      items.add(FileInfo(path: path, size: size, isDir: type == 0));
    }

    return items;
  }

  List<FileInfo> _buildTree(List<FileInfo> flatList) {
    Map<String, FileInfo> nodeMap = {};
    List<FileInfo> roots = [];

    for (var node in flatList) {
      nodeMap[node.path] = node;
    }

    for (var node in flatList) {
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
    if (bytes < 1024 * 1024 * 1024) {
      return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
    }
    return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB";
  }

  void _showScanTargetPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        String customPath = '';
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Select Scan Target',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _useShizuku
                    ? 'Shizuku mode: full filesystem access'
                    : 'Normal mode: limited to user storage',
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
              const SizedBox(height: 16),
              ...(_useShizuku ? _scanTargets : _scanTargets.take(1)).map((
                target,
              ) {
                final isSelected = _scanPath == target['path'];
                return ListTile(
                  leading: Icon(
                    Icons.folder_outlined,
                    color: isSelected
                        ? const Color(0xFF6C63FF)
                        : Colors.white54,
                  ),
                  title: Text(
                    target['name']!,
                    style: TextStyle(
                      color: isSelected
                          ? const Color(0xFF6C63FF)
                          : Colors.white,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    target['path']!,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                  trailing: isSelected
                      ? const Icon(Icons.check_circle, color: Color(0xFF6C63FF))
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () {
                    setState(() {
                      _scanPath = target['path']!;
                    });
                    Navigator.pop(context);
                  },
                );
              }),
              if (_useShizuku) ...[
                const Divider(color: Colors.white12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText: '/custom/path',
                            hintStyle: const TextStyle(color: Colors.white24),
                            filled: true,
                            fillColor: const Color(0xFF2A2A3E),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          onChanged: (v) => customPath = v,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_forward,
                          color: Color(0xFF6C63FF),
                        ),
                        onPressed: () {
                          if (customPath.isNotEmpty) {
                            setState(() {
                              _scanPath = customPath;
                            });
                            Navigator.pop(context);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(
              Icons.account_tree_rounded,
              color: Color(0xFF6C63FF),
              size: 24,
            ),
            SizedBox(width: 8),
            Text(
              "WizTree",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
        actions: [
          if (_files.isNotEmpty)
            IconButton(
              onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
              icon: const Icon(Icons.extension_rounded, color: Colors.white70),
              tooltip: "Extensions",
            ),
          if (_files.isNotEmpty)
            IconButton(
              onPressed: () => setState(() => _showTreemap = !_showTreemap),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  _showTreemap ? Icons.list_rounded : Icons.grid_view_rounded,
                  key: ValueKey(_showTreemap),
                  color: const Color(0xFF6C63FF),
                ),
              ),
              tooltip: _showTreemap ? "List view" : "Treemap view",
            ),
          IconButton(
            onPressed: _showScanTargetPicker,
            icon: const Icon(Icons.folder_open_rounded, color: Colors.white70),
            tooltip: "Scan target",
          ),
          GestureDetector(
            onTap: _shizukuAlive && !_shizukuGranted
                ? _requestShizukuPermission
                : _checkShizukuStatus,
            child: Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _shizukuAlive
                    ? (_shizukuGranted
                          ? const Color(0xFF2ECC71).withValues(alpha: 0.15)
                          : Colors.orange.withValues(alpha: 0.15))
                    : Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _shizukuAlive
                      ? (_shizukuGranted
                            ? const Color(0xFF2ECC71).withValues(alpha: 0.4)
                            : Colors.orange.withValues(alpha: 0.4))
                      : Colors.red.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.security_rounded,
                    size: 14,
                    color: _shizukuAlive
                        ? (_shizukuGranted
                              ? const Color(0xFF2ECC71)
                              : Colors.orange)
                        : Colors.red,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _shizukuAlive
                        ? (_shizukuGranted ? "Root" : "Grant")
                        : "Off",
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _shizukuAlive
                          ? (_shizukuGranted
                                ? const Color(0xFF2ECC71)
                                : Colors.orange)
                          : Colors.red,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildStatusBar(),
          if (_storageTotalBytes > 0 && _files.isNotEmpty) _buildStorageBar(),
          if (!_shizukuAlive) _buildShizukuBanner(),
          if (_isLoading) _buildLoadingIndicator(),
          if (!_isLoading) _buildContent(),
        ],
      ),
      endDrawer: _files.isNotEmpty
          ? ExtensionPanel(
              allFiles: _flatFiles,
              activeExtension: _highlightExtension,
              onExtensionTap: (ext) {
                setState(() => _highlightExtension = ext);
                Navigator.of(context).pop();
              },
            )
          : null,
      floatingActionButton: _isLoading
          ? null
          : FloatingActionButton.extended(
              onPressed: _scanStorage,
              icon: const Icon(Icons.radar_rounded),
              label: const Text(
                "Scan",
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              elevation: 8,
            ),
    );
  }

  Widget _buildStatusBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A2E),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isLoading
                      ? Colors.orange
                      : (_files.isNotEmpty
                            ? const Color(0xFF2ECC71)
                            : Colors.white24),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _status,
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2A3E),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _scanPath.split('/').last.isEmpty
                      ? '/'
                      : _scanPath.split('/').last,
                  style: const TextStyle(fontSize: 11, color: Colors.white38),
                ),
              ),
            ],
          ),
          if (_totalFiles > 0 || _totalDirs > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  _buildStatChip(
                    Icons.folder_outlined,
                    "$_totalDirs",
                    const Color(0xFF4A90D9),
                  ),
                  const SizedBox(width: 8),
                  _buildStatChip(
                    Icons.insert_drive_file_outlined,
                    "$_totalFiles",
                    const Color(0xFF9B59B6),
                  ),
                  const SizedBox(width: 8),
                  _buildStatChip(
                    Icons.storage_rounded,
                    _formatSize(_totalSize),
                    const Color(0xFF2ECC71),
                  ),
                  const Spacer(),
                  Text(
                    "${_scanDuration.inSeconds}s",
                    style: const TextStyle(fontSize: 11, color: Colors.white24),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatChip(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color.withValues(alpha: 0.7)),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildShizukuBanner() {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.orange.withValues(alpha: 0.1),
            Colors.orange.withValues(alpha: 0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Colors.orange,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Shizuku not detected",
                  style: TextStyle(
                    color: Colors.orange,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Text(
                  "Install & start Shizuku for full filesystem access",
                  style: TextStyle(
                    color: Colors.orange.withValues(alpha: 0.7),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _checkShizukuStatus,
            child: const Text("REFRESH", style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageBar() {
    final used = _storageTotalBytes - _storageFreeBytes;
    final pct = _storageTotalBytes > 0 ? used / _storageTotalBytes : 0.0;
    final barColor = pct > 0.9
        ? const Color(0xFFE74C3C)
        : pct > 0.7
        ? Colors.orange
        : const Color(0xFF6C63FF);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E2E),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF2A2A3E)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_formatSize(used)} used of ${_formatSize(_storageTotalBytes)}',
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
              Text(
                '${_formatSize(_storageFreeBytes)} free',
                style: const TextStyle(fontSize: 11, color: Colors.white38),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Container(color: const Color(0xFF2A2A3E)),
                  FractionallySizedBox(
                    widthFactor: pct.clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [barColor, barColor.withValues(alpha: 0.6)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showContextMenu(FileInfo item) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      item.isDir
                          ? Icons.folder_rounded
                          : Icons.insert_drive_file_rounded,
                      color: const Color(0xFF6C63FF),
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            _formatSize(item.size),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white38,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: Color(0xFF2A2A3E)),
              if (!item.isDir) ...[
                ListTile(
                  leading: const Icon(
                    Icons.open_in_new_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Open File',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    try {
                      await platform.invokeMethod('openFile', {
                        'path': item.path,
                      });
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Cannot open: $e'),
                            backgroundColor: Colors.red.shade800,
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
              ListTile(
                leading: const Icon(
                  Icons.folder_open_rounded,
                  color: Colors.white70,
                ),
                title: const Text(
                  'Show in Folder',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  final parentPath = item.path.substring(
                    0,
                    item.path.lastIndexOf('/'),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Path: $parentPath',
                        style: const TextStyle(fontSize: 12),
                      ),
                      backgroundColor: const Color(0xFF2A2A3E),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.info_outline_rounded,
                  color: Colors.white70,
                ),
                title: const Text(
                  'File Properties',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showFileProperties(item);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFE74C3C),
                ),
                title: const Text(
                  'Delete',
                  style: TextStyle(color: Color(0xFFE74C3C), fontSize: 14),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDelete(item);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _showFileProperties(FileInfo item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          item.name,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _propRow('Path', item.path),
            _propRow('Size', _formatSize(item.size)),
            _propRow(
              'Type',
              item.isDir
                  ? 'Directory'
                  : (item.extension.isEmpty ? 'File' : '.${item.extension}'),
            ),
            if (item.isDir)
              _propRow('Children', '${item.children.length} items'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _propRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 60,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(FileInfo item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete?',
          style: TextStyle(color: Color(0xFFE74C3C)),
        ),
        content: Text(
          'Delete "${item.name}"?\n${_formatSize(item.size)}',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await platform.invokeMethod('deleteFile', {
                  'path': item.path,
                  'useShizuku': _useShizuku,
                });
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Deleted'),
                      backgroundColor: Color(0xFF2ECC71),
                    ),
                  );
                  _scanStorage();
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Delete failed: $e'),
                      backgroundColor: Colors.red.shade800,
                    ),
                  );
                }
              }
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFFE74C3C)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingIndicator() {
    return Expanded(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Opacity(
                  opacity: 0.3 + (_pulseController.value * 0.7),
                  child: child,
                );
              },
              child: const Icon(
                Icons.radar_rounded,
                size: 64,
                color: Color(0xFF6C63FF),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              "Scanning filesystem...",
              style: TextStyle(color: Colors.white54, fontSize: 14),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 200,
              child: LinearProgressIndicator(
                backgroundColor: const Color(0xFF2A2A3E),
                color: const Color(0xFF6C63FF),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_files.isEmpty) {
      return Expanded(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.folder_open_rounded,
                size: 80,
                color: Colors.white.withValues(alpha: 0.08),
              ),
              const SizedBox(height: 16),
              const Text(
                "Tap Scan to analyze storage",
                style: TextStyle(color: Colors.white38, fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                _useShizuku ? "Root access enabled" : "Normal mode",
                style: const TextStyle(color: Colors.white24, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    if (_showTreemap) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: TreemapWidget(
            items: _files,
            totalSize: _totalSize,
            highlightExtension: _highlightExtension,
            freeSpaceBytes: _storageFreeBytes,
            onTap: (item) {
              if (item.isDir && item.children.isNotEmpty) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => _FolderDetailPage(
                      folder: item,
                      formatSize: _formatSize,
                    ),
                  ),
                );
              }
            },
            onLongPress: (item) => _showContextMenu(item),
          ),
        ),
      );
    }

    return Expanded(
      child: ListView.builder(
        itemCount: _files.length,
        physics: const BouncingScrollPhysics(),
        itemBuilder: (context, index) =>
            _FileTreeItem(node: _files[index], totalSize: _totalSize),
      ),
    );
  }
}

class _FileTreeItem extends StatelessWidget {
  final FileInfo node;
  final int depth;
  final int totalSize;

  const _FileTreeItem({required this.node, this.depth = 0, this.totalSize = 0});

  @override
  Widget build(BuildContext context) {
    final pct = totalSize > 0 ? (node.size / totalSize * 100) : 0.0;

    if (!node.isDir) {
      return Container(
        margin: EdgeInsets.only(
          left: depth * 12.0,
          right: 4,
          top: 1,
          bottom: 1,
        ),
        child: ListTile(
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: _getFileColor(node.name).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              _getFileIcon(node.name),
              size: 16,
              color: _getFileColor(node.name),
            ),
          ),
          title: Text(
            node.name,
            style: const TextStyle(fontSize: 13, color: Colors.white),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatSize(node.size),
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white54,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (pct > 0.1)
                Text(
                  "${pct.toStringAsFixed(1)}%",
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.3),
                  ),
                ),
            ],
          ),
          dense: true,
          visualDensity: VisualDensity.compact,
        ),
      );
    }

    return Container(
      margin: EdgeInsets.only(left: depth * 12.0),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFF4A90D9).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.folder_rounded,
              color: Color(0xFFFFB74D),
              size: 16,
            ),
          ),
          title: Text(
            node.name,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Row(
            children: [
              Text(
                "${node.children.length} items",
                style: const TextStyle(fontSize: 11, color: Colors.white38),
              ),
              if (pct > 0.1) ...[
                const SizedBox(width: 6),
                Container(
                  width: 40,
                  height: 3,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A2A3E),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (pct / 100).clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF6C63FF),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          trailing: Text(
            _formatSize(node.size),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF6C63FF),
            ),
          ),
          children: node.children
              .map(
                (child) => _FileTreeItem(
                  node: child,
                  depth: depth + 1,
                  totalSize: totalSize,
                ),
              )
              .toList(),
        ),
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
      case 'heic':
        return Icons.image_rounded;
      case 'mp4':
      case 'mkv':
      case 'avi':
      case 'mov':
      case '3gp':
        return Icons.movie_rounded;
      case 'mp3':
      case 'wav':
      case 'flac':
      case 'aac':
      case 'ogg':
      case 'm4a':
        return Icons.audiotrack_rounded;
      case 'pdf':
        return Icons.picture_as_pdf_rounded;
      case 'apk':
      case 'xapk':
        return Icons.android_rounded;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return Icons.archive_rounded;
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
        return Icons.description_rounded;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart_rounded;
      case 'db':
      case 'sqlite':
        return Icons.storage_rounded;
      case 'so':
      case 'dex':
      case 'jar':
        return Icons.memory_rounded;
      default:
        return Icons.insert_drive_file_rounded;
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
      case 'heic':
        return const Color(0xFF9B59B6);
      case 'mp4':
      case 'mkv':
      case 'avi':
      case 'mov':
        return const Color(0xFFE74C3C);
      case 'mp3':
      case 'wav':
      case 'flac':
      case 'aac':
        return const Color(0xFF3498DB);
      case 'pdf':
        return const Color(0xFFE67E22);
      case 'apk':
      case 'xapk':
        return const Color(0xFF2ECC71);
      case 'zip':
      case 'rar':
      case '7z':
        return const Color(0xFFF39C12);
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

class _FolderDetailPage extends StatelessWidget {
  final FileInfo folder;
  final String Function(int) formatSize;

  const _FolderDetailPage({required this.folder, required this.formatSize});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(folder.name, style: const TextStyle(fontSize: 16)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: const Color(0xFF1A1A2E),
            child: Row(
              children: [
                Text(
                  formatSize(folder.size),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF6C63FF),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  "${folder.children.length} items",
                  style: const TextStyle(color: Colors.white38),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 200,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TreemapWidget(
                items: folder.children,
                totalSize: folder.size,
                onTap: (item) {
                  if (item.isDir && item.children.isNotEmpty) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => _FolderDetailPage(
                          folder: item,
                          formatSize: formatSize,
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: folder.children.length,
              physics: const BouncingScrollPhysics(),
              itemBuilder: (context, index) {
                final child = folder.children[index];
                return ListTile(
                  leading: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: child.isDir
                          ? const Color(0xFF4A90D9).withValues(alpha: 0.15)
                          : const Color(0xFF566573).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      child.isDir
                          ? Icons.folder_rounded
                          : Icons.insert_drive_file_rounded,
                      size: 16,
                      color: child.isDir
                          ? const Color(0xFFFFB74D)
                          : Colors.white54,
                    ),
                  ),
                  title: Text(
                    child.name,
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    formatSize(child.size),
                    style: TextStyle(
                      fontSize: 12,
                      color: child.isDir
                          ? const Color(0xFF6C63FF)
                          : Colors.white54,
                      fontWeight: child.isDir
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  onTap: child.isDir && child.children.isNotEmpty
                      ? () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => _FolderDetailPage(
                              folder: child,
                              formatSize: formatSize,
                            ),
                          ),
                        )
                      : null,
                  dense: true,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
