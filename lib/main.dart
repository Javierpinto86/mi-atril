import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MiAtrilApp());

class AppPalette {
  static const night = Color(0xFF203246);
  static const slate = Color(0xFF3E546B);
  static const copper = Color(0xFFC96F4A);
  static const sand = Color(0xFFF5EFE3);
  static const paper = Color(0xFFFFFBF5);
  static const mist = Color(0xFFE8EEF2);
  static const chip = Color(0xFFF0E1D8);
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
          seedColor: AppPalette.copper,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: AppPalette.sand,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          elevation: 0,
          color: AppPalette.paper,
          margin: EdgeInsets.zero,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppPalette.sand,
          foregroundColor: AppPalette.night,
          elevation: 0,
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

  final _searchController = TextEditingController();
  LibraryData _data = LibraryData.initial();
  bool _loading = true;
  int _tabIndex = 0;
  String _selectedCategory = 'Todas';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final rawJson = prefs.getString(_storageKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      _data = LibraryData.fromMap(jsonDecode(rawJson) as Map<String, dynamic>);
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_data.toMap()));
  }

  Future<void> _openScoreEditor({SheetScore? score}) async {
    final result = await Navigator.of(context).push<SheetScore>(
      MaterialPageRoute(
        builder: (_) => ScoreEditorScreen(
          score: score,
          categories: _data.categories,
          folderPaths: _data.folderPaths,
        ),
      ),
    );
    if (result == null) return;
    setState(() {
      final index = _data.scores.indexWhere((item) => item.id == result.id);
      if (index >= 0) {
        _data.scores[index] = result;
      } else {
        _data.scores.add(result);
      }
      _data.ensureCategory(result.category);
    });
    await _saveData();
  }

  Future<void> _openScoreDetail(SheetScore score) async {
    final result = await Navigator.of(context).push<SheetScore>(
      MaterialPageRoute(builder: (_) => ScoreDetailScreen(score: score)),
    );
    if (result == null) return;
    setState(() {
      final index = _data.scores.indexWhere((item) => item.id == result.id);
      if (index >= 0) _data.scores[index] = result;
    });
    await _saveData();
  }

  Future<void> _deleteScore(SheetScore score) async {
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
    if (!confirmed) return;
    setState(() {
      _data.scores.removeWhere((item) => item.id == score.id);
      for (final playlist in _data.playlists) {
        playlist.scoreIds.remove(score.id);
      }
    });
    await _saveData();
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
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Mi Atril',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            onPressed: _openCategoryManager,
            icon: const Icon(Icons.category_outlined),
            tooltip: 'Categorias',
          ),
        ],
      ),
      floatingActionButton: _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                if (_tabIndex == 2) {
                  _openPlaylistEditor();
                } else {
                  _openScoreEditor();
                }
              },
              label: Text(_tabIndex == 2 ? 'Playlist' : 'Partitura'),
              icon: Icon(_tabIndex == 2
                  ? Icons.queue_music_outlined
                  : Icons.note_add_outlined),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            gradient: const LinearGradient(
                              colors: [AppPalette.night, AppPalette.slate],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Biblioteca musical',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Organiza tus partituras por carpetas, categorias y playlists.',
                                style:
                                    TextStyle(color: Colors.white70, height: 1.35),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Buscar titulo, compositor o carpeta',
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: AppPalette.paper,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 44,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _data.categoriesWithAll.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (context, index) {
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
                  const SizedBox(height: 10),
                  Expanded(
                    child: IndexedStack(
                      index: _tabIndex,
                      children: [
                        ScoresTab(
                          scores: _filteredScores,
                          onOpen: _openScoreDetail,
                          onEdit: (score) => _openScoreEditor(score: score),
                          onDelete: _deleteScore,
                        ),
                        FolderTab(
                          scores: _filteredScores,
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
        onDestinationSelected: (index) => setState(() => _tabIndex = index),
      ),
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
    final groups = <String, List<SheetScore>>{};
    for (final score in scores) {
      groups.putIfAbsent(score.folderPath, () => []).add(score);
    }
    final folderNames = groups.keys.toList()..sort();

    if (folderNames.isEmpty) {
      return const _EmptyState(
        icon: Icons.folder_open_outlined,
        title: 'No hay carpetas',
        message:
            'Asigna una carpeta al crear o editar una partitura para verla agrupada aqui.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: folderNames.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final folder = folderNames[index];
        final folderScores = groups[folder]!..sort((a, b) => a.title.compareTo(b.title));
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
                  const SizedBox(height: 10),
                  Text(
                    score.notes.isEmpty ? 'Sin apuntes todavia' : score.notes,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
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

class ScoreDetailScreen extends StatelessWidget {
  const ScoreDetailScreen({super.key, required this.score});

  final SheetScore score;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(score.title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppPalette.paper,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    score.title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(score.composer),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MetaChip(icon: Icons.folder_outlined, label: score.folderPath),
                      _MetaChip(icon: Icons.category_outlined, label: score.category),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _ScoreViewer(path: score.filePath),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppPalette.paper,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Apuntes',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    score.notes.isEmpty ? 'Sin apuntes guardados.' : score.notes,
                    style: const TextStyle(height: 1.45),
                  ),
                ],
              ),
            ),
          ],
        ),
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
  });

  final SheetScore? score;
  final List<String> categories;
  final List<String> folderPaths;

  @override
  State<ScoreEditorScreen> createState() => _ScoreEditorScreenState();
}

class _ScoreEditorScreenState extends State<ScoreEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _composerController;
  late final TextEditingController _categoryController;
  late final TextEditingController _folderController;
  late final TextEditingController _notesController;
  late final TextEditingController _fileController;

  @override
  void initState() {
    super.initState();
    final score = widget.score;
    _titleController = TextEditingController(text: score?.title ?? '');
    _composerController = TextEditingController(text: score?.composer ?? '');
    _categoryController =
        TextEditingController(text: score?.category ?? 'General');
    _folderController = TextEditingController(
      text: score?.folderPath ?? 'Biblioteca general',
    );
    _notesController = TextEditingController(text: score?.notes ?? '');
    _fileController = TextEditingController(text: score?.filePath ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _composerController.dispose();
    _categoryController.dispose();
    _folderController.dispose();
    _notesController.dispose();
    _fileController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp'],
    );
    if (result == null || result.files.single.path == null) return;
    setState(() => _fileController.text = result.files.single.path!);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final existing = widget.score;
    final now = DateTime.now();
    Navigator.of(context).pop(
      SheetScore(
        id: existing?.id ?? now.microsecondsSinceEpoch.toString(),
        title: _titleController.text.trim(),
        composer: _composerController.text.trim(),
        category: _categoryController.text.trim(),
        folderPath: _folderController.text.trim(),
        notes: _notesController.text.trim(),
        filePath: _fileController.text.trim(),
        updatedAt: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.score != null;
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
                label: 'Titulo',
                child: TextFormField(
                  controller: _titleController,
                  validator: (value) =>
                      value == null || value.trim().isEmpty ? 'Introduce un titulo' : null,
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Compositor',
                child: TextFormField(
                  controller: _composerController,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Introduce un compositor'
                      : null,
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Categoria',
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
                          ? 'Introduce una categoria'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Carpeta',
                child: Column(
                  children: [
                    if (widget.folderPaths.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: widget.folderPaths
                              .map(
                                (folder) => ActionChip(
                                  label: Text(folder),
                                  onPressed: () => setState(() {
                                    _folderController.text = folder;
                                  }),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _folderController,
                      decoration: const InputDecoration(
                        hintText: 'Ej. Piano/Clasica/Bach',
                      ),
                      validator: (value) => value == null || value.trim().isEmpty
                          ? 'Introduce una carpeta'
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Archivo de partitura',
                child: Column(
                  children: [
                    TextFormField(
                      controller: _fileController,
                      decoration: const InputDecoration(
                        hintText: 'Ruta local de PDF o imagen',
                      ),
                    ),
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
              const SizedBox(height: 14),
              _FieldBlock(
                label: 'Apuntes',
                child: TextFormField(
                  controller: _notesController,
                  maxLines: 6,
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
  late Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.playlist?.name ?? '';
    _selectedIds = {...?widget.playlist?.scoreIds};
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_nameController.text.trim().isEmpty) return;
    Navigator.of(context).pop(
      PlaylistModel(
        id: widget.playlist?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: _nameController.text.trim(),
        scoreIds: _selectedIds.toList(),
      ),
    );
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
            ...widget.scores.map(
              (score) => CheckboxListTile(
                value: _selectedIds.contains(score.id),
                onChanged: (value) {
                  setState(() {
                    if (value == true) {
                      _selectedIds.add(score.id);
                    } else {
                      _selectedIds.remove(score.id);
                    }
                  });
                },
                title: Text(score.title),
                subtitle: Text('${score.composer} - ${score.folderPath}'),
              ),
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
        title: const Text('Categorias'),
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
                        hintText: 'Nueva categoria',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _addCategory,
                    child: const Text('Anadir'),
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
  const _ScoreViewer({required this.path});

  final String path;

  @override
  State<_ScoreViewer> createState() => _ScoreViewerState();
}

class _ScoreViewerState extends State<_ScoreViewer> {
  PdfControllerPinch? _pdfController;
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    if (widget.path.toLowerCase().endsWith('.pdf') && File(widget.path).existsSync()) {
      _pdfController = PdfControllerPinch(document: PdfDocument.openFile(widget.path));
    }
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.path.isEmpty) {
      return const _EmptyState(
        icon: Icons.description_outlined,
        title: 'Sin partitura enlazada',
        message: 'Esta ficha todavia no tiene un PDF o imagen asociado.',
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
            builder: (_) => FullscreenScoreViewer(path: widget.path),
          ),
        ),
        child: Container(
          height: 620,
              decoration: BoxDecoration(
                color: AppPalette.paper,
                borderRadius: BorderRadius.circular(24),
              ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PdfViewPinch(
                controller: _pdfController!,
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
          builder: (_) => FullscreenScoreViewer(path: widget.path),
        ),
      ),
      child: Container(
        height: 520,
        decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 4,
          child: _SheetPreview(path: widget.path),
        ),
      ),
    );
  }
}

class FullscreenScoreViewer extends StatefulWidget {
  const FullscreenScoreViewer({super.key, required this.path});

  final String path;

  @override
  State<FullscreenScoreViewer> createState() => _FullscreenScoreViewerState();
}

class _FullscreenScoreViewerState extends State<FullscreenScoreViewer> {
  PdfControllerPinch? _pdfController;
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    if (widget.path.toLowerCase().endsWith('.pdf') && File(widget.path).existsSync()) {
      _pdfController = PdfControllerPinch(document: PdfDocument.openFile(widget.path));
    }
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPdf = widget.path.toLowerCase().endsWith('.pdf');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Pantalla completa'),
      ),
      body: isPdf
          ? Stack(
              fit: StackFit.expand,
              children: [
                if (_pdfController != null)
                  PdfViewPinch(
                    controller: _pdfController!,
                    onPageChanged: (page) => setState(() => _currentPage = page),
                  ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
              ],
            )
          : Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5,
                child: _SheetPreview(path: widget.path),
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
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(24),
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

class LibraryData {
  const LibraryData({
    required this.categories,
    required this.scores,
    required this.playlists,
  });

  final List<String> categories;
  final List<SheetScore> scores;
  final List<PlaylistModel> playlists;

  factory LibraryData.initial() {
    return LibraryData(
      categories: ['General'],
      scores: [],
      playlists: [],
    );
  }

  List<String> get categoriesWithAll => ['Todas', ...categories];

  List<String> get folderPaths {
    final values = scores.map((score) => score.folderPath).toSet().toList()..sort();
    return values;
  }

  void ensureCategory(String category) {
    if (!categories.contains(category)) {
      categories.add(category);
      categories.sort();
    }
  }

  LibraryData copyWith({
    List<String>? categories,
    List<SheetScore>? scores,
    List<PlaylistModel>? playlists,
  }) {
    return LibraryData(
      categories: categories ?? this.categories,
      scores: scores ?? this.scores,
      playlists: playlists ?? this.playlists,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'categories': categories,
      'scores': scores.map((score) => score.toMap()).toList(),
      'playlists': playlists.map((playlist) => playlist.toMap()).toList(),
    };
  }

  factory LibraryData.fromMap(Map<String, dynamic> map) {
    return LibraryData(
      categories: ((map['categories'] as List<dynamic>?) ?? const ['General'])
          .map((item) => item.toString())
          .toList(),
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
  });

  final String id;
  final String title;
  final String composer;
  final String category;
  final String folderPath;
  final String notes;
  final String filePath;
  final DateTime updatedAt;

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
    );
  }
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
