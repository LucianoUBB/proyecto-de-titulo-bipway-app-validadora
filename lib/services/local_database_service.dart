import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class LocalDatabaseService {
  static Database? _database;
  static const String _dbName = 'validador_local.db';
  static const int _dbVersion = 1;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _dbName);

    return await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    // Eventos paso-nodo pendientes de sincronizar
    await db.execute('''
      CREATE TABLE pending_paso_nodo (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        viaje_id INTEGER NOT NULL,
        timestamp TEXT NOT NULL,
        sincronizado INTEGER DEFAULT 0,
        intentos INTEGER DEFAULT 0,
        ultimo_intento TEXT,
        error TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    // Log de sincronizaciones
    await db.execute('''
      CREATE TABLE sync_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tipo TEXT NOT NULL,
        registros_enviados INTEGER DEFAULT 0,
        registros_exitosos INTEGER DEFAULT 0,
        registros_fallidos INTEGER DEFAULT 0,
        timestamp TEXT NOT NULL,
        error TEXT
      )
    ''');
  }

  // =====================================================
  // PENDING PASO NODO
  // =====================================================

  static Future<int> insertPasoNodo({required int viajeId}) async {
    final db = await database;
    return await db.insert('pending_paso_nodo', {
      'viaje_id': viajeId,
      'timestamp': DateTime.now().toIso8601String(),
      'sincronizado': 0,
      'intentos': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  static Future<List<Map<String, dynamic>>> getPendingPasoNodo() async {
    final db = await database;
    return await db.query(
      'pending_paso_nodo',
      where: 'sincronizado = 0',
      orderBy: 'created_at ASC',
    );
  }

  static Future<int> getPendingCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM pending_paso_nodo WHERE sincronizado = 0',
    );
    return result.first['count'] as int;
  }

  static Future<void> markSynced(int id) async {
    final db = await database;
    await db.update(
      'pending_paso_nodo',
      {
        'sincronizado': 1,
        'ultimo_intento': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> markSyncedList(List<int> ids) async {
    final db = await database;
    final batch = db.batch();
    for (final id in ids) {
      batch.update(
        'pending_paso_nodo',
        {
          'sincronizado': 1,
          'ultimo_intento': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<void> incrementAttempts(int id) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE pending_paso_nodo SET intentos = intentos + 1, ultimo_intento = ? WHERE id = ?',
      [DateTime.now().toIso8601String(), id],
    );
  }

  static Future<void> markFailed(int id, String error) async {
    final db = await database;
    await db.update(
      'pending_paso_nodo',
      {
        'intentos': 999,
        'ultimo_intento': DateTime.now().toIso8601String(),
        'error': error,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> clearSynced() async {
    final db = await database;
    await db.delete(
      'pending_paso_nodo',
      where: 'sincronizado = 1',
    );
  }

  // =====================================================
  // SYNC LOG
  // =====================================================

  static Future<void> insertSyncLog({
    required String tipo,
    required int enviados,
    required int exitosos,
    required int fallidos,
    String? error,
  }) async {
    final db = await database;
    await db.insert('sync_log', {
      'tipo': tipo,
      'registros_enviados': enviados,
      'registros_exitosos': exitosos,
      'registros_fallidos': fallidos,
      'timestamp': DateTime.now().toIso8601String(),
      'error': error,
    });
  }

  static Future<List<Map<String, dynamic>>> getSyncLog({int limite = 20}) async {
    final db = await database;
    return await db.query(
      'sync_log',
      orderBy: 'timestamp DESC',
      limit: limite,
    );
  }

  // =====================================================
  // UTILIDADES
  // =====================================================

  static Future<Map<String, dynamic>> getStats() async {
    final pending = await getPendingCount();
    return {
      'pending_paso_nodo': pending,
    };
  }

  static Future<void> clearAll() async {
    final db = await database;
    await db.delete('pending_paso_nodo');
    await db.delete('sync_log');
  }
}
