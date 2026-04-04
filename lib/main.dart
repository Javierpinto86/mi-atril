import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MiAtrilApp());

class AppPalette {
  static const night = Color(0xFF111318);
  static const slate = Color(0xFF4A5568);
  static const steel = Color(0xFF6E7C91);
  static const sand = Color(0xFFF4F5F7);
  static const paper = Color(0xFFFFFFFF);
  static const mist = Color(0xFFE7EBF0);
  static const chip = Color(0xFFF1F4F8);
}

class MiAtrilApp extends StatelessWidget {
  const MiAtrilApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi Atril',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppPalette.steel,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: AppPalette.sand,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          elevation: 0,
          color: AppPalette.paper,
          margin: EdgeInsets.zero,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppPalette.paper,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: AppPalette.paper,
          indicatorColor: AppPalette.chip,
          surfaceTintColor: Colors.transparent,
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: AppPalette.paper,
          selectedColor: AppPalette.chip,
          secondarySelectedColor: AppPalette.chip,
          side: const BorderSide(color: AppPalette.mist),
          labelStyle: const TextStyle(color: AppPalette.night),
          secondaryLabelStyle: const TextStyle(color: AppPalette.night),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: AppPalette.night,
          foregroundColor: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppPalette.sand,
          foregroundColor: AppPalette.night,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: const LibraryHomeScreen(),
    );
  }
}

class LibraryHomeScreen extends StatefulWidget {
  const LibraryHomeScreen({super.key});

  @override
  State<LibraryHomeScreen> createState() => _LibraryHomeScreenState();
}

class _LibraryHomeScreenState extends State<LibraryHomeScreen> {
  static const _storageKey = 'mi_atril_library_v2';
  static const _shareChannel = MethodChannel('mi_atril/incoming_share');
  static const _libraryFolderName = 'MiAtril';
  static const _legacyLibraryFolderName = 'partituras';
  static const _androidPublicBaseFolderName = 'Download';

  final _searchController = TextEditingController();
  final _pageController = PageController();
  LibraryData _data = LibraryData.initial();
  bool _loading = true;
  bool _showLaunchSplash = true;
  bool _splashVisible = true;
  int _tabIndex = 0;
  String _selectedCategory = 'Todas';
  Directory? _libraryDirectory;

  @override
  void initState() {
    super.initState();
    _shareChannel.setMethodCallHandler(_handlePlatformCall);
    _scheduleLaunchSplash();
    _loadData();
  }

