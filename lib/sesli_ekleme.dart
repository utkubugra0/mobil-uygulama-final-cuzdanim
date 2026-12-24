import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum Tur { harcama, borc, abonelik }

class Taslak {
  Tur tur;
  String baslik, kategori;
  double tutar;
  DateTime? tarih;
  bool alacak;
  Taslak(this.tur, this.baslik, this.kategori, this.tutar, this.tarih, this.alacak);
}

// ---------- TÜRKÇE ÇÖZÜMLEYİCİ ----------
const _sayi = {
  'bir': 1, 'iki': 2, 'üç': 3, 'dört': 4, 'beş': 5, 'altı': 6, 'yedi': 7, 'sekiz': 8, 'dokuz': 9,
  'on': 10, 'yirmi': 20, 'otuz': 30, 'kırk': 40, 'elli': 50, 'altmış': 60, 'yetmiş': 70, 'seksen': 80, 'doksan': 90,
};
const _aylar = ['ocak', 'şubat', 'mart', 'nisan', 'mayıs', 'haziran', 'temmuz', 'ağustos', 'eylül', 'ekim', 'kasım', 'aralık'];
const _kategoriKelime = {
  'Market': ['market', 'migros', 'bim', 'a101', 'şok', 'bakkal', 'manav', 'ekmek'],
  'Ulaşım': ['ulaşım', 'akbil', 'benzin', 'mazot', 'taksi', 'otobüs', 'metro', 'dolmuş'],
  'Fatura': ['fatura', 'elektrik', 'su', 'doğalgaz', 'internet', 'telefon', 'kira', 'aidat'],
  'Eğlence': ['sinema', 'oyun', 'konser', 'kafe', 'kahve', 'restoran', 'yemek'],
  'Sağlık': ['eczane', 'ilaç', 'doktor', 'hastane', 'diş'],
};
const _dolgu = {
  'lira', 'liralık', 'liraya', 'tl', 'kuruş', 'ekle', 'ekler', 'misin', 'yaz', 'kaydet', 'harcama', 'harcadım',
  'ödedim', 'verdim', 'aldım', 'tuttu', 'için', 'borç', 'borcu', 'borcum', 'borçlu', 'borçluyum', 'alacak',
  'alacağım', 'abonelik', 'aboneliği', 'aboneliğim', 'aylık', 'var', 'bana', 'ben', 'vade', 'vadesi', 'tarihi',
  'yenileniyor', 'yenilenecek', 'olarak', 'de', 'da', 'tane', 'para',
};

String _kucuk(String s) => s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
String _buyuk(String s) => s.isEmpty ? s : (s[0] == 'i' ? 'İ' : s[0] == 'ı' ? 'I' : s[0].toUpperCase()) + s.substring(1);

List<Taslak> cozumle(String metin) => _kucuk(metin)
    .split(RegExp(r'\s+(?:bir de|ayrıca|sonra da|bir tane daha)\s+|[;\n]|\.\s+'))
    .map(_tekCozumle)
    .whereType<Taslak>()
    .toList();

