import 'dart:convert';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Gerekli paket: flutter pub add shared_preferences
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
  Harcama(this.baslik, this.kategori, this.tutar, this.tarih);

  Map<String, dynamic> toJson() =>
      {'b': baslik, 'k': kategori, 't': tutar, 'd': tarih.toIso8601String()};
  factory Harcama.fromJson(Map<String, dynamic> j) => Harcama(
      j['b'], j['k'], (j['t'] as num).toDouble(), DateTime.parse(j['d']));
}

class Borc {
  String kisi;
  double tutar;
  bool benAlacakliyim, odendi = false;
  DateTime? vade;
  Borc(this.kisi, this.tutar, this.benAlacakliyim, [this.vade]);

  Map<String, dynamic> toJson() => {
        'k': kisi,
        't': tutar,
        'a': benAlacakliyim,
        'o': odendi,
        'v': vade?.toIso8601String(),
      };
  factory Borc.fromJson(Map<String, dynamic> j) => Borc(
        j['k'],
        (j['t'] as num).toDouble(),
        j['a'],
        j['v'] == null ? null : DateTime.parse(j['v']),
      )..odendi = j['o'] ?? false;
}

class Abonelik {
  String ad;
  double tutar;
  DateTime yenilenme;
  Color renk;
  Abonelik(this.ad, this.tutar, this.yenilenme, this.renk);

