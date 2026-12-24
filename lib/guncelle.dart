// Proje ana klasöründe çalıştır:  dart run guncelle.dart
import 'dart:io';

const fab = r"""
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
""";

const metod = r"""  // ---------- SESLİ EKLEME ----------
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
""";

void main() {
  final dosya = File('lib/main.dart');
  if (!dosya.existsSync()) {
    print('lib/main.dart bulunamadı. Scripti proje ana klasöründe çalıştır.');
    return;
  }
  final asil = dosya.readAsStringSync();
  var s = asil.replaceAll('\r\n', '\n');
  if (s.contains('sesli_ekleme.dart') || s.contains('sesliEkle')) {
    print('Sesli ekleme değişiklikleri (bir kısmı) zaten var, dosyaya dokunmadım.');
    return;
  }
  const imp = "import 'veritabani.dart';";
  const isaret = '  // ---------- EKLEME ----------\n';
  final a = s.indexOf('      floatingActionButton: sekme == 0');
  final b = s.indexOf('      bottomNavigationBar:');
  if (a < 0 || b < a || !s.contains(imp) || !s.contains(isaret)) {
    print('main.dart beklenenden farklı, dosyaya dokunmadım.');
    return;
  }
  s = s.replaceRange(a, b, fab.substring(1));
  s = s.replaceFirst(imp, "$imp\nimport 'sesli_ekleme.dart';");
  s = s.replaceFirst(isaret, metod);
  File('lib/main.dart.yedek').writeAsStringSync(asil);
  dosya.writeAsStringSync(s);
  print('Tamam: lib/main.dart güncellendi, eski hali lib/main.dart.yedek');
}