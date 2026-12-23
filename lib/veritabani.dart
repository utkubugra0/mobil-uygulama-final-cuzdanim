import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class Veritabani {
  static final Veritabani instance = Veritabani._();
  Veritabani._();

  Future<Database>? _db;

  // Aynı anda iki çağrı gelse de veritabanı bir kez açılır
  Future<Database> get database => _db ??= _ac();

  Future<Database> _ac() async {
    final dbPath = await getDatabasesPath();

    return openDatabase(
      p.join(dbPath, 'campara.db'),
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE ayarlar (
            id INTEGER PRIMARY KEY,
            butce REAL NOT NULL,
            bildirim INTEGER NOT NULL DEFAULT 1,
            bildirim_gun INTEGER NOT NULL DEFAULT 1,
            bildirim_json TEXT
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
      onUpgrade: (db, eskiSurum, yeniSurum) async {
        final kolonlar = (await db.rawQuery('PRAGMA table_info(ayarlar)'))
            .map((k) => k['name'])
            .toSet();

        const eklenecek = {
          'bildirim': 'INTEGER NOT NULL DEFAULT 1',
          'bildirim_gun': 'INTEGER NOT NULL DEFAULT 1',
          'bildirim_json': 'TEXT',
        };

        for (final e in eklenecek.entries) {
          if (!kolonlar.contains(e.key)) {
            await db.execute(
              'ALTER TABLE ayarlar ADD COLUMN ${e.key} ${e.value}',
            );
          }
        }
      },
    );
  }

  Future<void> kaydet({
    required double butce,
    required List<Map<String, dynamic>> harcamalar,
    required List<Map<String, dynamic>> borclar,
    required List<Map<String, dynamic>> abonelikler,
    Map<String, dynamic> ayar = const {},
  }) async {
    final db = await database;

    await db.transaction((txn) async {
      // Önce güncelle: böylece bildirim ayarları sıfırlanmaz
      final veri = <String, Object?>{'butce': butce, ...ayar};
      final guncellenen = await txn.update(
        'ayarlar',
        veri,
        where: 'id = ?',
        whereArgs: [1],
      );
      if (guncellenen == 0) {
        await txn.insert('ayarlar', {'id': 1, ...veri});
      }

      final batch = txn.batch();

      batch.delete('harcamalar');
      batch.delete('borclar');
      batch.delete('abonelikler');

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

    return {
      'ayarlar': await db.query('ayarlar', where: 'id = ?', whereArgs: [1]),
      'harcamalar': await db.query('harcamalar'),
      'borclar': await db.query('borclar'),
      'abonelikler': await db.query('abonelikler'),
    };
  }
}