  Map<String, dynamic> toJson() => {
        'a': ad,
        't': tutar,
        'y': yenilenme.toIso8601String(),
        'r': renk.value,
      };
  factory Abonelik.fromJson(Map<String, dynamic> j) => Abonelik(
        j['a'],
        (j['t'] as num).toDouble(),
        DateTime.parse(j['y']),
        Color(j['r']),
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

class _AnaState extends State<Ana> {
  int sekme = 0;
  double butce = 25000;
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

  // ---------- KALICI KAYIT ----------
  @override
  void initState() {
    super.initState();
    yukle();
  }

  Future<void> yukle() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('veri');
    if (s == null) return; // ilk açılış: örnek veriler kalsın
    final m = jsonDecode(s) as Map<String, dynamic>;
    setState(() {
      butce = (m['butce'] as num).toDouble();
      harcamalar
        ..clear()
        ..addAll((m['harcamalar'] as List).map((e) => Harcama.fromJson(e)));
      borclar
        ..clear()
        ..addAll((m['borclar'] as List).map((e) => Borc.fromJson(e)));
      abonelikler
        ..clear()
        ..addAll((m['abonelikler'] as List).map((e) => Abonelik.fromJson(e)));
    });
  }

  Future<void> veriKaydet() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      'veri',
      jsonEncode({
        'butce': butce,
        'harcamalar': harcamalar.map((e) => e.toJson()).toList(),
        'borclar': borclar.map((e) => e.toJson()).toList(),
        'abonelikler': abonelikler.map((e) => e.toJson()).toList(),
      }),
    );
  }

  // setState + otomatik kaydet
  void guncelle(VoidCallback f) {
    setState(f);
    veriKaydet();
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
          SafeArea(child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: KeyedSubtree(key: ValueKey(sekme), child: sayfalar[sekme]))),
        ]),
      ),
      floatingActionButton: sekme == 0
          ? null
          : GestureDetector(
              onTap: ekle,
              child: cam(
                radius: 30,
                child: const SizedBox(width: 60, height: 60, child: Icon(CupertinoIcons.add, size: 28)),
              ),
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
              nav(3, CupertinoIcons.bell_fill, 'Abonelik'),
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
          Text(t, style: TextStyle(fontSize: 11, color: a ? cAccent : Colors.white54, fontWeight: a ? FontWeight.w600 : FontWeight.w400)),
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

  // ---------- ÖZET ----------

  // ---------- ÖZET ----------
  Widget ozet() {
    final oran = (harcanan / butce).clamp(0.0, 1.0);
    final kalan = butce - harcanan;

    final kat = <String, double>{};
    for (final h in harcamalar) {
      kat[h.kategori] = (kat[h.kategori] ?? 0) + h.tutar;
    }

    final yakin = [...abonelikler]
      ..sort((a, b) => a.kalanGun.compareTo(b.kalanGun));

    final sonHarcamalar = [...harcamalar]
      ..sort((a, b) => b.tarih.compareTo(a.tarih));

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
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 13,
                    ),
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
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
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
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 10,
                            ),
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
                            style: TextStyle(
                              color: Color.fromARGB(137, 63, 15, 15),
                              fontSize: 10,
                            ),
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

        // İSTATİSTİK KARTLARI
        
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
                        final p = toplamHarcama > 0
                            ? e.value / toplamHarcama
                            : 0.0;

                        final renkler = [
                          cAccent,
                          cPink,
                          const Color(0xFFB69CFF),
                          const Color(0xFFFFC66D),
                          const Color(0xFF64D2FF),
                          const Color(0xFFFF7D7D),
                        ];

                        final renk = renkler[
                            kat.keys.toList().indexOf(e.key) %
                                renkler.length];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 19),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    kategoriler[e.key] ??
                                        CupertinoIcons.circle,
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
                                  valueColor:
                                      AlwaysStoppedAnimation(renk),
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
                    ikon(
                      kategoriler[h.kategori] ??
                          CupertinoIcons.square_grid_2x2,
                    ),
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
  Widget harcamaSayfasi() => ListView(padding: const EdgeInsets.only(bottom: 140), children: [
        baslik('Harcamalar', 'Toplam ${tl(toplamHarcama)}'),
        for (int i = 0; i < harcamalar.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Dismissible(
              key: ObjectKey(harcamalar[i]),
              direction: DismissDirection.endToStart,
              background: silArka(),
              onDismissed: (_) => guncelle(() => harcamalar.removeAt(i)),
              child: cam(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  ikon(kategoriler[harcamalar[i].kategori]!),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(harcamalar[i].baslik, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                      Text(harcamalar[i].kategori, style: const TextStyle(color: Colors.white60, fontSize: 13)),
                    ]),
                  ),
                  Text('-${tl(harcamalar[i].tutar)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
      ]);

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
  Widget borcSayfasi() => ListView(padding: const EdgeInsets.only(bottom: 140), children: [
        baslik('Borçlar', 'Dokunarak ödendi olarak işaretle'),
        for (int i = 0; i < borclar.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Dismissible(
              key: ObjectKey(borclar[i]),
              direction: DismissDirection.endToStart,
              background: silArka(),
              onDismissed: (_) => guncelle(() => borclar.removeAt(i)),
              child: GestureDetector(
                onTap: () => guncelle(() => borclar[i].odendi = !borclar[i].odendi),
                child: Opacity(
                  opacity: borclar[i].odendi ? .45 : 1,
                  child: cam(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      ikon(borclar[i].benAlacakliyim ? CupertinoIcons.arrow_down_left : CupertinoIcons.arrow_up_right,
                          borclar[i].benAlacakliyim ? cAccent : cPink),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(borclar[i].kisi,
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, decoration: borclar[i].odendi ? TextDecoration.lineThrough : null)),
                          Text(borclar[i].benAlacakliyim ? 'Sana borçlu' : 'Sen borçlusun', style: const TextStyle(color: Colors.white60, fontSize: 13)),
                        ]),
                      ),
                      Text(tl(borclar[i].tutar), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]);

  // ---------- ABONELİK ----------

  // ---------- ABONELİK ----------
  Widget aboKart(Abonelik a) {
    final g = a.kalanGun;
    final acil = g <= 3;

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
                border: Border.all(
                  color: a.renk.withOpacity(.3),
                ),
              ),
              child: Icon(
                CupertinoIcons.repeat,
                color: a.renk,
                size: 25,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.ad,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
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
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  '/ aylık',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget aboSayfasi() {
    final l = [...abonelikler]
      ..sort((a, b) => a.kalanGun.compareTo(b.kalanGun));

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
                        child: const Icon(
                          CupertinoIcons.repeat,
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
                      tl(aylik),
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
                              'YILLIK TAHMİN',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 10,
                              ),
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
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
                      const Icon(
                        CupertinoIcons.clock_fill,
                        color: cAccent,
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Text(
                          'Sıradaki ödeme',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        gelecek.first.kalanGun == 0
                            ? 'Bugün'
                            : '${gelecek.first.kalanGun} gün sonra',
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
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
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
                  Icon(
                    CupertinoIcons.repeat,
                    size: 35,
                    color: cAccent,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Henüz abonelik eklenmedi.',
                    style: TextStyle(color: Colors.white60),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Yeni abonelik eklemek için + butonuna dokun.',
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
          for (final a in l)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: aboKart(a),
            ),
      ],
    );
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
      sheet(
        'Yeni harcama',
        (set) => [
          tutarAlani(tutarC, set, 'Tutar (₺)'),
          grup([
            metinSatiri(CupertinoIcons.pencil, 'Başlık', adC, set),
            tarihSatiri(CupertinoIcons.calendar, 'Tarih', tarih,
                () => tarihSec(tarih, (d) => set(() => tarih = d), min: DateTime(2020), max: DateTime.now())),
          ]),
          etiket('Kategori'),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: kategoriler.entries.map((e) => chip(e.value, e.key, kat == e.key, () => set(() => kat = e.key))).toList(),
            ),
          ),
        ],
        () => (v() ?? 0) > 0 && adC.text.trim().isNotEmpty,
        () => guncelle(() {
          harcamalar.add(Harcama(adC.text.trim(), kat, v()!, tarih));
          harcamalar.sort((a, b) => b.tarih.compareTo(a.tarih));
        }),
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
            metinSatiri(CupertinoIcons.bell_fill, 'Servis', adC, set),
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
        () => guncelle(() => abonelikler.add(Abonelik(adC.text.trim(), v()!, yenilenme, renkler[abonelikler.length % renkler.length]))),
      );
    }
  }

  // ---------- küçük parçalar ----------
  Widget etiket(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
        child: Text(t, style: const TextStyle(color: Colors.white60, fontSize: 13, fontWeight: FontWeight.w500)),
      );

  Widget segMetin(String t, bool a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
        child: Text(t, style: TextStyle(fontWeight: FontWeight.w600, color: a ? const Color(0xFF0B1026) : Colors.white70)),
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
            if (ic != null) ...[Icon(ic, size: 16, color: a ? const Color(0xFF0B1026) : Colors.white70), const SizedBox(width: 6)],
            Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: a ? const Color(0xFF0B1026) : Colors.white)),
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
      if (i > 0) l.add(Container(height: .5, margin: const EdgeInsets.only(left: 48), color: Colors.white.withOpacity(.18)));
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
              child: Text(tarihYaz(t), style: const TextStyle(color: cAccent, fontWeight: FontWeight.w600, fontSize: 15)),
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
                    child: const Text('Tamam', style: TextStyle(color: cAccent, fontWeight: FontWeight.w700, fontSize: 17)),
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
                    Container(width: 38, height: 5, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3))),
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
                      Expanded(child: Center(child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)))),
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
                            child: Text('Kaydet', style: TextStyle(color: ok ? cAccent : Colors.white24, fontSize: 17, fontWeight: FontWeight.w700)),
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