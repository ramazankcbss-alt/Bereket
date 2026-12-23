/// Toplu borç/alacak listesi çözücü.
///
/// Her satır bir kişi: "Ali Yılmaz 12.000 7.000" → ad, toplam, ödenen.
/// Ayraç olarak boşluk, ";", "|" ya da sekme kullanılabilir.
/// Tek sayı varsa toplam kabul edilir; satırda "ödendi" yazıyorsa ödenen = toplam.
/// "Toplam" ile başlayan ve adı olmayan satırlar atlanır.
class TopluSatir {
  TopluSatir({required this.ad, this.toplam = 0, this.odenen = 0});
  String ad;
  double toplam;
  double odenen;

  @override
  String toString() => '$ad | $toplam | $odenen';
}

final _sayiRe = RegExp(r'(?<![\d.,])(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{1,2}))?(?![\d])');
final _gereksiz = RegExp(
    r'(?<!\p{L})(tl|try|lira|ödendi|odendi|ödenen|odenen|kalan|tutar|borç|borc)(?!\p{L})|₺|[;|\t:=\-–—*•]',
    caseSensitive: false,
    unicode: true);

double _sayiCevir(String tam, String? kurus) {
  final t = double.tryParse(tam.replaceAll('.', '')) ?? 0;
  if (kurus == null) return t;
  return t + (double.tryParse(kurus.padRight(2, '0')) ?? 0) / 100;
}

String _kucuk(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase();

List<TopluSatir> topluSatirCoz(String metin) {
  final sonuc = <TopluSatir>[];
  for (var satir in metin.split(RegExp(r'\r?\n'))) {
    // Baştaki sıra numarasını at: "1. Ali 500" / "2) Veli 300".
    satir = satir.trim().replaceFirst(RegExp(r'^\d{1,3}[.)]\s+'), '');
    if (satir.isEmpty) continue;
    final kucuk = _kucuk(satir);
    final odendi = kucuk.contains('ödendi') || kucuk.contains('odendi');

    final sayilar = <double>[];
    for (final m in _sayiRe.allMatches(satir)) {
      sayilar.add(_sayiCevir(m.group(1)!, m.group(2)));
    }
    var ad = satir
        .replaceAll(_sayiRe, ' ')
        .replaceAll(_gereksiz, ' ')
        .replaceAll(RegExp(r'[,.]+\s*$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // Baştaki tek başına kalmış nokta/virgül.
    ad = ad.replaceAll(RegExp(r'^[,.\s]+'), '').trim();
    final adKucuk = _kucuk(ad);
    if (ad.length < 2) continue;
    if (adKucuk.contains('toplam') || RegExp(r'^(ad|isim|kişi)(\s|$)').hasMatch(adKucuk)) continue;

    var toplam = sayilar.isNotEmpty ? sayilar[0] : 0.0;
    var odenen = sayilar.length > 1 ? sayilar[1] : 0.0;
    if (sayilar.length == 1 && odendi) odenen = toplam;
    if (odenen > toplam && toplam > 0) odenen = toplam;
    sonuc.add(TopluSatir(ad: ad, toplam: toplam, odenen: odenen));
  }
  return sonuc;
}
