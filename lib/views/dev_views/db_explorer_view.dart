import 'package:flutter/material.dart';
import 'package:tekken_cheat_sheet/models/page_type_model.dart';
import 'package:tekken_cheat_sheet/widgets/custom_appbar.dart';
import 'package:tekken_cheat_sheet/widgets/error_message.dart';
import '../../services/db_provider.dart';

/// Small database explorer used to inspect and manage SQLite tables at runtime.
/// Useful for debugging and copying table contents.
class DBExplorerView extends StatefulWidget {
  const DBExplorerView({super.key});

  @override
  State<DBExplorerView> createState() => _DBExplorerViewState();
}

class _DBExplorerViewState extends State<DBExplorerView> {
  /// Singleton DB provider instance used for all queries.
  final _db = DBProvider.instance;

  /// List of user tables present in the database.
  List<String> _tables = [];

  /// Currently selected table name.
  String? _selectedTable;

  /// Columns for the selected table.
  List<String> _columns = [];

  /// Rows fetched for the selected table.
  List<Map<String, dynamic>> _rows = [];

  /// Column information (type, notnull, default, pk).
  List<Map<String, dynamic>> _columnInfo = [];

  /// Loading flag to show progress indicator while querying DB.
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// Show a confirmation dialog with title/content.
  /// Returns true when user confirms, false otherwise.
  Future<bool> _confirmDialog(String title, String content) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmer'),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Drop the specified table from the database.
  /// @param table name of the table to drop
  /// @return Future<void>
  Future<void> _dropTable(String table) async {
    final ok = await _confirmDialog(
      'Supprimer la table',
      'Voulez-vous vraiment supprimer la table "$table" ? Cette opération est irréversible.',
    );
    if (!ok) return;
    final db = await _db.database;
    try {
      await db.execute('DROP TABLE IF EXISTS "$table"');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Table "$table" supprimée'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: ErrorMessage(), backgroundColor: Colors.red),
      );
    }
    await _refresh();
  }

  /// Delete a single row identified by primary key column/value.
  /// @param table table name
  /// @param pkColumn primary key column name
  /// @param pkValue primary key value
  /// @return Future<void>
  Future<void> _deleteRow(
    String table,
    String pkColumn,
    dynamic pkValue,
  ) async {
    final ok = await _confirmDialog(
      'Supprimer l\'entrée',
      'Supprimer cette entrée de "$table" ?',
    );
    if (!ok) return;
    final db = await _db.database;
    try {
      await db.delete(table, where: '"$pkColumn" = ?', whereArgs: [pkValue]);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Entrée supprimée'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: ErrorMessage(), backgroundColor: Colors.red),
      );
    }
    // recharger la table courante
    if (_selectedTable != null) await _loadTable(_selectedTable!);
  }

  /// Edit a single cell value.
  /// @param table table name
  /// @param pkColumn primary key column name
  /// @param pkValue primary key value
  /// @param column column name to edit
  /// @param currentValue current value of the cell
  /// @return Future<void>
  Future<void> _editCell(
    String table,
    String pkColumn,
    dynamic pkValue,
    String column,
    dynamic currentValue,
  ) async {
    final controller = TextEditingController(
      text: currentValue?.toString() ?? '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Éditer: $column'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: 'Nouvelle valeur',
            border: OutlineInputBorder(),
          ),
          maxLines: null,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sauvegarder'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      // Déterminer le type de la colonne pour la conversion
      final colInfo = _columnInfo.firstWhere(
        (c) => c['name'] == column,
        orElse: () => {'type': 'TEXT'},
      );
      final type = (colInfo['type'] as String).toUpperCase();
      dynamic newValue = controller.text;
      if (type.contains('INTEGER')) {
        newValue = int.tryParse(controller.text);
      } else if (type.contains('REAL')) {
        newValue = double.tryParse(controller.text);
      }
      await _db.updateCell(table, pkColumn, pkValue, column, newValue);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Valeur mise à jour'),
          duration: Duration(seconds: 2),
        ),
      );
      if (_selectedTable != null) await _loadTable(_selectedTable!);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: ErrorMessage(), backgroundColor: Colors.red),
      );
    }
  }

  /// Add a new column to the selected table.
  /// @return Future<void>
  Future<void> _addColumn() async {
    if (_selectedTable == null) return;
    final nameController = TextEditingController();
    final defaultController = TextEditingController();
    String selectedType = 'TEXT';
    final types = ['TEXT', 'INTEGER', 'REAL', 'BLOB'];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Ajouter une colonne'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: 'Nom de la colonne',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedType,
                  decoration: InputDecoration(
                    labelText: 'Type',
                    border: OutlineInputBorder(),
                  ),
                  items: types
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => selectedType = val);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: defaultController,
                  decoration: InputDecoration(
                    labelText: 'Valeur par défaut (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Le nom de la colonne est requis'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    try {
      final defaultValue = defaultController.text.isEmpty
          ? null
          : defaultController.text;
      await _db.addColumn(
        _selectedTable!,
        nameController.text,
        selectedType,
        defaultValue,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Colonne "${nameController.text}" ajoutée'),
          duration: const Duration(seconds: 2),
        ),
      );
      if (_selectedTable != null) await _loadTable(_selectedTable!);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: ErrorMessage(), backgroundColor: Colors.red),
      );
    }
  }

  /// Reset the entire database by deleting the file and reinitializing.
  /// @return Future<void>
  Future<void> _resetDatabase() async {
    final ok = await _confirmDialog(
      'Supprimer la base de données',
      'Voulez-vous vraiment supprimer la base de données entière ? Cette opération est irréversible et supprimera toutes les tables et données.',
    );
    if (!ok) return;
    try {
      // Ferme et supprime le fichier physique, puis recrée la DB (onCreate sera appelé)
      await _db.deleteDatabaseFile();
      await _db.initDb();
      await _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Base de données réinitialisée'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: ErrorMessage(), backgroundColor: Colors.red),
      );
    }
  }

  /// Refresh list of tables and load the selected table if any.
  /// @return Future<void>
  Future<void> _refresh() async {
    setState(() {
      _loading = true;
    });

    final db = await _db.database;
    // Récupère les tables utilisateur (ignore sqlite_*)
    final tablesQuery = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    final tables = tablesQuery.map((e) => e['name'] as String).toList();
    setState(() {
      _tables = tables;
      if (_selectedTable == null && _tables.isNotEmpty) {
        _selectedTable = _tables.first;
      }
    });

    if (_selectedTable != null) {
      await _loadTable(_selectedTable!);
    } else {
      setState(() {
        _columns = [];
        _rows = [];
        _columnInfo = [];
        _loading = false;
      });
    }
  }

  Future<void> _rebuild() async {
    await DBProvider.instance.rebuildMyCharacters();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Database rebuilt successfully!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// Load column information and rows for a specific table.
  /// @param table table name to load
  /// @return Future<void>
  Future<void> _loadTable(String table) async {
    setState(() {
      _loading = true;
      _selectedTable = table;
    });
    final db = await _db.database;
    // colonnes via PRAGMA
    final pragma = await db.rawQuery("PRAGMA table_info('$table')");
    final cols = pragma.map((c) => (c['name'] as String)).toList();

    // Déterminer la colonne de tri
    String orderByColumn = 'characterName';
    if (!cols.contains('characterName') && cols.contains('name')) {
      orderByColumn = 'name';
    }

    // quelques lignes (limite pour éviter freeze)
    List<Map<String, dynamic>> rows = [];
    try {
      rows = await db.query(
        table,
        orderBy: orderByColumn,
        limit: 200,
      ); // limite configurable
    } catch (e) {
      rows = [];
    }

    setState(() {
      _columns = cols;
      _rows = rows;
      _columnInfo = pragma;
      _loading = false;
    });
  }

  Widget _buildLeftPane() {
    return Container(
      width: 220,
      color: Colors.white.withOpacity(0.03),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                const Text(
                  'Tables',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: _rebuild,
                  icon: const Icon(Icons.build, color: Colors.white70),
                  tooltip: 'Rebuild database',
                ),
                IconButton(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh, color: Colors.white70),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: _tables.length,
              separatorBuilder: (_, __) =>
                  const Divider(color: Colors.white10, height: 1),
              itemBuilder: (context, index) {
                final t = _tables[index];
                final selected = t == _selectedTable;
                return ListTile(
                  dense: true,
                  title: Text(
                    t,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                    ),
                  ),
                  tileColor: selected ? Colors.white10 : null,
                  onTap: () => _loadTable(t),
                  trailing: IconButton(
                    icon: const Icon(
                      Icons.delete,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    tooltip: 'Supprimer la table',
                    onPressed: () => _dropTable(t),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightPane() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_selectedTable == null) {
      return const Center(
        child: Text('No tables found', style: TextStyle(color: Colors.white70)),
      );
    }
    if (_columns.isEmpty) {
      return Center(
        child: Text(
          'Table "$_selectedTable" : no columns',
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }

    // Limiter affichage colonnes si très nombreuses
    final displayCols = _columns.length > 10
        ? _columns.sublist(0, 10)
        : _columns;

    // déterminer colonne clé primaire à utiliser pour suppression (id si présent sinon première colonne affichée)
    final pkColumn = _columns.contains('id') ? 'id' : _columns.first;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Table: $_selectedTable',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _addColumn,
                icon: const Icon(Icons.add),
                label: const Text('Ajouter colonne'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: DataTable(
                  columns: [
                    ...displayCols.map(
                      (c) => DataColumn(
                        label: Text(
                          c,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    ),
                    const DataColumn(
                      label: Text(
                        'Actions',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                  rows: _rows.map((r) {
                    final cells = displayCols.map((c) {
                      final v = r.containsKey(c) ? r[c] : null;
                      return DataCell(
                        Container(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: GestureDetector(
                            onTap: () {
                              final pkValue = r.containsKey(pkColumn)
                                  ? r[pkColumn]
                                  : null;
                              if (pkValue != null) {
                                _editCell(
                                  _selectedTable!,
                                  pkColumn,
                                  pkValue,
                                  c,
                                  v,
                                );
                              }
                            },
                            child: Text(
                              v?.toString() ?? 'NULL',
                              style: const TextStyle(color: Colors.white70),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      );
                    }).toList();

                    // PK value pour suppression
                    final pkValue = r.containsKey(pkColumn)
                        ? r[pkColumn]
                        : null;
                    cells.add(
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.delete_forever,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                              tooltip: 'Supprimer cette entrée',
                              onPressed: pkValue == null
                                  ? null
                                  : () => _deleteRow(
                                      _selectedTable!,
                                      pkColumn,
                                      pkValue,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );

                    return DataRow(cells: cells);
                  }).toList(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${_rows.length} ligne(s) affichées (limité)\nCliquez sur une cellule pour l\'éditer',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: customAppBar(PageType.dev, null, context),
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color.fromRGBO(5, 11, 32, 1),
                  Color.fromRGBO(3, 36, 101, 1),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: Row(
              children: [
                _buildLeftPane(),
                Expanded(child: _buildRightPane()),
              ],
            ),
          ),
          Positioned(
            top: 60,
            right: 16,
            child: Container(
              height: 40,
              width: 40,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5)),
              child: FloatingActionButton(
                backgroundColor: Colors.redAccent,
                onPressed: _resetDatabase,
                tooltip: 'Reset Database',
                child: const Icon(Icons.delete, size: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
