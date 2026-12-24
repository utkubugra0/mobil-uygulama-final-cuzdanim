import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'veritabani.dart';
import 'sesli_ekleme.dart';

// Gerekli paketler:
// flutter pub add image_picker path_provider flutter_local_notifications timezone sqflite path
//
// iOS Info.plist:
//   NSCameraUsageDescription, NSPhotoLibraryUsageDescription
// Android AndroidManifest.xml:
//   <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
//   <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
void main() => runApp(const CamPara());

const cBg1 = Color(0xFF0B1026);
const cBg2 = Color(0xFF3A1C71);
const cAccent = Color(0xFF7DF9C4);
const cPink = Color(0xFFFF8FB1);

const kategoriler = <String, IconData>{
  'Market': CupertinoIcons.cart_fill,
  'Ulaşım': CupertinoIcons.car_fill,
  'Fatura': CupertinoIcons.bolt_fill,
  'Eğlence': CupertinoIcons.game_controller_solid,
  'Sağlık': CupertinoIcons.heart_fill,
  'Diğer': CupertinoIcons.square_grid_2x2_fill,
};

class Harcama {
  String baslik, kategori;
  double tutar;
  DateTime tarih;
  String? fis; // yalnızca dosya adı (tam yol değil)
  Harcama(this.baslik, this.kategori, this.tutar, this.tarih, [this.fis]);

  // SQLite
  Map<String, dynamic> toMap() => {
        'baslik': baslik,
        'kategori': kategori,
        'tutar': tutar,
        'tarih': tarih.toIso8601String(),
        'fis': fis,
      };
  factory Harcama.fromMap(Map<String, dynamic> m) => Harcama(
        m['baslik'],
        m['kategori'],
        (m['tutar'] as num).toDouble(),
        DateTime.parse(m['tarih']),
        m['fis'],
      );
}

// Fiş fotoğraflarının cihazdaki deposu
class FisDeposu {
  static String? _kok;

  static Future<void> baslat() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/fisler');
    if (!await d.exists()) await d.create(recursive: true);
    _kok = d.path;
  }

  static File dosya(String ad) => File('$_kok/$ad');

  static Future<String> kaydet(XFile x) async {
    if (_kok == null) await baslat();
    final ad = 'fis_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await File(x.path).copy('$_kok/$ad');
    return ad;
  }

  static Future<void> sil(String? ad) async {
    if (ad == null || _kok == null) return;
    try {
      final f = dosya(ad);
      if (await f.exists()) await f.delete();
    } catch (_) {} // silme hatası uygulamayı etkilemesin
  }

  // Hiçbir kayda bağlı olmayan artık dosyaları temizle
  static Future<void> temizle(Set<String> kullanilan) async {
    if (_kok == null) return;
    try {
      await for (final e in Directory(_kok!).list()) {
        if (e is File && !kullanilan.contains(e.uri.pathSegments.last)) {
          await e.delete();
        }
      }
    } catch (_) {}
  }
}

// ---------- BİLDİRİM AYARLARI (kalıcı) ----------
class BildirimAyar {
  BildirimAyar();

  bool acik = true; // ana şalter
  int saat = 9, dakika = 0; // bildirim saati
  Set<int> gunler = {0, 1}; // abonelik için: 0 = yenilenme günü, n = n gün önce
  bool borc = true; // borç / alacak vadeleri
  bool butce = true; // bütçe uyarıları
  Set<String> sessiz = {}; // bildirimi kapatılan abonelik adları

  // Bütçe uyarısının aynı ay içinde tekrar tekrar gelmemesi için
  String butceAy = '';
  int butceSeviye = 0; // 0: normal, 1: %80, 2: %100

  Map<String, dynamic> toJson() => {
        'acik': acik,
        'saat': saat,
        'dakika': dakika,
        'gunler': gunler.toList(),
        'borc': borc,
        'butce': butce,
        'sessiz': sessiz.toList(),
        'butceAy': butceAy,
        'butceSeviye': butceSeviye,
      };

  factory BildirimAyar.fromJson(Map<String, dynamic> m) {
    final a = BildirimAyar()
      ..acik = (m['acik'] as bool?) ?? true
      ..saat = (m['saat'] as num?)?.toInt() ?? 9
      ..dakika = (m['dakika'] as num?)?.toInt() ?? 0
      ..borc = (m['borc'] as bool?) ?? true
      ..butce = (m['butce'] as bool?) ?? true
      ..butceAy = (m['butceAy'] as String?) ?? ''
      ..butceSeviye = (m['butceSeviye'] as num?)?.toInt() ?? 0;
    final g = (m['gunler'] as List?)?.map((e) => (e as num).toInt()).toSet();
    a.gunler = (g == null || g.isEmpty) ? {0, 1} : g;
    a.sessiz = (m['sessiz'] as List?)?.map((e) => e.toString()).toSet() ?? <String>{};
    return a;
  }
}

// Planlanacak tek bir bildirim
class _Plan {
  final int id;
  final String baslik, metin;
  final tz.TZDateTime zaman;
  _Plan(this.id, this.baslik, this.metin, this.zaman);
}

// Yerel bildirim servisi
class Bildirim {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _hazir = false;

