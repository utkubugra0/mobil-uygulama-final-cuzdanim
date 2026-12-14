
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

class Veritabani {
  static final Veritabani instance = Veritabani._();
  Veritabani._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;

    final dbPath = await getDatabasesPath();

    _db = await openDatabase(
      p.join(dbPath, 'campara.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE ayarlar (
            id INTEGER PRIMARY KEY,
            butce REAL NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE harcamalar (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            baslik TEXT NOT NULL,
            kategori TEXT NOT NULL,
            tutar REAL NOT NULL,
            tarih TEXT NOT NULL,
            fis TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE borclar (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kisi TEXT NOT NULL,
            tutar REAL NOT NULL,
            benAlacakliyim INTEGER NOT NULL,
            odendi INTEGER NOT NULL,
            vade TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE abonelikler (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ad TEXT NOT NULL,
            tutar REAL NOT NULL,
            yenilenme TEXT NOT NULL,
            renk INTEGER NOT NULL
          )
        ''');
      },
    );

    return _db!;
  }

  Future<void> kaydet({
    required double butce,
    required List<Map<String, dynamic>> harcamalar,
    required List<Map<String, dynamic>> borclar,
    required List<Map<String, dynamic>> abonelikler,
  }) async {
    final db = await database;

    await db.transaction((txn) async {
      await txn.insert(
        'ayarlar',
        {'id': 1, 'butce': butce},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await txn.delete('harcamalar');
      await txn.delete('borclar');
      await txn.delete('abonelikler');

      final batch = txn.batch();

      for (final h in harcamalar) {
        batch.insert('harcamalar', h);
      }

      for (final b in borclar) {
        batch.insert('borclar', b);
      }

      for (final a in abonelikler) {
        batch.insert('abonelikler', a);
      }

      await batch.commit(noResult: true);
    });
  }

  Future<Map<String, dynamic>> yukle() async {
    final db = await database;

    final ayarlar = await db.query(
      'ayarlar',
      where: 'id = ?',
      whereArgs: [1],
    );

    return {
      'ayarlar': ayarlar,
      'harcamalar': await db.query('harcamalar'),
      'borclar': await db.query('borclar'),
      'abonelikler': await db.query('abonelikler'),
    };
  }
}