Taslak? _tekCozumle(String parca) {
  var s = ' ${parca.replaceAll('’', "'").replaceAll('₺', ' tl ')} ';
  final n = DateTime.now();
  final bugun = DateTime(n.year, n.month, n.day);
  final abo = RegExp(r'abone|aylık|netflix|spotify|youtube|icloud').hasMatch(s);
  final borc = RegExp(r'borç|borcu|alacağ|alacak').hasMatch(s);
  final tur = borc ? Tur.borc : (abo ? Tur.abonelik : Tur.harcama);

  // Tarih (tutarla karışmasın diye metinden çıkarılır)
  DateTime? tarih;
  void bul(String kalip, DateTime Function(RegExpMatch m) f) {
    if (tarih != null) return;
    final m = RegExp(kalip).firstMatch(s);
    if (m == null) return;
    tarih = f(m);
    s = s.replaceRange(m.start, m.end, ' ');
  }

  DateTime gunEkle(int g) => DateTime(n.year, n.month, n.day + g);
  bul(r"(\d{1,2}) (" + _aylar.join('|') + r")(?:'?[a-zçğıöşü]+)?", (m) {
    final ay = _aylar.indexOf(m[2]!) + 1;
    var d = DateTime(n.year, ay, int.parse(m[1]!));
    if (tur != Tur.harcama && d.isBefore(bugun)) d = DateTime(n.year + 1, ay, d.day);
    if (tur == Tur.harcama && d.isAfter(bugun)) d = DateTime(n.year - 1, ay, d.day);
    return d;
  });
  bul(r"ayın (\d{1,2})(?:'?[a-zçğıöşü]+)?", (m) {
    final g = int.parse(m[1]!);
    var d = DateTime(n.year, n.month, g);
    if (tur != Tur.harcama && d.isBefore(bugun)) d = DateTime(n.year, n.month + 1, g);
    if (tur == Tur.harcama && d.isAfter(bugun)) d = DateTime(n.year, n.month - 1, g);
    return d;
  });
  bul(r'(\d+) gün sonra', (m) => gunEkle(int.parse(m[1]!)));
  bul(r'haftaya|gelecek hafta', (_) => gunEkle(7));
  bul(r'gelecek ay', (_) => DateTime(n.year, n.month + 1, n.day));
  bul(r'\byarın\b| yarın ', (_) => gunEkle(1));
  bul(r' dün ', (_) => gunEkle(-1));
  bul(r' bugün ', (_) => bugun);

  // Tutar: rakam veya yazıyla ("bin beş yüz", "2 bin 500")
  final kelimeler = s.split(RegExp(r'\s+')).where((k) => k.isNotEmpty).toList();
  final gruplar = <({double deger, bool lira})>[];
  final kalan = <String>[];
  double toplam = 0, su = 0;
  bool sayiVar = false;
  void kapat(bool lira) {
    if (sayiVar) gruplar.add((deger: toplam + su, lira: lira));
    toplam = su = 0;
    sayiVar = false;
  }

  for (final ham in kelimeler) {
    final k = ham.replaceAll(RegExp(r'[.,!?]+$'), '');
    final duz = RegExp(r'^\d{1,3}(\.\d{3})+(,\d+)?$').hasMatch(k) ? k.replaceAll('.', '') : k;
    final rakam = double.tryParse(duz.replaceAll(',', '.'));
    if (rakam != null) {
      su += rakam;
    } else if (_sayi.containsKey(k)) {
      su += _sayi[k]!;
    } else if (k == 'yüz') {
      su = (su == 0 ? 1 : su) * 100;
    } else if (k == 'bin') {
      toplam += (su == 0 ? 1 : su) * 1000;
      su = 0;
    } else if (k == 'buçuk' && sayiVar) {
      su += .5;
    } else {
      final lira = k == 'tl' || k.startsWith('lira');
      if (k == 'kuruş' && sayiVar && gruplar.isNotEmpty) {
        final son = gruplar.removeLast();
        gruplar.add((deger: son.deger + (toplam + su) / 100, lira: true));
        toplam = su = 0;
        sayiVar = false;
      }
      kapat(lira);
      kalan.add(k);
      continue;
    }
    sayiVar = true;
  }
  kapat(false);
  if (gruplar.isEmpty) return null;
  final liralar = gruplar.where((g) => g.lira);
  final tutar = liralar.isNotEmpty
      ? liralar.first.deger
      : gruplar.map((g) => g.deger).reduce((a, b) => a > b ? a : b);

  var kategori = 'Diğer';
  for (final e in _kategoriKelime.entries) {
    if (kalan.any((k) => e.value.any((a) => k == a || (a.length > 3 && k.startsWith(a))))) {
      kategori = e.key;
      break;
    }
  }

  final alacak = RegExp(r'alacağ|alacak|borç verdim|bana .*(borç|borcu)').hasMatch(s);
  var sozler = kalan.where((k) => !_dolgu.contains(k)).toList();
  if (tur == Tur.borc) {
    // "Ahmet'e", "Ayşe'den" -> kişi adı
    final ekli = sozler.where((k) => k.contains("'"));
    sozler = ekli.isNotEmpty ? [ekli.first.split("'").first] : sozler.take(2).toList();
  }
  final baslik = sozler.map(_buyuk).join(' ');
  return Taslak(tur, baslik.isEmpty ? (tur == Tur.borc ? '' : kategori) : baslik, kategori, tutar, tarih, alacak);
}

// ---------- SES KAYIT PANELİ ----------
Future<List<Taslak>?> sesliEklePaneli(BuildContext context) => showModalBottomSheet<List<Taslak>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1B1440),
      builder: (_) => const _SesPaneli(),
    );

class _SesPaneli extends StatefulWidget {
  const _SesPaneli();
  @override
  State<_SesPaneli> createState() => _SesPaneliState();
}

class _SesPaneliState extends State<_SesPaneli> {
  static const _vurgu = Color(0xFF7DF9C4);
  final _ses = SpeechToText();
  final _metin = TextEditingController();
  List<Taslak> _liste = [];
  bool _dinliyor = false;
  String? _hata;