  static const _detay = NotificationDetails(
    android: AndroidNotificationDetails(
      'abonelik_hatirlatici',
      'Hatırlatıcılar',
      channelDescription: 'Abonelik, borç ve bütçe hatırlatıcıları',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  static Future<void> baslat() async {
    if (_hazir) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    await _p.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          // İzni kendimiz isteyeceğiz (açılışta değil, uygun anda)
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _hazir = true;
  }

  // true: izin var, false: reddedildi
  static Future<bool> izinIste() async {
    await baslat();
    bool ok = true;
    final ios = _p.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    final android = _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      ok = await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    }
    if (android != null) {
      ok = await android.requestNotificationsPermission() ?? true;
    }
    return ok;
  }

  static Future<void> hepsiniIptal() async {
    await baslat();
    await _p.cancelAll();
  }

  static Future<void> planla(_Plan p) async {
    await _p.zonedSchedule(
      id: p.id,
      title: p.baslik,
      body: p.metin,
      scheduledDate: p.zaman,
      notificationDetails: _detay,
      // Tam zamanlı alarm izni gerektirmez
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  // Anında bildirim (bütçe uyarısı / test)
  static Future<void> hemen(int id, String baslik, String metin) async {
    try {
      await baslat();
      await _p.show(id: id, title: baslik, body: metin, notificationDetails: _detay);
    } catch (_) {}
  }
}

class Borc {
  String kisi;
  double tutar;
  bool benAlacakliyim, odendi = false;
  DateTime? vade;
  Borc(this.kisi, this.tutar, this.benAlacakliyim, [this.vade]);

  // SQLite
  Map<String, dynamic> toMap() => {
        'kisi': kisi,
        'tutar': tutar,
        'benAlacakliyim': benAlacakliyim ? 1 : 0,
        'odendi': odendi ? 1 : 0,
        'vade': vade?.toIso8601String(),
      };
  factory Borc.fromMap(Map<String, dynamic> m) => Borc(
        m['kisi'],
        (m['tutar'] as num).toDouble(),
        m['benAlacakliyim'] == 1,
        m['vade'] == null ? null : DateTime.parse(m['vade']),
      )..odendi = m['odendi'] == 1;
}

class Abonelik {
  String ad;
  double tutar;
  DateTime yenilenme;
  Color renk;
  Abonelik(this.ad, this.tutar, this.yenilenme, this.renk);

  // SQLite
  Map<String, dynamic> toMap() => {
        'ad': ad,
        'tutar': tutar,
        'yenilenme': yenilenme.toIso8601String(),
        'renk': renk.value,
      };
  factory Abonelik.fromMap(Map<String, dynamic> m) => Abonelik(
        m['ad'],
        (m['tutar'] as num).toDouble(),
        DateTime.parse(m['yenilenme']),
        Color(m['renk']),
      );

  int get kalanGun {
    final n = DateTime.now();
    return DateTime(yenilenme.year, yenilenme.month, yenilenme.day)
        .difference(DateTime(n.year, n.month, n.day))
        .inDays;
  }
}

class CamPara extends StatelessWidget {
  const CamPara({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'CamPara',
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: '.SF Pro Text',
          useMaterial3: true,
        ),
        home: const Ana(),
      );
}

class Ana extends StatefulWidget {
  const Ana({super.key});
  @override
  State<Ana> createState() => _AnaState();
}

class _AnaState extends State<Ana> with WidgetsBindingObserver {
  int sekme = 0;
  double butce = 25000;

  // Bildirim ayarları
  BildirimAyar bAyar = BildirimAyar();
  bool get bildirimAcik => bAyar.acik;
  int planliSayi = 0; // şu an planlanmış bildirim sayısı
  bool _yuklendi = false;
  VoidCallback? _panelSet; // açık ayar panelini yenilemek için

  // Abonelik hatırlatma seçenekleri: 0 = yenilenme günü, n = n gün önce
  static const _gunSecenek = [0, 1, 2, 3, 7];
  static const _maxPlan = 60; // iOS en fazla 64 bekleyen bildirim tutar

  final harcamalar = <Harcama>[
    Harcama('Migros', 'Market', 842.5, DateTime.now()),
    Harcama('Akbil', 'Ulaşım', 300, DateTime.now()),
    Harcama('Elektrik', 'Fatura', 615, DateTime.now()),
  ];
  final borclar = <Borc>[
    Borc('Ahmet', 1500, true),
    Borc('Kredi kartı', 4200, false),
  ];
  final abonelikler = <Abonelik>[
    Abonelik('Netflix', 229.99, DateTime.now().add(const Duration(days: 2)), const Color(0xFFE50914)),
    Abonelik('Spotify', 59.99, DateTime.now().add(const Duration(days: 9)), const Color(0xFF1DB954)),
    Abonelik('İnternet', 459, DateTime.now().add(const Duration(days: 17)), const Color(0xFF5AC8FA)),
  ];

  final _picker = ImagePicker();

  // ---------- KALICI KAYIT (SQLite) ----------
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    yukle();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Uygulama arka plandan dönünce: geçen abonelikleri bir sonraki aya taşı + yeniden planla
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _yuklendi) {
      if (_yenilenmeleriIlerlet()) veriKaydet();
      if (mounted) setState(() {});
      bildirimleriPlanla();
    }
  }

  Future<void> yukle() async {
    try {
      await FisDeposu.baslat();
    } catch (_) {}

    await _bildirimKolonlariniHazirla();
    final veri = await Veritabani.instance.yukle();
    final ayarlar = veri['ayarlar'] as List;

    if (ayarlar.isNotEmpty) {
      // DB doluysa oradan oku
      _doldur(veri);
    } else {
      // İlk açılış: örnek veriler listede, DB'ye yaz
      await veriKaydet();
    }

    // Tarihi geçen abonelikleri otomatik bir sonraki aya taşı
    if (_yenilenmeleriIlerlet()) {
      if (mounted) setState(() {});
      await veriKaydet();
    }
    _yuklendi = true;

    // Hiçbir kayda bağlı olmayan artık fotoğrafları temizle
    FisDeposu.temizle(harcamalar.map((h) => h.fis).whereType<String>().toSet());

    // ilk açılışta da (örnek verilerle) bildirimleri hazırla
    bildirimBaslat();
  }

  Future<void> _bildirimKolonlariniHazirla() async {
    final db = await Veritabani.instance.database;
    final kolonlar = (await db.rawQuery('PRAGMA table_info(ayarlar)'))
        .map((kolon) => kolon['name'])
        .toSet();

    if (!kolonlar.contains('bildirim')) {
      await db.execute(
        'ALTER TABLE ayarlar ADD COLUMN bildirim INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (!kolonlar.contains('bildirim_gun')) {
      await db.execute(
        'ALTER TABLE ayarlar ADD COLUMN bildirim_gun INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (!kolonlar.contains('bildirim_json')) {
      await db.execute('ALTER TABLE ayarlar ADD COLUMN bildirim_json TEXT');
    }
  }

  void _doldur(Map<String, dynamic> v) {
    final ayar = (v['ayarlar'] as List).first as Map<String, dynamic>;
    if (!mounted) return;

    // Yeni ayarlar JSON'da; yoksa eski sütunlardan türet
    BildirimAyar yeni;
    final js = ayar['bildirim_json'];
    try {
      if (js is String && js.isNotEmpty) {
        yeni = BildirimAyar.fromJson(jsonDecode(js) as Map<String, dynamic>);
      } else {
        final gun = (ayar['bildirim_gun'] as num?)?.toInt() ?? 1;
        yeni = BildirimAyar()
          ..acik = (ayar['bildirim'] ?? 1) == 1
          ..gunler = {0, if (_gunSecenek.contains(gun) && gun > 0) gun else 1};
      }
    } catch (_) {
      yeni = BildirimAyar();
    }

    setState(() {
      butce = (ayar['butce'] as num).toDouble();
      bAyar = yeni;
      harcamalar
        ..clear()
        ..addAll((v['harcamalar'] as List).map((e) => Harcama.fromMap(e as Map<String, dynamic>)));
      borclar
        ..clear()
        ..addAll((v['borclar'] as List).map((e) => Borc.fromMap(e as Map<String, dynamic>)));
      abonelikler
        ..clear()
        ..addAll((v['abonelikler'] as List).map((e) => Abonelik.fromMap(e as Map<String, dynamic>)));
    });
  }

  Future<void> veriKaydet() async {
    await Veritabani.instance.kaydet(
      butce: butce,
      harcamalar: harcamalar.map((e) => e.toMap()).toList(),
      borclar: borclar.map((e) => e.toMap()).toList(),
      abonelikler: abonelikler.map((e) => e.toMap()).toList(),
    );

    final db = await Veritabani.instance.database;
    final onceki = bAyar.gunler.where((g) => g > 0).toList()..sort();
    await db.update(
      'ayarlar',
      {
        'bildirim': bAyar.acik ? 1 : 0,
        'bildirim_gun': onceki.isEmpty ? 1 : onceki.first,
        'bildirim_json': jsonEncode(bAyar.toJson()),
      },
      where: 'id = ?',
      whereArgs: [1],
    );
  }

  // setState + otomatik kaydet + bütçe kontrolü + bildirimleri yeniden planla
  void guncelle(VoidCallback f) {
    setState(f);
    _butceKontrol();
    veriKaydet();
    bildirimleriPlanla();
  }

  // ---------- ABONELİK TARİHİ: OTOMATİK AYLIK YENİLEME ----------
  DateTime _ayEkle(DateTime d) {
    final y = d.month == 12 ? d.year + 1 : d.year;
    final m = d.month == 12 ? 1 : d.month + 1;
    final sonGun = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > sonGun ? sonGun : d.day);
  }

  // Yenilenme tarihi geçmiş abonelikleri bir sonraki aya taşır. Değişen olduysa true.
  bool _yenilenmeleriIlerlet() {
    bool degisti = false;
    for (final a in abonelikler) {
      int guvenlik = 0;
      while (a.kalanGun < 0 && guvenlik++ < 240) {
        a.yenilenme = _ayEkle(a.yenilenme);
        degisti = true;
      }
    }
    return degisti;
  }

  // ---------- BİLDİRİMLER ----------
  String get saatYazi =>
      '${bAyar.saat.toString().padLeft(2, '0')}:${bAyar.dakika.toString().padLeft(2, '0')}';

  Future<void> bildirimBaslat() async {
    try {
      await Bildirim.baslat();
      if (bAyar.acik) await Bildirim.izinIste();
    } catch (_) {}
    await bildirimleriPlanla();
  }

  // Aynı anda iki planlama çakışmasın
  bool _planMesgul = false, _planTekrar = false;

  Future<void> bildirimleriPlanla() async {
    if (_planMesgul) {
      _planTekrar = true;
      return;
    }
    _planMesgul = true;
    try {
      do {
        _planTekrar = false;
        await _planIc();
      } while (_planTekrar);
    } finally {
      _planMesgul = false;
    }
  }

  tz.TZDateTime _zaman(DateTime gun, int once) {
    final b = DateTime(gun.year, gun.month, gun.day).subtract(Duration(days: once));
    return tz.TZDateTime(tz.local, b.year, b.month, b.day, bAyar.saat, bAyar.dakika);
  }

  String _nGunMetni(int n) => n == 0 ? 'bugün' : (n == 1 ? 'yarın' : '$n gün sonra');

  Future<void> _planIc() async {
    try {
      await Bildirim.hepsiniIptal();
      if (!bAyar.acik) {
        if (mounted) setState(() => planliSayi = 0);
        _panelSet?.call();
        return;
      }

      final simdi = tz.TZDateTime.now(tz.local);
      final liste = <_Plan>[];

      // 1) Abonelikler: seçilen günlerde (yenilenme günü ve/veya N gün önce)
      for (int i = 0; i < abonelikler.length; i++) {
        final a = abonelikler[i];
        if (bAyar.sessiz.contains(a.ad)) continue;
        for (final n in bAyar.gunler) {
          final idx = _gunSecenek.indexOf(n);
          if (idx < 0) continue;
          final z = _zaman(a.yenilenme, n);
          if (!z.isAfter(simdi)) continue;
          liste.add(_Plan(
            i * 10 + idx,
            n == 0 ? 'Bugün yenileniyor' : 'Abonelik hatırlatıcısı',
            n == 0
                ? '${a.ad} aboneliğin bugün yenileniyor (${tl(a.tutar)}).'
                : '${a.ad} aboneliğin ${_nGunMetni(n)} yenilenecek (${tl(a.tutar)}).',
            z,
          ));
        }
      }

      // 2) Borç / alacak vadeleri: vade günü ve 1 gün önce (ödenmemişler)
      if (bAyar.borc) {
        for (int i = 0; i < borclar.length; i++) {
          final b = borclar[i];
          if (b.odendi || b.vade == null) continue;
          for (final n in const [0, 1]) {
            final z = _zaman(b.vade!, n);
            if (!z.isAfter(simdi)) continue;
            liste.add(_Plan(
              5000 + i * 2 + n,
              b.benAlacakliyim ? 'Alacak vadesi' : 'Borç ödeme günü',
              b.benAlacakliyim
                  ? '${b.kisi} kişisinden ${tl(b.tutar)} alacağının vadesi ${_nGunMetni(n)}.'
                  : '${b.kisi} borcunun (${tl(b.tutar)}) vadesi ${_nGunMetni(n)}.',
              z,
            ));
          }
        }
      }

      // En yakın olanları öncele, işletim sistemi sınırını aşma
      liste.sort((x, y) => x.zaman.compareTo(y.zaman));
      final secilen = liste.take(_maxPlan).toList();
      for (final p in secilen) {
        await Bildirim.planla(p);
      }
      if (mounted) setState(() => planliSayi = secilen.length);
      _panelSet?.call();
    } catch (_) {} // bildirim hatası uygulamayı etkilemesin
  }

  // Bütçe eşiği (%80 / %100) aşılınca anında uyarır; ay başına seviye başına bir kez
  void _butceKontrol() {
    if (!bAyar.acik || !bAyar.butce || butce <= 0) return;
    final n = DateTime.now();
    final ay = '${n.year}-${n.month}';
    if (bAyar.butceAy != ay) {
      bAyar.butceAy = ay;
      bAyar.butceSeviye = 0;
    }
    final oran = harcanan / butce;
    final seviye = oran >= 1 ? 2 : (oran >= .8 ? 1 : 0);
    if (seviye > bAyar.butceSeviye) {
      Bildirim.hemen(
        9000 + seviye,
        seviye == 2 ? 'Bütçeni aştın!' : 'Bütçe uyarısı',
        seviye == 2
            ? 'Aylık bütçen (${tl(butce)}) doldu. Harcamalarına dikkat et.'
            : 'Bütçenin %${(oran * 100).toStringAsFixed(0)} kadarını kullandın.',
      );
    }
    bAyar.butceSeviye = seviye;
  }

  Future<void> bildirimDegistir(bool v) async {
    if (v) {
      bool ok = false;
      try {
        ok = await Bildirim.izinIste();
      } catch (_) {}
      if (!ok) {
        _mesaj('Bildirim izni kapalı. Ayarlar > CamPara bölümünden açabilirsin.');
        return;
      }
    }
    guncelle(() => bAyar.acik = v);
  }

  Future<void> testBildirimi() async {
    bool ok = false;
    try {
      ok = await Bildirim.izinIste();
    } catch (_) {}
    if (!ok) {
      _mesaj('Bildirim izni kapalı. Ayarlar > CamPara bölümünden açabilirsin.');
      return;
    }
    await Bildirim.hemen(9999, 'CamPara', 'Bildirimler düzgün çalışıyor 🎉');
  }

  double get toplamHarcama => harcamalar.fold(0, (a, b) => a + b.tutar);
  double get aboToplam => abonelikler.fold(0, (a, b) => a + b.tutar);
  double get harcanan => toplamHarcama + aboToplam;

  String tl(double v) {
    final s = v.toStringAsFixed(2).split('.');
    final t = s[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
    return '₺$t,${s[1]}';
  }

  @override
  Widget build(BuildContext context) {
    final sayfalar = [ozet(), harcamaSayfasi(), borcSayfasi(), aboSayfasi()];
    return Scaffold(
      extendBody: true,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cBg1, cBg2, Color(0xFF0F4C5C)],
          ),
        ),
        child: Stack(children: [
          Positioned(top: -80, right: -60, child: blob(cPink.withOpacity(.35), 260)),
          Positioned(bottom: 120, left: -90, child: blob(cAccent.withOpacity(.25), 280)),
          SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: KeyedSubtree(key: ValueKey(sekme), child: sayfalar[sekme]),
            ),
          ),
          // SAĞ ÜST: bildirim merkezi ikonu (planlı bildirim sayısı rozetiyle)
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 12, right: 18),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: bildirimAyarlari,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      cam(
                        radius: 16,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            bildirimAcik ? CupertinoIcons.bell_fill : CupertinoIcons.bell_slash_fill,
                            size: 20,
                            color: bildirimAcik ? cAccent : Colors.white54,
                          ),
                        ),
                      ),
                      if (bildirimAcik && planliSayi > 0)
                        Positioned(
                          top: -4,
                          right: -4,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cPink,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              '$planliSayi',
                              style: const TextStyle(
                                color: Color(0xFF0B1026),
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
     floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: sesliEkle,
            child: cam(
              radius: 30,
              child: const SizedBox(width: 60, height: 60, child: Icon(CupertinoIcons.mic_fill, size: 26, color: cAccent)),
            ),
          ),
          if (sekme != 0) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: ekle,
              child: cam(
                radius: 30,
                child: const SizedBox(width: 60, height: 60, child: Icon(CupertinoIcons.add, size: 28)),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
        child: cam(
          radius: 30,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              nav(0, CupertinoIcons.chart_pie_fill, 'Özet'),
              nav(1, CupertinoIcons.creditcard_fill, 'Harcama'),
              nav(2, CupertinoIcons.arrow_right_arrow_left, 'Borç'),
              nav(3, CupertinoIcons.repeat, 'Abonelik'),
            ],
          ),
        ),
      ),
    );
  }

  Widget blob(Color c, double s) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 70, sigmaY: 70), child: const SizedBox()),
      );

  Widget nav(int i, IconData ic, String t) {
    final a = sekme == i;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => sekme = i),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 22, color: a ? cAccent : Colors.white54),
          const SizedBox(height: 3),
          Text(t,
              style: TextStyle(
                  fontSize: 11,
                  color: a ? cAccent : Colors.white54,
                  fontWeight: a ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
    );
  }

  Widget cam({required Widget child, double radius = 24, EdgeInsets? padding}) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withOpacity(.20), Colors.white.withOpacity(.06)],
              ),
              border: Border.all(color: Colors.white.withOpacity(.28), width: 1),
            ),
            child: child,
          ),
        ),
      );

  Widget baslik(String t, [String? alt]) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -.8)),
          if (alt != null) Text(alt, style: const TextStyle(color: Colors.white60, fontSize: 15)),
        ]),
      );

  // ---------- BİLDİRİM MERKEZİ (sağ üst zil ikonuna basınca) ----------
  void bildirimAyarlari() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        _panelSet = () {
          if (ctx.mounted) set(() {});
        };

        // Ayarı değiştir + kaydet + yeniden planla + paneli yenile
        void degis(VoidCallback f) {
          guncelle(f);
          set(() {});
        }

        final acik = bAyar.acik;

        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .9),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [const Color(0xFF2A1F5C).withOpacity(.88), const Color(0xFF120D30).withOpacity(.95)],
                ),
                border: Border(top: BorderSide(color: Colors.white.withOpacity(.25))),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 5,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Bildirimler',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      acik ? 'Şu an $planliSayi bildirim planlı.' : 'Tüm bildirimler kapalı.',
                      style: const TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                    const SizedBox(height: 18),

                    // ANA ŞALTER
                    grup([
                      anahtarSatiri(
                        CupertinoIcons.bell_fill,
                        'Bildirimlere izin ver',
                        'Hepsini tek yerden aç / kapat',
                        acik,
                        (v) async {
                          await bildirimDegistir(v);
                          if (ctx.mounted) set(() {});
                        },
                      ),
                    ]),

                    if (acik) ...[
                      // NE ZAMAN
                      etiket('NE ZAMAN?'),
                      grup([
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => saatSec(() => set(() {})),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(children: [
                              const Icon(CupertinoIcons.clock_fill, size: 20, color: cAccent),
                              const SizedBox(width: 14),
                              const Expanded(child: Text('Hatırlatma saati', style: TextStyle(fontSize: 16))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: cAccent.withOpacity(.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(saatYazi,
                                    style: const TextStyle(
                                        color: cAccent, fontWeight: FontWeight.w700, fontSize: 15)),
                              ),
                            ]),
                          ),
                        ),
                      ]),

                      // ABONELİK GÜNLERİ (çoklu seçim)
                      etiket('ABONELİK YENİLENMESİ İÇİN'),
                      Wrap(
                        runSpacing: 8,
                        children: [
                          for (final n in _gunSecenek)
                            chip(
                              null,
                              n == 0 ? 'Yenilenme günü' : '$n gün önce',
                              bAyar.gunler.contains(n),
                              () {
                                if (bAyar.gunler.contains(n)) {
                                  if (bAyar.gunler.length > 1) degis(() => bAyar.gunler.remove(n));
                                } else {
                                  degis(() => bAyar.gunler.add(n));
                                }
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Birden fazla seçebilirsin. En az biri açık kalmalı.',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),

                      // NELERİ HATIRLATAYIM
                      etiket('NELERİ HATIRLATAYIM?'),
                      grup([
                        anahtarSatiri(
                          CupertinoIcons.arrow_right_arrow_left,
                          'Borç ve alacak vadeleri',
                          'Vade günü ve 1 gün öncesi',
                          bAyar.borc,
                          (v) => degis(() => bAyar.borc = v),
                          renk: cPink,
                        ),
                        anahtarSatiri(
                          CupertinoIcons.exclamationmark_triangle_fill,
                          'Bütçe uyarıları',
                          '%80 ve %100\'e ulaşınca anında',
                          bAyar.butce,
                          (v) => degis(() => bAyar.butce = v),
                          renk: const Color(0xFFFFC66D),
                        ),
                      ]),

                      // ABONELİK BAZLI
                      etiket('ABONELİKLER'),
                      if (abonelikler.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Text('Henüz abonelik yok.', style: TextStyle(color: Colors.white38, fontSize: 13)),
                        )
                      else
                        grup([
                          for (final a in abonelikler)
                            anahtarSatiri(
                              CupertinoIcons.repeat,
                              a.ad,
                              '${tl(a.tutar)} · ${tarihYaz(a.yenilenme)}',
                              !bAyar.sessiz.contains(a.ad),
                              (v) => degis(() => v ? bAyar.sessiz.remove(a.ad) : bAyar.sessiz.add(a.ad)),
                              renk: a.renk,
                            ),
                        ]),

                      // TEST
                      const SizedBox(height: 22),
                      GestureDetector(
                        onTap: testBildirimi,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: cAccent.withOpacity(.14),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: cAccent.withOpacity(.35)),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.paperplane_fill, size: 16, color: cAccent),
                              SizedBox(width: 8),
                              Text('Test bildirimi gönder',
                                  style: TextStyle(color: cAccent, fontWeight: FontWeight.w700, fontSize: 15)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    ).whenComplete(() => _panelSet = null);
  }

  // Ayar paneli satırı: ikon + başlık + alt metin + anahtar
  Widget anahtarSatiri(IconData ic, String baslik, String alt, bool v, ValueChanged<bool> onChanged,
          {Color renk = cAccent}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: renk.withOpacity(.16), borderRadius: BorderRadius.circular(11)),
            child: Icon(ic, size: 18, color: renk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(alt, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
          ),
          CupertinoSwitch(value: v, activeTrackColor: cAccent, onChanged: onChanged),
        ]),
      );

  // Saat seçici (tekerlekli, 24 saat)
  Future<void> saatSec(VoidCallback panelYenile) {
    DateTime secili = DateTime(2020, 1, 1, bAyar.saat, bAyar.dakika);
    return showCupertinoModalPopup(
      context: context,
      builder: (ctx) => Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: Container(
              height: 330,
              color: const Color(0xFF1B1440).withOpacity(.92),
              child: Column(children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: CupertinoButton(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tamam',
                        style: TextStyle(color: cAccent, fontWeight: FontWeight.w700, fontSize: 17)),
                  ),
                ),
                Expanded(
                  child: CupertinoTheme(
                    data: const CupertinoThemeData(brightness: Brightness.dark),
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.time,
                      use24hFormat: true,
                      initialDateTime: secili,
                      onDateTimeChanged: (d) => secili = d,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    ).then((_) {
      if (secili.hour != bAyar.saat || secili.minute != bAyar.dakika) {
        guncelle(() {
          bAyar.saat = secili.hour;
          bAyar.dakika = secili.minute;
        });
        panelYenile();
      }
    });
  }

  // ---------- ÖZET ----------
  Widget ozet() {
    final oran = (harcanan / butce).clamp(0.0, 1.0);
    final kalan = butce - harcanan;

    final kat = <String, double>{};
    for (final h in harcamalar) {
      kat[h.kategori] = (kat[h.kategori] ?? 0) + h.tutar;
    }

    final yakin = [...abonelikler]..sort((a, b) => a.kalanGun.compareTo(b.kalanGun));

    final sonHarcamalar = [...harcamalar]..sort((a, b) => b.tarih.compareTo(a.tarih));

    return ListView(
      padding: const EdgeInsets.only(bottom: 140),
      children: [
        // ÜST BAŞLIK
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'HOŞ GELDİN',
                      style: TextStyle(
                        color: cAccent,
                        fontSize: 11,
                        letterSpacing: 2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Cüzdanım',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    Text(
                      'Finansal durumun kontrol altında.',
                      style: TextStyle(
                        color: Colors.white.withOpacity(.55),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // ANA BÜTÇE KARTI
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 30,
            child: Container(
              padding: const EdgeInsets.all(23),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF6852A8).withOpacity(.40),
                    const Color(0xFF172C4C).withOpacity(.65),
                    const Color(0xFF0D172E).withOpacity(.35),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'AYLIK BÜTÇE',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      GestureDetector(
                        onTap: butceDuzenle,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            CupertinoIcons.pencil,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Kullanılabilir bakiye',
                    style: TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                  const SizedBox(height: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tl(kalan < 0 ? 0 : kalan),
                      style: const TextStyle(
                        fontSize: 39,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 25),

                  // İLERLEME
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Bütçe kullanımı',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      Text(
                        '%${(oran * 100).toStringAsFixed(0)}',
                        style: const TextStyle(
                          color: cAccent,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: oran),
                      duration: const Duration(milliseconds: 1000),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, child) {
                        return LinearProgressIndicator(
                          value: value,
                          minHeight: 11,
                          backgroundColor: Colors.white.withOpacity(.12),
                          valueColor: AlwaysStoppedAnimation(
                            oran > .85 ? cPink : cAccent,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 19),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TOPLAM BÜTÇE',
                            style: TextStyle(color: Colors.white54, fontSize: 10),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tl(butce),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'TOPLAM HARCAMA',
                            style: TextStyle(color: Colors.white54, fontSize: 10),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tl(harcanan),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: cPink,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // UYARI
        if (oran >= 0.8)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: cam(
              radius: 18,
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.exclamationmark_triangle_fill,
                    color: oran >= 1 ? cPink : const Color(0xFFFFC66D),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      oran >= 1
                          ? 'Bütçeni aştın! Harcamalarına dikkat et.'
                          : 'Bütçenin %${(oran * 100).toStringAsFixed(0)} kadarını kullandın.',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // İSTATİSTİK KARTLARI
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: mini(
                  'Abonelikler',
                  tl(aboToplam),
                  CupertinoIcons.repeat,
                  cPink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: mini(
                  'Alacaklarım',
                  tl(borclar
                      .where((b) => b.benAlacakliyim && !b.odendi)
                      .fold(0.0, (a, b) => a + b.tutar)),
                  CupertinoIcons.arrow_down_left,
                  cAccent,
                ),
              ),
            ],
          ),
        ),

        // YAKLAŞAN ABONELİK
        if (yakin.isNotEmpty) ...[
          sekmeBaslik('Yaklaşan ödemeler'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: aboKart(yakin.first),
          ),
        ],

        // KATEGORİLER
        sekmeBaslik('Harcama dağılımı'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 24,
            padding: const EdgeInsets.all(20),
            child: kat.isEmpty
                ? const Text(
                    'Henüz harcama bulunmuyor.',
                    style: TextStyle(color: Colors.white60),
                  )
                : Column(
                    children: [
                      ...kat.entries.map((e) {
                        final p = toplamHarcama > 0 ? e.value / toplamHarcama : 0.0;

                        final renkler = [
                          cAccent,
                          cPink,
                          const Color(0xFFB69CFF),
                          const Color(0xFFFFC66D),
                          const Color(0xFF64D2FF),
                          const Color(0xFFFF7D7D),
                        ];

                        final renk = renkler[kat.keys.toList().indexOf(e.key) % renkler.length];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 19),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    kategoriler[e.key] ?? CupertinoIcons.circle,
                                    color: renk,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      e.key,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    tl(e.value),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: LinearProgressIndicator(
                                  value: p,
                                  minHeight: 7,
                                  backgroundColor: Colors.white12,
                                  valueColor: AlwaysStoppedAnimation(renk),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
          ),
        ),

        // SON HARCAMALAR
        sekmeBaslik('Son harcamalar'),
        if (sonHarcamalar.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Henüz harcama eklenmedi.',
              style: TextStyle(color: Colors.white60),
            ),
          )
        else
          ...sonHarcamalar.take(3).map((h) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: cam(
                radius: 20,
                padding: const EdgeInsets.all(13),
                child: Row(
                  children: [
                    ikon(kategoriler[h.kategori] ?? CupertinoIcons.square_grid_2x2),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.baslik,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            '${h.kategori} · ${tarihYaz(h.tarih)}',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (h.fis != null)
                      GestureDetector(
                        onTap: () => fisGoster(h.fis!),
                        child: const Padding(
                          padding: EdgeInsets.only(right: 10),
                          child: Icon(CupertinoIcons.doc_text_viewfinder, color: cAccent, size: 20),
                        ),
                      ),
                    Text(
                      '-${tl(h.tutar)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cPink,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget sekmeBaslik(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(26, 24, 26, 10),
        child: Text(t, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      );

  Widget mini(String t, String v, IconData ic, Color c) => cam(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ic, color: c, size: 22),
          const SizedBox(height: 10),
          Text(v, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(t, style: const TextStyle(color: Colors.white60, fontSize: 13)),
        ]),
      );

  // ---------- HARCAMA ----------
  Widget harcamaSayfasi() {
    final sirali = [...harcamalar]..sort((a, b) => b.tarih.compareTo(a.tarih));

    final kategorilerim = <String, double>{};

    for (final h in harcamalar) {
      kategorilerim[h.kategori] = (kategorilerim[h.kategori] ?? 0) + h.tutar;
    }

    final buAy = harcamalar
        .where((h) => h.tarih.year == DateTime.now().year && h.tarih.month == DateTime.now().month)
        .toList();

    final buAyToplam = buAy.fold(0.0, (a, b) => a + b.tutar);

    final renkler = [
      cAccent,
      cPink,
      const Color(0xFFB69CFF),
      const Color(0xFFFFC66D),
      const Color(0xFF64D2FF),
      const Color(0xFFFF7D7D),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 150),
      children: [
        // BAŞLIK
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 25, 24, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'FİNANSAL TAKİP',
                style: TextStyle(
                  color: cAccent,
                  fontSize: 11,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Harcamalar',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Tüm harcamaların tek yerde.',
                style: TextStyle(
                  color: Colors.white.withOpacity(.55),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),

        // TOPLAM HARCAMA KARTI
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 28,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF6852A8).withOpacity(.45),
                    const Color(0xFF172C4C).withOpacity(.65),
                    const Color(0xFF0D172E).withOpacity(.4),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOPLAM HARCAMA',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cPink.withOpacity(.15),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(
                          CupertinoIcons.creditcard_fill,
                          color: cPink,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tl(toplamHarcama),
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    height: 1,
                    color: Colors.white.withOpacity(.15),
                  ),
                  const SizedBox(height: 17),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'BU AY',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              tl(buAyToplam),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: cAccent.withOpacity(.13),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${harcamalar.length} kayıt',
                          style: const TextStyle(
                            color: cAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // KATEGORİ DAĞILIMI
        sekmeBaslik('Harcama dağılımı'),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 22,
            padding: const EdgeInsets.all(18),
            child: kategorilerim.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: Center(
                      child: Text(
                        'Henüz harcama bulunmuyor.',
                        style: TextStyle(color: Colors.white60),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (int i = 0; i < kategorilerim.entries.length; i++)
                        Builder(
                          builder: (context) {
                            final e = kategorilerim.entries.elementAt(i);

                            final oran = toplamHarcama > 0 ? e.value / toplamHarcama : 0.0;

                            final renk = renkler[i % renkler.length];

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 19),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: renk.withOpacity(.15),
                                          borderRadius: BorderRadius.circular(11),
                                        ),
                                        child: Icon(
                                          kategoriler[e.key] ?? CupertinoIcons.circle,
                                          color: renk,
                                          size: 19,
                                        ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              e.key,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 14,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '%${(oran * 100).toStringAsFixed(0)}',
                                              style: const TextStyle(
                                                color: Colors.white54,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text(
                                        tl(e.value),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(20),
                                    child: LinearProgressIndicator(
                                      value: oran,
                                      minHeight: 7,
                                      backgroundColor: Colors.white12,
                                      valueColor: AlwaysStoppedAnimation(renk),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
          ),
        ),

        // TÜM HARCAMALAR
        sekmeBaslik('Tüm harcamalar'),

        if (sirali.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              padding: const EdgeInsets.all(25),
              child: const Column(
                children: [
                  Icon(
                    CupertinoIcons.creditcard,
                    size: 38,
                    color: cAccent,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Henüz harcama eklenmedi.',
                    style: TextStyle(color: Colors.white60),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Yeni harcama eklemek için + butonuna dokun.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          for (final h in sirali)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Dismissible(
                key: ObjectKey(h),
                direction: DismissDirection.endToStart,
                background: silArka(),
                onDismissed: (_) {
                  guncelle(() => harcamalar.remove(h));
                  FisDeposu.sil(h.fis);
                },
                child: cam(
                  radius: 22,
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: cAccent.withOpacity(.13),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(
                          kategoriler[h.kategori] ?? CupertinoIcons.square_grid_2x2,
                          color: cAccent,
                          size: 23,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              h.baslik,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              h.kategori,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tarihYaz(h.tarih),
                              style: const TextStyle(
                                color: Colors.white38,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (h.fis != null)
                        GestureDetector(
                          onTap: () => fisGoster(h.fis!),
                          child: const Padding(
                            padding: EdgeInsets.only(right: 10),
                            child: Icon(
                              CupertinoIcons.doc_text_viewfinder,
                              color: cAccent,
                              size: 21,
                            ),
                          ),
                        ),
                      Text(
                        '-${tl(h.tutar)}',
                        style: const TextStyle(
                          color: cPink,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget ikon(IconData i, [Color c = cAccent]) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: c.withOpacity(.18), borderRadius: BorderRadius.circular(14)),
        child: Icon(i, color: c, size: 22),
      );

  Widget silArka() => Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        decoration: BoxDecoration(color: Colors.redAccent.withOpacity(.6), borderRadius: BorderRadius.circular(24)),
        child: const Icon(CupertinoIcons.delete, color: Colors.white),
      );

  // ---------- BORÇ ----------
// ---------- BORÇ ----------
  int _borcFiltre = 0; // 0: tümü, 1: alacak, 2: borç

  int? _gunFarki(DateTime? d) {
    if (d == null) return null;
    final n = DateTime.now();
    return DateTime.utc(d.year, d.month, d.day)
        .difference(DateTime.utc(n.year, n.month, n.day))
        .inDays;
  }

  String _vadeYazi(Borc b) {
    if (b.odendi) return 'Ödendi';
    final g = _gunFarki(b.vade);
    if (g == null) return 'Vade yok';
    if (g < 0) return '${-g} gün gecikti';
    if (g == 0) return 'Vadesi bugün';
    if (g == 1) return 'Vadesi yarın';
    return '$g gün kaldı';
  }

  Widget borcSayfasi() {
    final acik = borclar.where((b) => !b.odendi).toList();
    double topla(bool alacakMi) => acik
        .where((b) => b.benAlacakliyim == alacakMi)
        .fold(0.0, (t, b) => t + b.tutar);
    final alacak = topla(true), borc = topla(false);
    final net = alacak - borc;
    final oran = alacak + borc == 0 ? 0.0 : alacak / (alacak + borc);

    bool uyar(Borc b) => _borcFiltre == 0 || b.benAlacakliyim == (_borcFiltre == 1);
    final uzak = DateTime(9999);
    final bekleyen = acik.where(uyar).toList()
      ..sort((a, b) => (a.vade ?? uzak).compareTo(b.vade ?? uzak));
    final odenen = borclar.where((b) => b.odendi && uyar(b)).toList();
    final vadeli = acik.where((b) => b.vade != null).toList()
      ..sort((a, b) => a.vade!.compareTo(b.vade!));

    return ListView(
      padding: const EdgeInsets.only(bottom: 150),
      children: [
        // BAŞLIK
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 25, 24, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'FİNANSAL TAKİP',
                style: TextStyle(
                    color: cAccent, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              const Text(
                'Borçlar',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1),
              ),
              const SizedBox(height: 5),
              Text(
                'Alacakların ve borçların tek yerde.',
                style: TextStyle(color: Colors.white.withOpacity(.55), fontSize: 13),
              ),
            ],
          ),
        ),

        // NET DURUM KARTI
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 28,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF6852A8).withOpacity(.45),
                    const Color(0xFF172C4C).withOpacity(.65),
                    const Color(0xFF0D172E).withOpacity(.4),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'NET DURUM',
                        style: TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            letterSpacing: 1.3,
                            fontWeight: FontWeight.w600),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cPink.withOpacity(.15),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(CupertinoIcons.arrow_right_arrow_left,
                            color: cPink, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${net > 0 ? '+' : (net < 0 ? '-' : '')}${tl(net.abs())}',
                        style: TextStyle(
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.3,
                          color: net < 0 ? cPink : const Color.fromARGB(255, 255, 255, 255),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: oran,
                      minHeight: 9,
                      color: cAccent,
                      backgroundColor: alacak + borc == 0 ? Colors.white12 : cPink,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(height: 1, color: Colors.white.withOpacity(.15)),
                  const SizedBox(height: 17),
                  Row(
                    children: [
                      Expanded(child: _borcToplam('ALACAKLARIM', alacak, cAccent)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: _borcToplam('BORÇLARIM', borc, cPink,
                              hiza: CrossAxisAlignment.end)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // SIRADAKİ VADE
        if (vadeli.isNotEmpty) ...[
          sekmeBaslik('Sıradaki vade'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              radius: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(CupertinoIcons.clock_fill,
                          color: _gunFarki(vadeli.first.vade)! < 0 ? cPink : cAccent, size: 19),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          vadeli.first.benAlacakliyim ? 'Tahsil edilecek' : 'Ödenecek',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        _vadeYazi(vadeli.first),
                        style: TextStyle(
                          color: _gunFarki(vadeli.first.vade)! < 0 ? cPink : cAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          vadeli.first.kisi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        tl(vadeli.first.tutar),
                        style: TextStyle(
                          color: vadeli.first.benAlacakliyim ? cAccent : cPink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],

        // FİLTRE
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: _borcFiltre,
              thumbColor: cAccent,
              backgroundColor: Colors.white.withOpacity(.1),
              padding: const EdgeInsets.all(4),
              children: {
                0: segMetin('Tümü', _borcFiltre == 0),
                1: segMetin('Alacak', _borcFiltre == 1),
                2: segMetin('Borç', _borcFiltre == 2),
              },
              onValueChanged: (v) => setState(() => _borcFiltre = v!),
            ),
          ),
        ),

        // BEKLEYENLER
        sekmeBaslik('Bekleyenler (${bekleyen.length})'),
        if (bekleyen.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              radius: 22,
              padding: const EdgeInsets.all(22),
              child: const SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    Icon(CupertinoIcons.checkmark_seal_fill, size: 35, color: cAccent),
                    SizedBox(height: 10),
                    Text('Bekleyen kayıt yok.', style: TextStyle(color: Colors.white60)),
                    SizedBox(height: 5),
                    Text(
                      'Yeni kayıt eklemek için + butonuna dokun.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          for (final b in bekleyen) _borcKart(b),

        // ÖDENENLER
        if (odenen.isNotEmpty) ...[
          sekmeBaslik('Ödenenler (${odenen.length})'),
          for (final b in odenen) _borcKart(b),
        ],
      ],
    );
  }

  Widget _borcToplam(String etk, double v, Color c,
          {CrossAxisAlignment hiza = CrossAxisAlignment.start}) =>
      Column(
        crossAxisAlignment: hiza,
        children: [
          Text(etk, style: const TextStyle(color: Colors.white54, fontSize: 10)),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(tl(v), style: TextStyle(color: c, fontSize: 17, fontWeight: FontWeight.w700)),
          ),
        ],
      );

  Widget _borcKart(Borc b) {
    final renk = b.benAlacakliyim ? cAccent : cPink;
    final gecikti = !b.odendi && (_gunFarki(b.vade) ?? 0) < 0;

    return Padding(
      key: ObjectKey(b),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Dismissible(
        key: ObjectKey(b),
        direction: DismissDirection.endToStart,
        background: silArka(),
        onDismissed: (_) => guncelle(() => borclar.remove(b)),
        child: GestureDetector(
          onTap: () => borcDuzenle(b),
          child: Opacity(
            opacity: b.odendi ? .55 : 1,
            child: cam(
              radius: 22,
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: renk.withOpacity(.15),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: renk.withOpacity(.3)),
                    ),
                    child: Icon(
                      b.benAlacakliyim
                          ? CupertinoIcons.arrow_down_left
                          : CupertinoIcons.arrow_up_right,
                      color: renk,
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.kisi,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            decoration: b.odendi ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _vadeYazi(b),
                          style: TextStyle(
                              color: gecikti ? cPink : Colors.white60, fontSize: 12),
                        ),
                        if (b.vade != null) ...[
                          const SizedBox(height: 4),
                          Text(tarihYaz(b.vade!),
                              style: const TextStyle(color: Colors.white38, fontSize: 11)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(tl(b.tutar),
                      style: TextStyle(color: renk, fontSize: 14, fontWeight: FontWeight.w800)),
                  CupertinoButton(
                    padding: const EdgeInsets.only(left: 10),
                    onPressed: () => guncelle(() => b.odendi = !b.odendi),
                    child: Icon(
                      b.odendi ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                      color: b.odendi ? cAccent : Colors.white54,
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

  void borcDuzenle(Borc b) {
    final tutarC = TextEditingController(text: b.tutar.toStringAsFixed(2).replaceAll('.', ','));
    final adC = TextEditingController(text: b.kisi);
    double? v() => double.tryParse(tutarC.text.replaceAll(',', '.'));
    bool alacak = b.benAlacakliyim;
    DateTime? vade = b.vade; // vadesiz kayda kendiliğinden tarih atanmaz

    sheet(
      'Kaydı düzenle',
      (set) => [
        CupertinoSlidingSegmentedControl<bool>(
          groupValue: alacak,
          thumbColor: alacak ? cAccent : cPink,
          backgroundColor: Colors.white.withOpacity(.1),
          padding: const EdgeInsets.all(4),
          children: {
            true: segMetin('Alacağım var', alacak),
            false: segMetin('Borcum var', !alacak),
          },
          onValueChanged: (x) => set(() => alacak = x!),
        ),
        tutarAlani(tutarC, set, 'Tutar (₺)'),
        grup([
          metinSatiri(CupertinoIcons.person_fill, 'Kişi', adC, set),
          tarihSatiri(
              CupertinoIcons.clock_fill,
              'Vade tarihi',
              vade ?? DateTime.now(),
              () => tarihSec(vade ?? DateTime.now(), (d) => set(() => vade = d),
                  min: DateTime(2020))),
        ]),
      ],
      () => (v() ?? 0) > 0 && adC.text.trim().isNotEmpty,
      () => guncelle(() {
        b
          ..kisi = adC.text.trim()
          ..tutar = v()!
          ..benAlacakliyim = alacak
          ..vade = vade;
      }),
    );
  }

  // ---------- ABONELİK ----------
  Widget aboKart(Abonelik a) {
    final g = a.kalanGun;
    final acil = g <= 3;
    final sessiz = !bAyar.acik || bAyar.sessiz.contains(a.ad);

    return Dismissible(
      key: ObjectKey(a),
      direction: DismissDirection.endToStart,
      background: silArka(),
      onDismissed: (_) => guncelle(() => abonelikler.remove(a)),
      child: cam(
        radius: 22,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: a.renk.withOpacity(.17),
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: a.renk.withOpacity(.3)),
              ),
              child: Icon(CupertinoIcons.repeat, color: a.renk, size: 25),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.ad,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        CupertinoIcons.calendar,
                        size: 13,
                        color: acil ? cPink : Colors.white54,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          g < 0
                              ? 'Yenilenme tarihi geçti'
                              : g == 0
                                  ? 'Bugün yenileniyor'
                                  : '$g gün sonra yenilenir',
                          style: TextStyle(
                            color: acil ? cPink : Colors.white60,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  tl(a.tutar),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                const Text(
                  '/ aylık',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(width: 6),
            // Bu aboneliğin bildirimini aç/kapat
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!bAyar.acik) {
                  bildirimAyarlari();
                  return;
                }
                guncelle(() => bAyar.sessiz.contains(a.ad) ? bAyar.sessiz.remove(a.ad) : bAyar.sessiz.add(a.ad));
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  sessiz ? CupertinoIcons.bell_slash : CupertinoIcons.bell_fill,
                  size: 18,
                  color: sessiz ? Colors.white38 : cAccent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget aboSayfasi() {
    final l = [...abonelikler]..sort((a, b) => a.kalanGun.compareTo(b.kalanGun));

    final gelecek = abonelikler.where((a) => a.kalanGun >= 0).toList()
      ..sort((a, b) => a.kalanGun.compareTo(b.kalanGun));

    final aylik = aboToplam;
    final yillik = aylik * 12;

    return ListView(
      padding: const EdgeInsets.only(bottom: 150),
      children: [
        // BAŞLIK
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 25, 24, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'FİNANSAL TAKİP',
                style: TextStyle(
                  color: cAccent,
                  fontSize: 11,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Abonelikler',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Tüm düzenli ödemelerin tek yerde.',
                style: TextStyle(
                  color: Colors.white.withOpacity(.55),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),

        // TOPLAM ÖDEME KARTI
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: cam(
            radius: 28,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF6852A8).withOpacity(.45),
                    const Color(0xFF172C4C).withOpacity(.65),
                    const Color(0xFF0D172E).withOpacity(.4),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'AYLIK ABONELİK GİDERİ',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          letterSpacing: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cPink.withOpacity(.15),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(CupertinoIcons.repeat, color: cPink, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tl(aylik),
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(height: 1, color: Colors.white.withOpacity(.15)),
                  const SizedBox(height: 17),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'YILLIK TAHMİN',
                              style: TextStyle(color: Colors.white54, fontSize: 10),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              tl(yillik),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        decoration: BoxDecoration(
                          color: cAccent.withOpacity(.13),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${abonelikler.length} aktif kayıt',
                          style: const TextStyle(
                            color: cAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // YAKLAŞAN ÖDEMELER
        sekmeBaslik('Yaklaşan ödemeler'),

        if (gelecek.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              padding: const EdgeInsets.all(18),
              child: const Text(
                'Yaklaşan abonelik ödemen bulunmuyor.',
                style: TextStyle(color: Colors.white60),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              radius: 22,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Icon(CupertinoIcons.clock_fill, color: cAccent, size: 19),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'Sıradaki ödeme',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        gelecek.first.kalanGun == 0 ? 'Bugün' : '${gelecek.first.kalanGun} gün sonra',
                        style: const TextStyle(
                          color: cAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          gelecek.first.ad,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        tl(gelecek.first.tutar),
                        style: const TextStyle(
                          color: cPink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

        // TÜM ABONELİKLER
        sekmeBaslik('Tüm abonelikler'),

        if (l.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: cam(
              padding: const EdgeInsets.all(20),
              child: const Column(
                children: [
                  Icon(CupertinoIcons.repeat, size: 35, color: cAccent),
                  SizedBox(height: 10),
                  Text(
                    'Henüz abonelik eklenmedi.',
                    style: TextStyle(color: Colors.white60),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Yeni abonelik eklemek için + butonuna dokun.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                ],
              ),
            ),
          )
        else
          for (final a in l)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: aboKart(a),
            ),
      ],
    );
  }

  // ---------- SESLİ EKLEME ----------
  Future<void> sesliEkle() async {
    // Panel açılmadan önce veriler yüklenmiş olmalı
    if (!_yuklendi) return;
    final liste = await sesliEklePaneli(context);
    if (liste == null || !mounted) return;
    const renkler = [Color(0xFFFFD60A), Color(0xFFBF5AF2), Color(0xFFFF9F0A), Color(0xFF64D2FF)];
    final simdi = DateTime.now();
    guncelle(() {
      for (final t in liste) {
        final ad = t.baslik.trim();
        switch (t.tur) {
          case Tur.harcama:
            // Harcama tarihi gelecekte olamaz
            final d = t.tarih == null || t.tarih!.isAfter(simdi) ? simdi : t.tarih!;
            harcamalar.add(Harcama(ad, t.kategori, t.tutar, d));
          case Tur.borc:
            borclar.add(Borc(ad, t.tutar, t.alacak, t.tarih));
          case Tur.abonelik:
            var d = t.tarih ?? simdi.add(const Duration(days: 30));
            while (d.isBefore(DateTime(simdi.year, simdi.month, simdi.day))) {
              d = _ayEkle(d);
            }
            abonelikler.add(Abonelik(ad, t.tutar, d, renkler[abonelikler.length % renkler.length]));
        }
      }
    });
    _mesaj('${liste.length} kayıt eklendi.');
  }

  // ---------- EKLEME ----------
  static const _aylar = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];

  String tarihYaz(DateTime d) {
    final n = DateTime.now();
    final f = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    if (f == 0) return 'Bugün';
    if (f == -1) return 'Dün';
    if (f == 1) return 'Yarın';
    return '${d.day} ${_aylar[d.month - 1]} ${d.year}';
  }

  void butceDuzenle() {
    final c = TextEditingController(text: butce.toStringAsFixed(0));
    double? v() => double.tryParse(c.text.replaceAll(',', '.'));
    sheet(
      'Aylık bütçe',
      (set) => [tutarAlani(c, set, 'Aylık limit (₺)')],
      () => (v() ?? 0) > 0,
      () => guncelle(() => butce = v()!),
    );
  }

  void ekle() {
    final tutarC = TextEditingController(), adC = TextEditingController();
    double? v() => double.tryParse(tutarC.text.replaceAll(',', '.'));

    if (sekme == 1) {
      String kat = 'Market';
      DateTime tarih = DateTime.now();
      XFile? fis;
      sheet(
        'Yeni harcama',
        (set) => [
          tutarAlani(tutarC, set, 'Tutar (₺)'),
          grup([
            metinSatiri(CupertinoIcons.pencil, 'Başlık', adC, set),
            tarihSatiri(CupertinoIcons.calendar, 'Tarih', tarih,
                () => tarihSec(tarih, (d) => set(() => tarih = d), min: DateTime(2020), max: DateTime.now())),
          ]),
          fisSatiri(
            fis,
            () async {
              final x = await fisSec();
              if (x != null) set(() => fis = x);
            },
            () => set(() => fis = null),
          ),
          etiket('Kategori'),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: kategoriler.entries
                  .map((e) => chip(e.value, e.key, kat == e.key, () => set(() => kat = e.key)))
                  .toList(),
            ),
          ),
        ],
        () => (v() ?? 0) > 0 && adC.text.trim().isNotEmpty,
        () async {
          // Fotoğraf yalnızca Kaydet'e basılınca kalıcı kopyalanır
          String? ad;
          try {
            if (fis != null) ad = await FisDeposu.kaydet(fis!);
          } catch (_) {
            _mesaj('Fotoğraf kaydedilemedi, harcama fotoğrafsız eklendi.');
          }
          if (!mounted) return;
          guncelle(() {
            harcamalar.add(Harcama(adC.text.trim(), kat, v()!, tarih, ad));
            harcamalar.sort((a, b) => b.tarih.compareTo(a.tarih));
          });
        },
      );
    } else if (sekme == 2) {
      bool alacak = true;
      DateTime vade = DateTime.now().add(const Duration(days: 30));
      sheet(
        'Yeni borç',
        (set) => [
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: alacak,
            thumbColor: alacak ? cAccent : cPink,
            backgroundColor: Colors.white.withOpacity(.1),
            padding: const EdgeInsets.all(4),
            children: {
              true: segMetin('Alacağım var', alacak),
              false: segMetin('Borcum var', !alacak),
            },
            onValueChanged: (x) => set(() => alacak = x!),
          ),
          tutarAlani(tutarC, set, 'Tutar (₺)'),
          grup([
            metinSatiri(CupertinoIcons.person_fill, 'Kişi', adC, set),
            tarihSatiri(CupertinoIcons.clock_fill, 'Vade tarihi', vade,
                () => tarihSec(vade, (d) => set(() => vade = d), min: DateTime(2020))),
          ]),
        ],
        () => (v() ?? 0) > 0 && adC.text.trim().isNotEmpty,
        () => guncelle(() => borclar.add(Borc(adC.text.trim(), v()!, alacak, vade))),
      );
    } else {
      DateTime yenilenme = DateTime.now().add(const Duration(days: 30));
      const hizli = ['Netflix', 'Spotify', 'YouTube', 'İnternet', 'iCloud'];
      const renkler = [Color(0xFFFFD60A), Color(0xFFBF5AF2), Color(0xFFFF9F0A), Color(0xFF64D2FF)];
      sheet(
        'Yeni abonelik',
        (set) => [
          tutarAlani(tutarC, set, 'Aylık tutar (₺)'),
          grup([
            metinSatiri(CupertinoIcons.repeat, 'Servis', adC, set),
            tarihSatiri(CupertinoIcons.calendar, 'Yenilenme', yenilenme,
                () => tarihSec(yenilenme, (d) => set(() => yenilenme = d), min: DateTime.now())),
          ]),
          etiket('Hızlı seç'),
          Wrap(
            runSpacing: 8,
            children: hizli.map((h) => chip(null, h, adC.text == h, () => set(() => adC.text = h))).toList(),
          ),
        ],
        () => (v() ?? 0) > 0 && adC.text.trim().isNotEmpty,
        () => guncelle(() =>
            abonelikler.add(Abonelik(adC.text.trim(), v()!, yenilenme, renkler[abonelikler.length % renkler.length]))),
      );
    }
  }

  // ---------- FİŞ / FATURA: KAMERA + İZİN AKIŞI ----------
  void _mesaj(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  // Kaynak seçimi: Kamera / Galeri
  Future<XFile?> fisSec() async {
    final k = await showCupertinoModalPopup<ImageSource>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Fiş / Fatura'),
        actions: [
          CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, ImageSource.camera), child: const Text('Fotoğraf çek')),
          CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, ImageSource.gallery), child: const Text('Galeriden seç')),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
      ),
    );
    return k == null ? null : fisAl(k);
  }

  Future<XFile?> fisAl(ImageSource kaynak) async {
    try {
      return await _picker.pickImage(source: kaynak, maxWidth: 1600, imageQuality: 80);
    } on PlatformException catch (_) {
      // İzin reddedildi / kamera yok (simülatör) / galeri izni yok
      if (kaynak == ImageSource.camera) return izinReddedi();
      _mesaj('Galeriye erişilemedi. Ayarlardan fotoğraf iznini açabilirsin.');
      return null;
    } catch (_) {
      _mesaj('Fotoğraf alınamadı, lütfen tekrar dene.');
      return null;
    }
  }

  Future<XFile?> izinReddedi() async {
    if (!mounted) return null;
    final galeri = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Kameraya erişilemiyor'),
        content: const Text(
            'Kamera izni kapalı olabilir. İstersen fişi galeriden seçebilirsin; '
            'kamerayı kullanmak için Ayarlar > CamPara bölümünden izin verebilirsin.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          CupertinoDialogAction(
              isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Galeriden seç')),
        ],
      ),
    );
    return galeri == true ? fisAl(ImageSource.gallery) : null;
  }

  // Tam ekran görüntüleyici
  void fisGoster(String ad) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Container(
          color: Colors.black87,
          alignment: Alignment.center,
          child: InteractiveViewer(
            child: Image.file(
              FisDeposu.dosya(ad),
              errorBuilder: (_, _, _) =>
                  const Text('Fotoğraf bulunamadı', style: TextStyle(color: Colors.white70)),
            ),
          ),
        ),
      ),
    );
  }

  // Ekleme formundaki satır
  Widget fisSatiri(XFile? x, VoidCallback ekle, VoidCallback kaldir) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ekle,
          child: grup([
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(CupertinoIcons.camera_fill, size: 20, color: cAccent),
                const SizedBox(width: 14),
                const Expanded(child: Text('Fiş / Fatura', style: TextStyle(fontSize: 16))),
                if (x != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(x.path),
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(width: 36, height: 36)),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.only(left: 10),
                    minimumSize: Size.zero,
                    onPressed: kaldir,
                    child: const Icon(CupertinoIcons.xmark_circle_fill, color: Colors.white38, size: 20),
                  ),
                ] else
                  const Text('Ekle', style: TextStyle(color: cAccent, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      );

  // ---------- küçük parçalar ----------
  Widget etiket(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
        child: Text(t, style: const TextStyle(color: Colors.white60, fontSize: 13, fontWeight: FontWeight.w500)),
      );

  Widget segMetin(String t, bool a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
        child: Text(t,
            style: TextStyle(fontWeight: FontWeight.w600, color: a ? const Color(0xFF0B1026) : Colors.white70)),
      );

  Widget chip(IconData? ic, String t, bool a, VoidCallback f) => GestureDetector(
        onTap: f,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: a ? cAccent : Colors.white.withOpacity(.1),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withOpacity(a ? 0 : .15)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (ic != null) ...[
              Icon(ic, size: 16, color: a ? const Color(0xFF0B1026) : Colors.white70),
              const SizedBox(width: 6)
            ],
            Text(t,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: a ? const Color(0xFF0B1026) : Colors.white)),
          ]),
        ),
      );

  Widget tutarAlani(TextEditingController c, StateSetter set, String etk) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(children: [
          Text(etk, style: const TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 4),
          CupertinoTextField(
            controller: c,
            autofocus: true,
            placeholder: '0,00',
            placeholderStyle: const TextStyle(color: Colors.white24, fontSize: 46, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
            cursorColor: cAccent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: Colors.white, fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1.5),
            decoration: const BoxDecoration(),
            onChanged: (_) => set(() {}),
          ),
        ]),
      );

  // iOS Ayarlar tarzı gruplu liste
  Widget grup(List<Widget> satirlar) {
    final l = <Widget>[];
    for (int i = 0; i < satirlar.length; i++) {
      if (i > 0) {
        l.add(Container(height: .5, margin: const EdgeInsets.only(left: 48), color: Colors.white.withOpacity(.18)));
      }
      l.add(satirlar[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(.12)),
      ),
      child: Column(children: l),
    );
  }

  Widget metinSatiri(IconData ic, String etk, TextEditingController c, StateSetter set) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(children: [
          Icon(ic, size: 20, color: cAccent),
          const SizedBox(width: 14),
          Text(etk, style: const TextStyle(fontSize: 16)),
          Expanded(
            child: CupertinoTextField(
              controller: c,
              placeholder: 'Yaz',
              placeholderStyle: const TextStyle(color: Colors.white30),
              textAlign: TextAlign.right,
              cursorColor: cAccent,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              decoration: const BoxDecoration(),
              padding: const EdgeInsets.symmetric(vertical: 12),
              onChanged: (_) => set(() {}),
            ),
          ),
        ]),
      );

  Widget tarihSatiri(IconData ic, String etk, DateTime t, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Icon(ic, size: 20, color: cAccent),
            const SizedBox(width: 14),
            Text(etk, style: const TextStyle(fontSize: 16)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: cAccent.withOpacity(.16), borderRadius: BorderRadius.circular(10)),
              child: Text(tarihYaz(t),
                  style: const TextStyle(color: cAccent, fontWeight: FontWeight.w600, fontSize: 15)),
            ),
          ]),
        ),
      );

  // iOS tekerlekli tarih seçici (cam görünümlü)
  Future<void> tarihSec(DateTime ilk, ValueChanged<DateTime> onSec, {DateTime? min, DateTime? max}) {
    DateTime secili = ilk;
    return showCupertinoModalPopup(
      context: context,
      builder: (ctx) => Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
            child: Container(
              height: 330,
              color: const Color(0xFF1B1440).withOpacity(.88),
              child: Column(children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: CupertinoButton(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Tamam',
                        style: TextStyle(color: cAccent, fontWeight: FontWeight.w700, fontSize: 17)),
                  ),
                ),
                Expanded(
                  child: CupertinoTheme(
                    data: const CupertinoThemeData(brightness: Brightness.dark),
                    child: CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.date,
                      initialDateTime: ilk,
                      minimumDate: min,
                      maximumDate: max,
                      onDateTimeChanged: (d) => secili = d,
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    ).then((_) => onSec(secili));
  }

  // iOS tarzı alt sayfa: Vazgeç | Başlık | Kaydet
  void sheet(String t, List<Widget> Function(StateSetter set) govde, bool Function() gecerli, VoidCallback kaydet) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final ok = gecerli();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [const Color(0xFF2A1F5C).withOpacity(.85), const Color(0xFF120D30).withOpacity(.92)],
                  ),
                  border: Border(top: BorderSide(color: Colors.white.withOpacity(.25))),
                ),
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                        width: 38,
                        height: 5,
                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3))),
                    const SizedBox(height: 10),
                    Row(children: [
                      SizedBox(
                        width: 76,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Vazgeç', style: TextStyle(color: Colors.white60, fontSize: 17)),
                          ),
                        ),
                      ),
                      Expanded(
                          child: Center(
                              child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)))),
                      SizedBox(
                        width: 76,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: CupertinoButton(
                            padding: EdgeInsets.zero,
                            onPressed: ok
                                ? () {
                                    kaydet();
                                    Navigator.pop(ctx);
                                  }
                                : null,
                            child: Text('Kaydet',
                                style: TextStyle(
                                    color: ok ? cAccent : Colors.white24,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                    ]),
                    ...govde(set),
                  ]),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}