  @override
  void dispose() {
    _shareChannel.setMethodCallHandler(null);
    _searchController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _setTabIndex(int index) {
    if (_tabIndex == index) {
      return;
    }
    setState(() => _tabIndex = index);
  }

  void _scheduleLaunchSplash() {
    Future<void>.delayed(const Duration(milliseconds: 1050), () {
      if (!mounted) return;
      setState(() => _splashVisible = false);
    });
    Future<void>.delayed(const Duration(milliseconds: 1450), () {
      if (!mounted) return;
      setState(() => _showLaunchSplash = false);
    });
  }

  Future<void> _loadData() async {
    _libraryDirectory = await _ensureLibraryDirectory();
    final prefs = await SharedPreferences.getInstance();
    final rawJson = prefs.getString(_storageKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      _data = LibraryData.fromMap(jsonDecode(rawJson) as Map<String, dynamic>);
      final migratedData = _migrateManagedScorePaths(_data);
      if (migratedData != null) {
        _data = migratedData;
        await _saveData();
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
    await _consumeInitialSharedFile();
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_data.toMap()));
  }

  Future<SheetScore?> _showScoreEditor({
    SheetScore? score,
    String? initialFilePath,
    String? initialTitle,
  }) async {
    final result = await Navigator.of(context).push<SheetScore>(
      MaterialPageRoute(
        builder: (_) => ScoreEditorScreen(
          score: score,
          categories: _data.categories,
          folderPaths: _data.folderPaths,
          existingTitles: _data.scores.map((item) => item.title).toList(),
          initialFilePath: initialFilePath,
          initialTitle: initialTitle,
          libraryPathHint: _libraryDirectory?.path,
        ),
      ),
    );
    if (result == null) return null;
    return _normalizeScoreFile(result);
  }

  Future<void> _persistScore({
    required SheetScore score,
    SheetScore? previousScore,
  }) async {
    setState(() {
      final index = _data.scores.indexWhere((item) => item.id == score.id);
      if (index >= 0) {
        _data.scores[index] = score;
      } else {
        _data.scores.add(score);
      }
      _data.ensureCategory(score.category);
      _data.ensureFolder(score.folderPath);
    });
    if (previousScore?.filePath != null &&
        previousScore!.filePath != score.filePath) {
      await _deleteManagedFileIfUnused(
        previousScore.filePath,
        excludingScoreId: previousScore.id,
      );
    }
    await _saveData();
  }

  Future<void> _openScoreEditor({
    SheetScore? score,
    String? initialFilePath,
    String? initialTitle,
  }) async {
    final normalizedResult = await _showScoreEditor(
      score: score,
      initialFilePath: initialFilePath,
      initialTitle: initialTitle,
    );
    if (normalizedResult == null) return;
    await _persistScore(score: normalizedResult, previousScore: score);
  }

  Future<void> _openScoreDetail(SheetScore score) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScoreDetailScreen(
          score: score,
          onEdit: (currentScore) => _showScoreEditor(score: currentScore),
          onDelete: _deleteScore,
          onUpdate: (updatedScore) => _persistScore(
            score: updatedScore,
            previousScore: score,
          ),
        ),
      ),
    );
  }

  Future<bool> _deleteScore(SheetScore score) async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Eliminar partitura'),
            content: Text('Se borrara "${score.title}" de tu biblioteca.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Eliminar'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return false;
    setState(() {
      _data.scores.removeWhere((item) => item.id == score.id);
      for (final playlist in _data.playlists) {
        playlist.scoreIds.remove(score.id);
      }
    });
    await _deleteManagedFileIfUnused(score.filePath, excludingScoreId: score.id);
    await _saveData();
    return true;
  }

  Future<void> _handlePlatformCall(MethodCall call) async {
    if (call.method != 'sharedFileReceived') return;
    final payload = SharedScoreImport.tryParse(call.arguments);
    if (payload == null) return;
    await _openScoreEditor(
      initialFilePath: payload.path,
      initialTitle: payload.suggestedTitle,
    );
  }

  Future<void> _consumeInitialSharedFile() async {
    final payload = SharedScoreImport.tryParse(
      await _shareChannel.invokeMethod<Map<dynamic, dynamic>?>('getInitialSharedFile'),
    );
    if (payload == null || !mounted) return;
    await _openScoreEditor(
      initialFilePath: payload.path,
      initialTitle: payload.suggestedTitle,
    );
  }

  Future<Directory> _ensureLibraryDirectory() async {
    final directory = await _resolveManagedLibraryDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    for (final legacyDirectory in await _legacyLibraryDirectories()) {
      if (legacyDirectory.path == directory.path) {
        continue;
      }
      if (await legacyDirectory.exists()) {
        await _migrateLegacyLibraryFiles(legacyDirectory, directory);
      }
    }
    return directory;
  }

  Future<Directory> _resolveManagedLibraryDirectory() async {
    if (Platform.isAndroid) {
      final externalDirectory = await getExternalStorageDirectory();
      final publicDirectory =
          _deriveAndroidPublicLibraryDirectory(externalDirectory?.path);
      if (publicDirectory != null) {
        return publicDirectory;
      }
    }

    final docsDirectory = await getApplicationDocumentsDirectory();
    return Directory(
      '${docsDirectory.path}${Platform.pathSeparator}$_libraryFolderName',
    );
  }

  Directory? _deriveAndroidPublicLibraryDirectory(String? externalPath) {
    if (externalPath == null || externalPath.isEmpty) {
      return null;
    }

    final androidMarker =
        '${Platform.pathSeparator}Android${Platform.pathSeparator}';
    final markerIndex = externalPath.indexOf(androidMarker);
    if (markerIndex <= 0) {
      return null;
    }

    final sharedRoot = externalPath.substring(0, markerIndex);
    return Directory(
      '$sharedRoot${Platform.pathSeparator}$_androidPublicBaseFolderName'
      '${Platform.pathSeparator}$_libraryFolderName',
    );
  }

  Future<List<Directory>> _legacyLibraryDirectories() async {
    final docsDirectory = await getApplicationDocumentsDirectory();
    final directories = <Directory>[
      Directory(
        '${docsDirectory.path}${Platform.pathSeparator}$_legacyLibraryFolderName',
      ),
      Directory(
        '${docsDirectory.path}${Platform.pathSeparator}$_libraryFolderName',
      ),
    ];

    if (Platform.isAndroid) {
      final externalDirectory = await getExternalStorageDirectory();
      if (externalDirectory != null) {
        directories.add(
          Directory(
            '${externalDirectory.path}${Platform.pathSeparator}$_libraryFolderName',
          ),
        );
      }
    }

    final uniquePaths = <String>{};
    return directories.where((directory) => uniquePaths.add(directory.path)).toList();
  }

  Future<void> _migrateLegacyLibraryFiles(
    Directory legacyDirectory,
    Directory currentDirectory,
  ) async {
    await for (final entity in legacyDirectory.list()) {
      if (entity is! File) {
        continue;
      }
      final targetPath =
          '${currentDirectory.path}${Platform.pathSeparator}${entity.uri.pathSegments.last}';
      final targetFile = File(targetPath);
      if (!await targetFile.exists()) {
        await entity.copy(targetPath);
      }
    }
  }

  LibraryData? _migrateManagedScorePaths(LibraryData data) {
    final directory = _libraryDirectory;
    if (directory == null) {
      return null;
    }

    var changed = false;
    final migratedScores = data.scores.map((score) {
      final currentFileName = score.filePath.split(Platform.pathSeparator).last;
      final isLegacyInternalPath = score.filePath.contains(
        '${Platform.pathSeparator}$_legacyLibraryFolderName${Platform.pathSeparator}',
      );
      final isOldManagedPath = score.filePath.contains(
        '${Platform.pathSeparator}$_libraryFolderName${Platform.pathSeparator}',
      ) &&
          !score.filePath.startsWith(directory.path);

      if (!isLegacyInternalPath && !isOldManagedPath) {
        return score;
      }

      changed = true;
      return score.copyWith(
        filePath: '${directory.path}${Platform.pathSeparator}$currentFileName',
      );
    }).toList();

    if (!changed) {
      return null;
    }
    return data.copyWith(scores: migratedScores);
  }

  Future<SheetScore?> _normalizeScoreFile(
    SheetScore score,
  ) async {
    final normalizedPath = await _importFileToLibrary(
      score.filePath,
      scoreId: score.id,
    );
    if (normalizedPath == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo importar el archivo a la biblioteca local.'),
          ),
        );
      }
      return null;
    }
    return score.copyWith(filePath: normalizedPath);
  }

  Future<String?> _importFileToLibrary(
    String sourcePath, {
    required String scoreId,
  }) async {
    final trimmedPath = sourcePath.trim();
    if (trimmedPath.isEmpty) return '';

    final directory = _libraryDirectory ?? await _ensureLibraryDirectory();
    _libraryDirectory = directory;
    if (_isManagedLibraryPath(trimmedPath)) {
      return trimmedPath;
    }

    final sourceFile = File(trimmedPath);
    if (!await sourceFile.exists()) return null;

    final extension = _fileExtension(trimmedPath);
    final safeName = _sanitizeFileSegment(_basenameWithoutExtension(trimmedPath));
    final fileName = '${scoreId}_$safeName$extension';
    final targetPath = '${directory.path}${Platform.pathSeparator}$fileName';
    final targetFile = File(targetPath);

    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }

    await sourceFile.copy(targetPath);
    return targetPath;
  }

  Future<void> _deleteManagedFileIfUnused(
    String path, {
    required String excludingScoreId,
  }) async {
    if (!_isManagedLibraryPath(path)) return;
    final isStillUsed = _data.scores.any(
      (score) => score.id != excludingScoreId && score.filePath == path,
    );
    if (isStillUsed) return;

    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  bool _isManagedLibraryPath(String path) {
    final directory = _libraryDirectory;
    return directory != null && path.startsWith(directory.path);
  }

  Future<void> _openCategoryManager() async {
    final result = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => CategoryManagerScreen(categories: _data.categories),
      ),
    );
    if (result == null) return;
    setState(() {
      _data = _data.copyWith(categories: result);
      if (!_data.categories.contains(_selectedCategory) &&
          _selectedCategory != 'Todas') {
        _selectedCategory = 'Todas';
      }
    });
    await _saveData();
  }

  Future<void> _openFolderManager() async {
    final result = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => FolderManagerScreen(folderPaths: _data.folderPaths),
      ),
    );
    if (result == null) return;
    setState(() {
      _data = _data.copyWith(folderPaths: result);
    });
    await _saveData();
  }

  Future<void> _openPlaylistEditor({PlaylistModel? playlist}) async {
    final result = await Navigator.of(context).push<PlaylistModel>(
      MaterialPageRoute(
        builder: (_) => PlaylistEditorScreen(
          playlist: playlist,
          scores: _data.scores,
        ),
      ),
    );
    if (result == null) return;
    setState(() {
      final index = _data.playlists.indexWhere((item) => item.id == result.id);
      if (index >= 0) {
        _data.playlists[index] = result;
      } else {
        _data.playlists.add(result);
      }
    });
    await _saveData();
  }

  Future<void> _deletePlaylist(PlaylistModel playlist) async {
    setState(() => _data.playlists.removeWhere((item) => item.id == playlist.id));
    await _saveData();
  }

  List<SheetScore> get _filteredScores {
    final query = _searchController.text.trim().toLowerCase();
    return _data.scores.where((score) {
      final matchesCategory =
          _selectedCategory == 'Todas' || score.category == _selectedCategory;
      final matchesQuery = query.isEmpty ||
          score.title.toLowerCase().contains(query) ||
          score.composer.toLowerCase().contains(query) ||
          score.folderPath.toLowerCase().contains(query) ||
          score.notes.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isCompactHeight =
        mediaQuery.orientation == Orientation.landscape ||
        mediaQuery.size.height < 700;
    final fabLabel = _tabIndex == 1
        ? 'Añadir carpeta'
        : _tabIndex == 2
            ? 'Playlist'
            : 'Partitura';
    final scaffold = Scaffold(
      appBar: AppBar(
        title: const Text(
          'Mi Atril',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButton: _loading
          ? null
          : isCompactHeight
              ? FloatingActionButton(
                  onPressed: () {
                    if (_tabIndex == 1) {
                      _openFolderManager();
                    } else if (_tabIndex == 2) {
                      _openPlaylistEditor();
                    } else {
                      _openScoreEditor();
                    }
                  },
                  tooltip: fabLabel,
                  child: Icon(
                    _tabIndex == 1
                        ? Icons.create_new_folder_outlined
                        : _tabIndex == 2
                            ? Icons.queue_music_outlined
                            : Icons.note_add_outlined,
                  ),
                )
              : FloatingActionButton.extended(
              onPressed: () {
                if (_tabIndex == 1) {
                  _openFolderManager();
                } else if (_tabIndex == 2) {
                  _openPlaylistEditor();
                } else {
                  _openScoreEditor();
                }
              },
              label: Text(
                _tabIndex == 1
                    ? 'Añadir carpeta'
                    : _tabIndex == 2
                        ? 'Playlist'
                        : 'Partitura',
              ),
              icon: Icon(
                _tabIndex == 1
                    ? Icons.create_new_folder_outlined
                    : _tabIndex == 2
                        ? Icons.queue_music_outlined
                        : Icons.note_add_outlined,
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      isCompactHeight ? 6 : 8,
                      16,
                      0,
                    ),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Buscar título, compositor o carpeta',
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: AppPalette.paper,
                            isDense: isCompactHeight,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        SizedBox(height: isCompactHeight ? 8 : 12),
                        SizedBox(
                          height: isCompactHeight ? 40 : 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _data.categoriesWithAll.length + 1,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              if (index == _data.categoriesWithAll.length) {
                                return ActionChip(
                                  avatar: const Icon(Icons.add, size: 18),
                                  label: const Text('Añadir categoría'),
                                  onPressed: _openCategoryManager,
                                );
                              }

                              final category = _data.categoriesWithAll[index];
                              return ChoiceChip(
                                label: Text(category),
                                selected: category == _selectedCategory,
                                onSelected: (_) => setState(() {
                                  _selectedCategory = category;
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      onPageChanged: _setTabIndex,
                      children: [
                        ScoresTab(
                          scores: _filteredScores,
                          onOpen: _openScoreDetail,
                          onEdit: (score) => _openScoreEditor(score: score),
                          onDelete: _deleteScore,
                        ),
                        FolderTab(
                          scores: _filteredScores,
                          folderPaths: _data.folderPaths,
                          onOpen: _openScoreDetail,
                          onEdit: (score) => _openScoreEditor(score: score),
                          onDelete: _deleteScore,
                        ),
                        PlaylistTab(
                          playlists: _data.playlists,
                          scores: _data.scores,
                          onOpen: _openScoreDetail,
                          onEdit: (playlist) =>
                              _openPlaylistEditor(playlist: playlist),
                          onDelete: _deletePlaylist,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      bottomNavigationBar: NavigationBar(
        height: isCompactHeight ? 68 : null,
        selectedIndex: _tabIndex,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            label: 'Partituras',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            label: 'Carpetas',
          ),
          NavigationDestination(
            icon: Icon(Icons.queue_music_outlined),
            label: 'Playlists',
          ),
        ],
        onDestinationSelected: (index) {
          _setTabIndex(index);
          _pageController.animateToPage(
            index,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          );
        },
      ),
    );

    return Stack(
      children: [
        scaffold,
        if (_showLaunchSplash)
          Positioned.fill(
            child: _LaunchSplash(visible: _splashVisible),
          ),
      ],
    );
  }
}

class ScoresTab extends StatelessWidget {
  const ScoresTab({
    super.key,
    required this.scores,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final List<SheetScore> scores;
  final ValueChanged<SheetScore> onOpen;
  final ValueChanged<SheetScore> onEdit;
  final ValueChanged<SheetScore> onDelete;

  @override
  Widget build(BuildContext context) {
    if (scores.isEmpty) {
      return const _EmptyState(
        icon: Icons.library_music_outlined,
        title: 'No hay partituras',
        message: 'Crea una partitura nueva para empezar tu biblioteca.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: scores.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final score = scores[index];
        return ScoreCard(
          score: score,
          onTap: () => onOpen(score),
          onEdit: () => onEdit(score),
          onDelete: () => onDelete(score),
        );
      },
    );
  }
}

class FolderTab extends StatelessWidget {
  const FolderTab({
    super.key,
    required this.scores,
    required this.folderPaths,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final List<SheetScore> scores;
  final List<String> folderPaths;
  final ValueChanged<SheetScore> onOpen;
  final ValueChanged<SheetScore> onEdit;
  final ValueChanged<SheetScore> onDelete;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<SheetScore>>{};
    for (final score in scores) {
      groups.putIfAbsent(score.folderPath, () => []).add(score);
    }
    final folderNames = folderPaths.toList()..sort();

    if (folderNames.isEmpty) {
      return const _EmptyState(
        icon: Icons.folder_open_outlined,
        title: 'No hay carpetas',
        message: 'Crea una carpeta desde esta pantalla para organizar tus partituras.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: folderNames.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final folder = folderNames[index];
        final folderScores =
            (groups[folder] ?? [])..sort((a, b) => a.title.compareTo(b.title));
        return Container(
        decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
        ),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Text(
              folder,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${folderScores.length} partituras'),
            leading: const Icon(Icons.folder_outlined),
            children: folderScores
                .map(
                  (score) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(score.title),
                    subtitle: Text('${score.composer} - ${score.category}'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) {
                        if (value == 'open') onOpen(score);
                        if (value == 'edit') onEdit(score);
                        if (value == 'delete') onDelete(score);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'open', child: Text('Abrir')),
                        PopupMenuItem(value: 'edit', child: Text('Editar')),
                        PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                      ],
                    ),
                    onTap: () => onOpen(score),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}

class PlaylistTab extends StatelessWidget {
  const PlaylistTab({
    super.key,
    required this.playlists,
    required this.scores,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final List<PlaylistModel> playlists;
  final List<SheetScore> scores;
  final ValueChanged<SheetScore> onOpen;
  final ValueChanged<PlaylistModel> onEdit;
  final ValueChanged<PlaylistModel> onDelete;

  @override
  Widget build(BuildContext context) {
    if (playlists.isEmpty) {
      return const _EmptyState(
        icon: Icons.queue_music_outlined,
        title: 'No hay playlists',
        message:
            'Crea una playlist para reunir tus partituras por concierto, ensayo o estudio.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: playlists.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        final playlistScores = playlist.scoreIds
            .map((id) => scores.where((score) => score.id == id).firstOrNull)
            .whereType<SheetScore>()
            .toList();
        return Container(
        decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
        ),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            title: Text(
              playlist.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${playlistScores.length} partituras'),
            leading: const Icon(Icons.queue_music_outlined),
            trailing: PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') onEdit(playlist);
                if (value == 'delete') onDelete(playlist);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar')),
                PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            ),
            children: playlistScores.isEmpty
                ? const [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Esta playlist aun no tiene partituras.'),
                    ),
                  ]
                : playlistScores
                    .map(
                      (score) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(score.title),
                        subtitle: Text('${score.composer} - ${score.folderPath}'),
                        onTap: () => onOpen(score),
                      ),
                    )
                    .toList(),
          ),
        );
      },
    );
  }
}

class ScoreCard extends StatelessWidget {
  const ScoreCard({
    super.key,
    required this.score,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final SheetScore score;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Ink(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            _ScoreThumbnail(path: score.filePath),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        score.title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.night,
                        ),
                      ),
                      _Pill(label: score.category),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(score.composer),
                  const SizedBox(height: 6),
                  Text(score.folderPath, style: const TextStyle(color: AppPalette.slate)),
                ],
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') onEdit();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar')),
                PopupMenuItem(value: 'delete', child: Text('Eliminar')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ScoreDetailScreen extends StatefulWidget {
  const ScoreDetailScreen({
    super.key,
    required this.score,
    required this.onEdit,
    required this.onDelete,
    required this.onUpdate,
  });

  final SheetScore score;
  final Future<SheetScore?> Function(SheetScore score) onEdit;
  final Future<bool> Function(SheetScore score) onDelete;
  final Future<void> Function(SheetScore score) onUpdate;

  @override
  State<ScoreDetailScreen> createState() => _ScoreDetailScreenState();
}

class _ScoreDetailScreenState extends State<ScoreDetailScreen> {
  late SheetScore _score;

  @override
  void initState() {
    super.initState();
    _score = widget.score;
  }

  Future<void> _handleMenuAction(String value) async {
    switch (value) {
      case 'edit':
        final editedScore = await widget.onEdit(_score);
        if (editedScore == null || !mounted) return;
        setState(() => _score = editedScore);
        await widget.onUpdate(editedScore);
        return;
      case 'delete':
        final deleted = await widget.onDelete(_score);
        if (deleted && mounted) {
          Navigator.of(context).pop();
        }
        return;
      case 'rotate_right':
        await _updateViewSettings(
          _score.copyWith(
            rotationQuarterTurns: (_score.rotationQuarterTurns + 1) % 4,
          ),
        );
        return;
      case 'rotate_left':
        await _updateViewSettings(
          _score.copyWith(
            rotationQuarterTurns: (_score.rotationQuarterTurns + 3) % 4,
          ),
        );
        return;
    }
  }

  Future<void> _updateViewSettings(SheetScore updatedScore) async {
    setState(() => _score = updatedScore);
    await widget.onUpdate(updatedScore);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          PopupMenuButton<String>(
            onSelected: _handleMenuAction,
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: Text('Editar'),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Text('Eliminar'),
              ),
              const PopupMenuItem(
                value: 'rotate_right',
                child: Text('Girar paginas a la derecha'),
              ),
              const PopupMenuItem(
                value: 'rotate_left',
                child: Text('Girar paginas a la izquierda'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;
            final isLandscape =
                MediaQuery.of(context).orientation == Orientation.landscape;
            final useSplitLayout = isWide || (isLandscape && constraints.maxWidth >= 720);

            if (useSplitLayout) {
              final infoWidth = constraints.maxWidth >= 1200 ? 360.0 : 320.0;
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: infoWidth,
                      child: SingleChildScrollView(
                        child: _buildScoreSummary(context),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _ScoreViewer(
                        key: ValueKey(
                          '${_score.filePath}:${_score.rotationQuarterTurns}:${_score.isHorizontalLayout}',
                        ),
                        path: _score.filePath,
                        rotationQuarterTurns: _score.rotationQuarterTurns,
                        scrollDirection: _score.isHorizontalLayout
                            ? Axis.horizontal
                            : Axis.vertical,
                        viewerHeight: constraints.maxHeight - 32,
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildScoreSummary(context),
                const SizedBox(height: 16),
                _ScoreViewer(
                  key: ValueKey(
                    '${_score.filePath}:${_score.rotationQuarterTurns}:${_score.isHorizontalLayout}',
                  ),
                  path: _score.filePath,
                  rotationQuarterTurns: _score.rotationQuarterTurns,
                  scrollDirection:
                      _score.isHorizontalLayout ? Axis.horizontal : Axis.vertical,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildScoreSummary(BuildContext context) {
    final hasComposer = _score.composer.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.paper,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _score.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          if (hasComposer) ...[
            const SizedBox(height: 8),
            Text(_score.composer),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MetaChip(icon: Icons.folder_outlined, label: _score.folderPath),
              _MetaChip(icon: Icons.category_outlined, label: _score.category),
            ],
          ),
          const SizedBox(height: 12),
          SelectableText(
            _score.filePath,
            style: const TextStyle(
              fontSize: 12,
              color: AppPalette.slate,
            ),
          ),
        ],
      ),
    );
  }
}

class ScoreEditorScreen extends StatefulWidget {
  const ScoreEditorScreen({
    super.key,
    this.score,
    required this.categories,
    required this.folderPaths,
    required this.existingTitles,
    this.initialFilePath,
    this.initialTitle,
    this.libraryPathHint,
  });

  final SheetScore? score;
  final List<String> categories;
  final List<String> folderPaths;
  final List<String> existingTitles;
  final String? initialFilePath;
  final String? initialTitle;
  final String? libraryPathHint;

  @override
  State<ScoreEditorScreen> createState() => _ScoreEditorScreenState();
}

class _ScoreEditorScreenState extends State<ScoreEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _composerController;
  late final TextEditingController _categoryController;
  late final TextEditingController _fileController;
  String? _selectedFolderPath;

  @override
  void initState() {
    super.initState();
    final score = widget.score;
    _titleController = TextEditingController(
      text: score?.title ?? widget.initialTitle ?? '',
    );
    _composerController = TextEditingController(text: score?.composer ?? '');
    _categoryController =
        TextEditingController(text: score?.category ?? 'General');
    final initialFolder = score?.folderPath;
    if (initialFolder != null && initialFolder.isNotEmpty) {
      _selectedFolderPath = initialFolder;
    } else if (widget.folderPaths.isNotEmpty) {
      _selectedFolderPath = widget.folderPaths.first;
    }
    _fileController = TextEditingController(
      text: score?.filePath ?? widget.initialFilePath ?? '',
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _composerController.dispose();
    _categoryController.dispose();
    _fileController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    if (result == null || result.files.single.path == null) return;
    final selectedPath = result.files.single.path!;
    setState(() {
      _fileController.text = selectedPath;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final existing = widget.score;
    final now = DateTime.now();
    final resolvedTitle = _resolveTitle();
    Navigator.of(context).pop(
      SheetScore(
        id: existing?.id ?? now.microsecondsSinceEpoch.toString(),
        title: resolvedTitle,
        composer: _composerController.text.trim(),
        category: _categoryController.text.trim(),
        folderPath: _selectedFolderPath ?? '',
        notes: existing?.notes ?? '',
        filePath: _fileController.text.trim(),
        updatedAt: now,
        rotationQuarterTurns: existing?.rotationQuarterTurns ?? 0,
        isHorizontalLayout: existing?.isHorizontalLayout ?? false,
      ),
    );
  }

  String _resolveTitle() {
    final explicitTitle = _titleController.text.trim();
    if (explicitTitle.isNotEmpty) return explicitTitle;

    final usedTitles = widget.existingTitles
        .where((title) => title != widget.score?.title)
        .map((title) => title.trim().toLowerCase())
        .toSet();

    var index = 1;
    while (usedTitles.contains('sin título ($index)')) {
      index++;
    }
    return 'Sin título ($index)';
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.score != null;
    final folderOptions = widget.folderPaths.toSet().toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Editar partitura' : 'Nueva partitura'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _FieldBlock(
                label: 'Título',
                child: TextFormField(controller: _titleController),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Compositor',
                child: TextFormField(controller: _composerController),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Categoría',
                child: Column(
                  children: [
                    if (widget.categories.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: widget.categories
                              .map(
                                (category) => ActionChip(
                                  label: Text(category),
                                  onPressed: () => setState(() {
                                    _categoryController.text = category;
                                  }),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _categoryController,
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Introduce una categoría'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Carpeta',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.folderPaths.isEmpty)
                      const Text(
                        'No hay carpetas creadas. Ve a la pantalla Carpetas y crea una primero.',
                        style: TextStyle(color: Colors.black54),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: folderOptions.contains(_selectedFolderPath)
                            ? _selectedFolderPath
                            : null,
                        decoration: const InputDecoration(
                          hintText: 'Selecciona una carpeta',
                        ),
                        items: folderOptions
                            .map(
                              (folder) => DropdownMenuItem<String>(
                                value: folder,
                                child: Text(folder),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          setState(() => _selectedFolderPath = value);
                        },
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Selecciona una carpeta'
                            : null,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Archivo de partitura',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _fileController,
                      decoration: const InputDecoration(
                        hintText: 'Ruta local de PDF o imagen',
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Al guardar, el archivo se copiara a la biblioteca de MiAtril.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ),
                    if ((widget.libraryPathHint ?? '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        widget.libraryPathHint!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppPalette.slate,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _pickFile,
                        icon: const Icon(Icons.attach_file_outlined),
                        label: const Text('Seleccionar archivo'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(isEditing ? 'Guardar cambios' : 'Crear partitura'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PlaylistEditorScreen extends StatefulWidget {
  const PlaylistEditorScreen({
    super.key,
    this.playlist,
    required this.scores,
  });

  final PlaylistModel? playlist;
  final List<SheetScore> scores;

  @override
  State<PlaylistEditorScreen> createState() => _PlaylistEditorScreenState();
}

class _PlaylistEditorScreenState extends State<PlaylistEditorScreen> {
  final _nameController = TextEditingController();
  final _searchController = TextEditingController();
  late List<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.playlist?.name ?? '';
    final validScoreIds = widget.scores.map((score) => score.id).toSet();
    _selectedIds = [
      ...?widget.playlist?.scoreIds.where(validScoreIds.contains),
    ];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_nameController.text.trim().isEmpty) return;
    Navigator.of(context).pop(
      PlaylistModel(
        id: widget.playlist?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: _nameController.text.trim(),
        scoreIds: _selectedIds,
      ),
    );
  }

  void _addScore(String scoreId) {
    setState(() {
      if (!_selectedIds.contains(scoreId)) {
        _selectedIds.add(scoreId);
      }
    });
  }

  void _removeScore(String scoreId) {
    setState(() {
      if (_selectedIds.contains(scoreId)) {
        _selectedIds.remove(scoreId);
      }
    });
  }

  void _reorderSelectedScores(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) {
        newIndex -= 1;
      }
      final movedId = _selectedIds.removeAt(oldIndex);
      _selectedIds.insert(newIndex, movedId);
    });
  }

  List<SheetScore> get _filteredScores {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return widget.scores;

    return widget.scores.where((score) {
      return score.title.toLowerCase().contains(query) ||
          score.composer.toLowerCase().contains(query) ||
          score.folderPath.toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.playlist == null ? 'Nueva playlist' : 'Editar playlist'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Nombre de la playlist',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Partituras',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            if (_selectedIds.isNotEmpty) ...[
              Text(
                'Seleccionadas',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: _selectedIds.length * 72,
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: _selectedIds.length,
                  onReorder: _reorderSelectedScores,
                  itemBuilder: (context, index) {
                    final scoreId = _selectedIds[index];
                    final score = widget.scores.firstWhere((item) => item.id == scoreId);
                    return Container(
                      key: ValueKey(score.id),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: AppPalette.paper,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: ListTile(
                        title: Text(score.title),
                        subtitle: Text('${score.composer} - ${score.folderPath}'),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_indicator),
                        ),
                        trailing: IconButton(
                          onPressed: () => _removeScore(score.id),
                          icon: const Icon(Icons.close),
                          tooltip: 'Quitar de la playlist',
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              'Todas las partituras',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Buscar partitura, compositor o carpeta',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            if (_filteredScores.isEmpty)
              const Text(
                'No hay partituras que coincidan con la búsqueda.',
                style: TextStyle(color: Colors.black54),
              ),
            ..._filteredScores.map(
              (score) {
                final isSelected = _selectedIds.contains(score.id);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: isSelected ? AppPalette.chip : AppPalette.paper,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: isSelected ? null : () => _addScore(score.id),
                      child: ListTile(
                        title: Text(score.title),
                        subtitle: Text('${score.composer} - ${score.folderPath}'),
                        trailing: isSelected
                            ? const Text(
                                'Añadida',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              )
                            : const Icon(Icons.add_circle_outline),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Guardar playlist'),
            ),
          ],
        ),
      ),
    );
  }
}

class CategoryManagerScreen extends StatefulWidget {
  const CategoryManagerScreen({super.key, required this.categories});

  final List<String> categories;

  @override
  State<CategoryManagerScreen> createState() => _CategoryManagerScreenState();
}

class _CategoryManagerScreenState extends State<CategoryManagerScreen> {
  late List<String> _categories;
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _categories = [...widget.categories];
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addCategory() {
    final value = _controller.text.trim();
    if (value.isEmpty || _categories.contains(value)) return;
    setState(() {
      _categories.add(value);
      _categories.sort();
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Categorías'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_categories),
            child: const Text('Guardar'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        hintText: 'Nueva categoría',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _addCategory,
                    child: const Text('Añadir'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.separated(
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final category = _categories[index];
                    return ListTile(
                      tileColor: AppPalette.paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      title: Text(category),
                      trailing: IconButton(
                        onPressed: () => setState(() {
                          _categories.remove(category);
                        }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScoreViewer extends StatefulWidget {
  const _ScoreViewer({
    super.key,
    required this.path,
    this.rotationQuarterTurns = 0,
    this.scrollDirection = Axis.vertical,
    this.viewerHeight,
  });

  final String path;
  final int rotationQuarterTurns;
  final Axis scrollDirection;
  final double? viewerHeight;

  @override
  State<_ScoreViewer> createState() => _ScoreViewerState();
}

class _ScoreViewerState extends State<_ScoreViewer> {
  PdfController? _pdfController;
  int _currentPage = 1;

  Axis get _effectiveScrollDirection {
    if (!widget.rotationQuarterTurns.isOdd) {
      return widget.scrollDirection;
    }
    return widget.scrollDirection == Axis.vertical
        ? Axis.horizontal
        : Axis.vertical;
  }

  void _initializePdfController() {
    if (!widget.path.toLowerCase().endsWith('.pdf') || !File(widget.path).existsSync()) {
      _pdfController = null;
      return;
    }
    _pdfController = PdfController(document: PdfDocument.openFile(widget.path));
  }

  Widget _buildRotatedViewport({
    required Widget child,
    required BorderRadius borderRadius,
    required double height,
    required Color backgroundColor,
  }) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: borderRadius,
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!widget.rotationQuarterTurns.isOdd) {
            return child;
          }

          return Center(
            child: OverflowBox(
              minWidth: constraints.maxHeight,
              maxWidth: constraints.maxHeight,
              minHeight: constraints.maxWidth,
              maxHeight: constraints.maxWidth,
              alignment: Alignment.center,
              child: SizedBox(
                width: constraints.maxHeight,
                height: constraints.maxWidth,
                child: RotatedBox(
                  quarterTurns: widget.rotationQuarterTurns,
                  child: child,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _initializePdfController();
  }

  @override
  void didUpdateWidget(covariant _ScoreViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _pdfController?.dispose();
      _initializePdfController();
      _currentPage = 1;
    }
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final defaultPdfHeight =
        MediaQuery.of(context).orientation == Orientation.landscape ? 420.0 : 620.0;
    final defaultImageHeight =
        MediaQuery.of(context).orientation == Orientation.landscape ? 360.0 : 520.0;
    final pdfHeight = widget.viewerHeight ?? defaultPdfHeight;
    final imageHeight = widget.viewerHeight ?? defaultImageHeight;

    if (widget.path.isEmpty) {
      return const _EmptyState(
        icon: Icons.description_outlined,
        title: 'Sin partitura enlazada',
        message: 'Esta ficha todavía no tiene un PDF o imagen asociado.',
      );
    }

    if (widget.path.toLowerCase().endsWith('.pdf')) {
      if (!File(widget.path).existsSync() || _pdfController == null) {
        return const _EmptyState(
          icon: Icons.picture_as_pdf_outlined,
          title: 'PDF no disponible',
          message: 'No se pudo abrir el PDF asociado a esta partitura.',
        );
      }

      return GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FullscreenScoreViewer(
              path: widget.path,
              rotationQuarterTurns: widget.rotationQuarterTurns,
              scrollDirection: widget.scrollDirection,
            ),
          ),
        ),
        child: _buildRotatedViewport(
          height: pdfHeight,
          backgroundColor: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PdfView(
                controller: _pdfController!,
                scrollDirection: _effectiveScrollDirection,
                backgroundDecoration: const BoxDecoration(
                  color: AppPalette.paper,
                ),
                onPageChanged: (page) => setState(() => _currentPage = page),
              ),
              Positioned(
                right: 12,
                top: 12,
                child: _Pill(label: 'Pag. $_currentPage'),
              ),
            ],
          ),
        ),
      );
    }

    final isRemote =
        widget.path.startsWith('http://') || widget.path.startsWith('https://');
    if (!isRemote && !File(widget.path).existsSync()) {
      return const _EmptyState(
        icon: Icons.broken_image_outlined,
        title: 'Imagen no disponible',
        message: 'No se pudo abrir la imagen asociada a esta partitura.',
      );
    }

    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FullscreenScoreViewer(
            path: widget.path,
            rotationQuarterTurns: widget.rotationQuarterTurns,
            scrollDirection: widget.scrollDirection,
          ),
          ),
        ),
        child: _buildRotatedViewport(
          height: imageHeight,
          backgroundColor: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            boundaryMargin: const EdgeInsets.all(80),
            clipBehavior: Clip.none,
            child: _SheetPreview(path: widget.path),
          ),
        ),
      );
  }
}

enum _PdfReadingMode { continuous, paged }

class FullscreenScoreViewer extends StatefulWidget {
  const FullscreenScoreViewer({
    super.key,
    required this.path,
    this.rotationQuarterTurns = 0,
    this.scrollDirection = Axis.vertical,
  });

  final String path;
  final int rotationQuarterTurns;
  final Axis scrollDirection;

  @override
  State<FullscreenScoreViewer> createState() => _FullscreenScoreViewerState();
}

class _FullscreenScoreViewerState extends State<FullscreenScoreViewer> {
  PdfController? _pdfController;
  final TransformationController _pdfZoomController = TransformationController();
  final TransformationController _imageZoomController = TransformationController();
  int _currentPage = 1;
  bool _showControls = true;
  late _PdfReadingMode _readingMode;
  late int _rotationQuarterTurns;
  TapDownDetails? _imageDoubleTapDetails;

  Axis get _effectivePdfScrollDirection {
    final baseDirection = _isPagedMode ? widget.scrollDirection : Axis.horizontal;
    if (!_rotationQuarterTurns.isOdd) {
      return baseDirection;
    }
    return baseDirection == Axis.vertical ? Axis.horizontal : Axis.vertical;
  }

  void _initializePdfController() {
    if (!widget.path.toLowerCase().endsWith('.pdf') || !File(widget.path).existsSync()) {
      _pdfController = null;
      return;
    }
    _pdfController = PdfController(document: PdfDocument.openFile(widget.path));
  }

  bool get _isPagedMode => _readingMode == _PdfReadingMode.paged;

  void _setReadingMode(_PdfReadingMode mode) {
    setState(() {
      _readingMode = mode;
      _pdfZoomController.value = Matrix4.identity();
    });
  }

  void _rotatePdf(int deltaQuarterTurns) {
    setState(() {
      _rotationQuarterTurns = (_rotationQuarterTurns + deltaQuarterTurns) % 4;
      if (_rotationQuarterTurns < 0) {
        _rotationQuarterTurns += 4;
      }
      _pdfZoomController.value = Matrix4.identity();
      _imageZoomController.value = Matrix4.identity();
    });
  }

  void _handlePdfMenuAction(String action) {
    switch (action) {
      case 'toggle_mode':
        _setReadingMode(
          _isPagedMode ? _PdfReadingMode.continuous : _PdfReadingMode.paged,
        );
        return;
      case 'rotate_right':
        _rotatePdf(1);
        return;
      case 'rotate_left':
        _rotatePdf(-1);
        return;
    }
  }

  Future<void> _goToNextPage() async {
    final controller = _pdfController;
    final pagesCount = controller?.pagesCount;
    if (controller == null || pagesCount == null || _currentPage >= pagesCount) {
      return;
    }

    await controller.nextPage(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  Future<void> _goToPreviousPage() async {
    final controller = _pdfController;
    if (controller == null || _currentPage <= 1) {
      return;
    }

    await controller.previousPage(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  Widget _buildPdfViewport() {
    final pdfView = PdfView(
      controller: _pdfController!,
      scrollDirection: _effectivePdfScrollDirection,
      pageSnapping: _isPagedMode,
      physics: _isPagedMode
          ? const PageScrollPhysics()
          : const BouncingScrollPhysics(),
      backgroundDecoration: const BoxDecoration(
        color: Colors.black,
      ),
      onPageChanged: (page) => setState(() => _currentPage = page),
    );

    if (_isPagedMode) {
      return pdfView;
    }

    return InteractiveViewer(
      transformationController: _pdfZoomController,
      minScale: 1,
      maxScale: 4,
      panEnabled: true,
      scaleEnabled: true,
      boundaryMargin: const EdgeInsets.all(80),
      clipBehavior: Clip.none,
      child: SizedBox.expand(child: pdfView),
    );
  }

  Widget _buildImageViewport() {
    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (details) => _imageDoubleTapDetails = details,
          onDoubleTap: () {
            final tapPosition =
                _imageDoubleTapDetails?.localPosition ??
                Offset(constraints.maxWidth / 2, constraints.maxHeight / 2);
            final currentScale = _imageZoomController.value.getMaxScaleOnAxis();
            if (currentScale > 1.05) {
              _imageZoomController.value = Matrix4.identity();
              return;
            }

            const targetScale = 2.5;
            _imageZoomController.value = Matrix4.identity()
              ..translateByDouble(
                -tapPosition.dx * (targetScale - 1),
                -tapPosition.dy * (targetScale - 1),
                0,
                1,
              )
              ..scaleByDouble(targetScale, targetScale, 1, 1);
          },
          child: InteractiveViewer(
            transformationController: _imageZoomController,
            minScale: 0.8,
            maxScale: 5,
            boundaryMargin: const EdgeInsets.all(120),
            clipBehavior: Clip.none,
            child: SizedBox(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: _SheetPreview(path: widget.path),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFullscreenRotatedViewport(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!_rotationQuarterTurns.isOdd) {
          return child;
        }

        return Center(
          child: OverflowBox(
            minWidth: constraints.maxHeight,
            maxWidth: constraints.maxHeight,
            minHeight: constraints.maxWidth,
            maxHeight: constraints.maxWidth,
            alignment: Alignment.center,
            child: SizedBox(
              width: constraints.maxHeight,
              height: constraints.maxWidth,
              child: RotatedBox(
                quarterTurns: _rotationQuarterTurns,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _readingMode = _PdfReadingMode.continuous;
    _rotationQuarterTurns = widget.rotationQuarterTurns;
    _initializePdfController();
  }

  @override
  void didUpdateWidget(covariant FullscreenScoreViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _pdfController?.dispose();
      _initializePdfController();
      _currentPage = 1;
      _imageZoomController.value = Matrix4.identity();
    }
    if (oldWidget.path != widget.path ||
        oldWidget.rotationQuarterTurns != widget.rotationQuarterTurns) {
      _rotationQuarterTurns = widget.rotationQuarterTurns;
      _imageZoomController.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pdfController?.dispose();
    _pdfZoomController.dispose();
    _imageZoomController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPdf = widget.path.toLowerCase().endsWith('.pdf');
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (isPdf)
            if (_pdfController != null)
              _buildFullscreenRotatedViewport(
                _buildPdfViewport(),
              )
            else
              const SizedBox.shrink()
          else
            _buildFullscreenRotatedViewport(
              _buildImageViewport(),
            ),
          if (isPdf && _isPagedMode)
            Positioned.fill(
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _EdgeNavigationZone(
                      alignment: Alignment.centerLeft,
                      icon: Icons.chevron_left,
                      visible: _showControls,
                      onTap: _goToPreviousPage,
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => setState(() => _showControls = !_showControls),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: _EdgeNavigationZone(
                      alignment: Alignment.centerRight,
                      icon: Icons.chevron_right,
                      visible: _showControls,
                      onTap: _goToNextPage,
                    ),
                  ),
                ],
              ),
            ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            top: _showControls ? 0 : -120,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Row(
                  children: [
                    Material(
                      color: const Color(0xCC000000),
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        tooltip: 'Cerrar',
                      ),
                    ),
                    const Spacer(),
                    if (isPdf)
                      Material(
                        color: const Color(0xCC000000),
                        shape: const CircleBorder(),
                        child: PopupMenuButton<String>(
                          tooltip: 'Opciones PDF',
                          onSelected: _handlePdfMenuAction,
                          color: const Color(0xEE101010),
                          icon: const Icon(Icons.more_vert, color: Colors.white),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: 'toggle_mode',
                              child: Text(
                                _isPagedMode
                                    ? 'Cambiar a continuo'
                                    : 'Cambiar a paginas',
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'rotate_left',
                              child: Text('Girar a la izquierda'),
                            ),
                            const PopupMenuItem(
                              value: 'rotate_right',
                              child: Text('Girar a la derecha'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (isPdf)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              bottom: _showControls ? 24 : -80,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: true,
                child: SafeArea(
                  top: false,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC000000),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Pag. $_currentPage',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EdgeNavigationZone extends StatelessWidget {
  const _EdgeNavigationZone({
    required this.alignment,
    required this.icon,
    required this.visible,
    required this.onTap,
  });

  final Alignment alignment;
  final IconData icon;
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: visible ? 1 : 0,
        child: Align(
          alignment: alignment,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(
                color: Color(0x70000000),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: 34),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.all(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppPalette.paper,
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 42),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(message, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LaunchSplash extends StatelessWidget {
  const _LaunchSplash({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
        child: Container(
          color: AppPalette.sand,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.82, end: 1),
              duration: const Duration(milliseconds: 720),
              curve: Curves.easeOutBack,
              builder: (context, scale, child) => Transform.scale(
                scale: scale,
                child: child,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 170,
                    height: 170,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(40),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x12000000),
                          blurRadius: 28,
                          offset: Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/branding/logo_mi_atril.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Mi Atril',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppPalette.night,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldBlock extends StatelessWidget {
  const _FieldBlock({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.mist,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: AppPalette.slate),
          const SizedBox(width: 8),
          Text(label),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppPalette.chip,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label),
    );
  }
}

class _ScoreThumbnail extends StatelessWidget {
  const _ScoreThumbnail({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final isPdf = path.toLowerCase().endsWith('.pdf');
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: 72,
        height: 96,
        color: AppPalette.chip,
        child: path.isEmpty
            ? const Icon(Icons.music_note_outlined)
            : isPdf
                ? const Icon(Icons.picture_as_pdf_outlined)
                : _SheetPreview(path: path, fit: BoxFit.cover),
      ),
    );
  }
}

class _SheetPreview extends StatelessWidget {
  const _SheetPreview({required this.path, this.fit = BoxFit.contain});

  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Image.network(path, fit: fit);
    }
    return Image.file(File(path), fit: fit);
  }
}

class FolderManagerScreen extends StatefulWidget {
  const FolderManagerScreen({super.key, required this.folderPaths});

  final List<String> folderPaths;

  @override
  State<FolderManagerScreen> createState() => _FolderManagerScreenState();
}

class _FolderManagerScreenState extends State<FolderManagerScreen> {
  late List<String> _folderPaths;
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _folderPaths = [...widget.folderPaths]..sort();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addFolder() {
    final value = _controller.text.trim();
    if (value.isEmpty || _folderPaths.contains(value)) return;
    setState(() {
      _folderPaths.add(value);
      _folderPaths.sort();
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Carpetas'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_folderPaths),
            child: const Text('Guardar'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(
                        labelText: 'Nueva carpeta',
                      ),
                      onSubmitted: (_) => _addFolder(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _addFolder,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Añadir'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: _folderPaths.isEmpty
                    ? const _EmptyState(
                        icon: Icons.folder_open_outlined,
                        title: 'No hay carpetas',
                        message: 'Crea una carpeta para poder asignarla a tus partituras.',
                      )
                    : ListView.separated(
                        itemCount: _folderPaths.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final folder = _folderPaths[index];
                          return ListTile(
                            tileColor: AppPalette.paper,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(folder),
                            trailing: IconButton(
                              onPressed: () => setState(() {
                                _folderPaths.removeAt(index);
                              }),
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Eliminar carpeta',
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LibraryData {
  const LibraryData({
    required this.categories,
    required this.folderPaths,
    required this.scores,
    required this.playlists,
  });

  final List<String> categories;
  final List<String> folderPaths;
  final List<SheetScore> scores;
  final List<PlaylistModel> playlists;

  factory LibraryData.initial() {
    return const LibraryData(
      categories: ['General'],
      folderPaths: [],
      scores: [],
      playlists: [],
    );
  }

  List<String> get categoriesWithAll => ['Todas', ...categories];

  void ensureCategory(String category) {
    if (!categories.contains(category)) {
      categories.add(category);
      categories.sort();
    }
  }

  void ensureFolder(String folderPath) {
    if (folderPath.isEmpty || folderPaths.contains(folderPath)) return;
    folderPaths.add(folderPath);
    folderPaths.sort();
  }

  LibraryData copyWith({
    List<String>? categories,
    List<String>? folderPaths,
    List<SheetScore>? scores,
    List<PlaylistModel>? playlists,
  }) {
    return LibraryData(
      categories: categories ?? this.categories,
      folderPaths: folderPaths ?? this.folderPaths,
      scores: scores ?? this.scores,
      playlists: playlists ?? this.playlists,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'categories': categories,
      'folderPaths': folderPaths,
      'scores': scores.map((score) => score.toMap()).toList(),
      'playlists': playlists.map((playlist) => playlist.toMap()).toList(),
    };
  }

  factory LibraryData.fromMap(Map<String, dynamic> map) {
    final scoreFolderPaths = ((map['scores'] as List<dynamic>?) ?? const [])
        .map((item) => SheetScore.fromMap(item as Map<String, dynamic>).folderPath)
        .where((item) => item.isNotEmpty)
        .toSet();
    final storedFolderPaths = ((map['folderPaths'] as List<dynamic>?) ?? const [])
        .map((item) => item.toString())
        .where((item) => item.isNotEmpty)
        .toSet();
    return LibraryData(
      categories: ((map['categories'] as List<dynamic>?) ?? const ['General'])
          .map((item) => item.toString())
          .toList(),
      folderPaths: {...storedFolderPaths, ...scoreFolderPaths}.toList()..sort(),
      scores: ((map['scores'] as List<dynamic>?) ?? const [])
          .map((item) => SheetScore.fromMap(item as Map<String, dynamic>))
          .toList(),
      playlists: ((map['playlists'] as List<dynamic>?) ?? const [])
          .map((item) => PlaylistModel.fromMap(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SheetScore {
  const SheetScore({
    required this.id,
    required this.title,
    required this.composer,
    required this.category,
    required this.folderPath,
    required this.notes,
    required this.filePath,
    required this.updatedAt,
    this.rotationQuarterTurns = 0,
    this.isHorizontalLayout = false,
  });

  final String id;
  final String title;
  final String composer;
  final String category;
  final String folderPath;
  final String notes;
  final String filePath;
  final DateTime updatedAt;
  final int rotationQuarterTurns;
  final bool isHorizontalLayout;

  SheetScore copyWith({
    String? id,
    String? title,
    String? composer,
    String? category,
    String? folderPath,
    String? notes,
    String? filePath,
    DateTime? updatedAt,
    int? rotationQuarterTurns,
    bool? isHorizontalLayout,
  }) {
    return SheetScore(
      id: id ?? this.id,
      title: title ?? this.title,
      composer: composer ?? this.composer,
      category: category ?? this.category,
      folderPath: folderPath ?? this.folderPath,
      notes: notes ?? this.notes,
      filePath: filePath ?? this.filePath,
      updatedAt: updatedAt ?? this.updatedAt,
      rotationQuarterTurns: rotationQuarterTurns ?? this.rotationQuarterTurns,
      isHorizontalLayout: isHorizontalLayout ?? this.isHorizontalLayout,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'composer': composer,
      'category': category,
      'folderPath': folderPath,
      'notes': notes,
      'filePath': filePath,
      'updatedAt': updatedAt.toIso8601String(),
      'rotationQuarterTurns': rotationQuarterTurns,
      'isHorizontalLayout': isHorizontalLayout,
    };
  }

  factory SheetScore.fromMap(Map<String, dynamic> map) {
    return SheetScore(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      composer: map['composer'] as String? ?? '',
      category: map['category'] as String? ?? 'General',
      folderPath: map['folderPath'] as String? ?? 'Biblioteca general',
      notes: map['notes'] as String? ?? '',
      filePath: map['filePath'] as String? ?? '',
      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      rotationQuarterTurns: map['rotationQuarterTurns'] as int? ?? 0,
      isHorizontalLayout: map['isHorizontalLayout'] as bool? ?? false,
    );
  }
}

class SharedScoreImport {
  const SharedScoreImport({
    required this.path,
    this.name,
  });

  final String path;
  final String? name;

  String get suggestedTitle => _basenameWithoutExtension(name ?? path);

  static SharedScoreImport? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final path = raw['path']?.toString().trim() ?? '';
    if (path.isEmpty) return null;
    return SharedScoreImport(
      path: path,
      name: raw['name']?.toString(),
    );
  }
}

String _basenameWithoutExtension(String path) {
  final normalized = path.replaceAll('\\', '/');
  final fileName = normalized.split('/').last;
  final dotIndex = fileName.lastIndexOf('.');
  if (dotIndex <= 0) return fileName;
  return fileName.substring(0, dotIndex);
}

String _fileExtension(String path) {
  final normalized = path.replaceAll('\\', '/');
  final fileName = normalized.split('/').last;
  final dotIndex = fileName.lastIndexOf('.');
  if (dotIndex < 0) return '';
  return fileName.substring(dotIndex).toLowerCase();
}

String _sanitizeFileSegment(String value) {
  final collapsed = value.trim().replaceAll(RegExp(r'\s+'), '_');
  final safe = collapsed.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '');
  return safe.isEmpty ? 'partitura' : safe;
}

class PlaylistModel {
  PlaylistModel({
    required this.id,
    required this.name,
    required this.scoreIds,
  });

  final String id;
  final String name;
  final List<String> scoreIds;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'scoreIds': scoreIds,
    };
  }

  factory PlaylistModel.fromMap(Map<String, dynamic> map) {
    return PlaylistModel(
      id: map['id'] as String,
      name: map['name'] as String? ?? '',
      scoreIds: ((map['scoreIds'] as List<dynamic>?) ?? const [])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