  Future<void> _dinle() async {
    if (_dinliyor) {
      await _ses.stop();
      return;
    }
    final hazir = await _ses.initialize(
      onStatus: (s) {
        if (mounted) setState(() => _dinliyor = s == SpeechToText.listeningStatus);
      },
      onError: (e) {
        if (mounted) {
          setState(() {
            _dinliyor = false;
            _hata = 'Seni duyamadım. Mikrofona dokunup tekrar dene.';
          });
        }
      },
    );
    if (!mounted) return;
    if (!hazir) {
      setState(() => _hata = 'Ses tanıma açılamadı. Ayarlardan mikrofon ve konuşma tanıma iznini kontrol et.');
      return;
    }
    setState(() => _hata = null);
    await _ses.listen(
      onResult: (r) => _guncelle(r.recognizedWords, yaz: true),
      listenOptions: SpeechListenOptions(
        localeId: 'tr_TR',
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
      ),
    );
  }

  void _guncelle(String t, {bool yaz = false}) {
    if (!mounted) return;
    setState(() {
      if (yaz) _metin.text = t;
      _liste = cozumle(t);
    });
  }

  @override
  void dispose() {
    _ses.cancel();
    _metin.dispose();
    super.dispose();
  }

  Widget _kart(Taslak t) {
    final turAdi = t.tur == Tur.harcama
        ? 'Harcama · ${t.kategori}'
        : t.tur == Tur.abonelik
            ? 'Abonelik'
            : (t.alacak ? 'Alacağım var' : 'Borcum var');
    final d = t.tarih;
    return Card(
      key: ObjectKey(t),
      color: Colors.white10,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              flex: 3,
              child: TextFormField(
                initialValue: t.baslik,
                decoration: const InputDecoration(hintText: 'Ad yaz'),
                onChanged: (v) => setState(() => t.baslik = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TextFormField(
                initialValue: t.tutar.toStringAsFixed(2).replaceAll('.', ','),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(prefixText: '₺'),
                onChanged: (v) => setState(() => t.tutar = double.tryParse(v.replaceAll(',', '.')) ?? 0),
              ),
            ),
            IconButton(
              icon: const Icon(CupertinoIcons.xmark_circle_fill, color: Colors.white38),
              onPressed: () => setState(() => _liste.remove(t)),
            ),
          ]),
          // Yanlış anlaşıldıysa dokunarak türü değiştir
          TextButton(
            onPressed: () => setState(() {
              if (t.tur == Tur.borc && t.alacak) {
                t.alacak = false;
              } else {
                t.tur = Tur.values[(t.tur.index + 1) % 3];
                t.alacak = true;
              }
            }),
            child: Text('$turAdi (değiştir)', style: const TextStyle(color: _vurgu)),
          ),
          if (d != null) Text('Tarih: ${d.day}.${d.month}.${d.year}', style: const TextStyle(color: Colors.white54)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gecerli = _liste.isNotEmpty && _liste.every((t) => t.tutar > 0 && t.baslik.trim().isNotEmpty);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Söyle, ekleyeyim', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text(
            '“Markete 250 lira harcadım, ayrıca Ahmet\'e 500 lira borç verdim”',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white54),
          ),
          const SizedBox(height: 16),
          IconButton.filled(
            iconSize: 34,
            padding: const EdgeInsets.all(18),
            style: IconButton.styleFrom(backgroundColor: _dinliyor ? const Color(0xFFFF8FB1) : _vurgu),
            color: const Color(0xFF0B1026),
            icon: Icon(_dinliyor ? CupertinoIcons.stop_fill : CupertinoIcons.mic_fill),
            onPressed: _dinle,
          ),
          Text(_dinliyor ? 'Dinliyorum…' : 'Konuşmak için dokun'),
          if (_hata != null) Text(_hata!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF8FB1))),
          TextField(
            controller: _metin,
            maxLines: null,
            decoration: const InputDecoration(hintText: 'Söylediklerin burada görünür, elle de yazabilirsin'),
            onChanged: _guncelle,
          ),
          const SizedBox(height: 10),
          for (final t in _liste) _kart(t),
          if (_metin.text.isNotEmpty && _liste.isEmpty) const Text('Tutarı da söylemelisin.'),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: gecerli && !_dinliyor ? () => Navigator.pop(context, _liste) : null,
              child: Text('${_liste.length} kaydı ekle'),
            ),
          ),
        ]),
      ),
    );
  }
}