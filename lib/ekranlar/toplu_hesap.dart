import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../bicim.dart';
import '../servis/veri.dart';
import '../tema.dart';
import '../toplu_coz.dart';

/// Düzenlenebilir bir satır (kontrol tablosu).
class _Satir {
  _Satir(TopluSatir s)
      : ad = TextEditingController(text: s.ad),
        toplam = TextEditingController(text: s.toplam > 0 ? _yaz(s.toplam) : ''),
        odenen = TextEditingController(text: s.odenen > 0 ? _yaz(s.odenen) : '');

  final TextEditingController ad, toplam, odenen;
  bool secili = true;

  static String _yaz(double x) =>
      x == x.roundToDouble() ? x.toInt().toString() : x.toStringAsFixed(2).replaceAll('.', ',');

  static double sayi(TextEditingController c) {
    var t = c.text.trim().replaceAll(' ', '');
    if (t.isEmpty) return 0;
    if (t.contains(',')) {
      t = t.replaceAll('.', '').replaceAll(',', '.');
    } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
      t = t.replaceAll('.', '');
    }
    return double.tryParse(t) ?? 0;
  }

  void dispose() {
    ad.dispose();
    toplam.dispose();
    odenen.dispose();
  }
}

/// Toplu borç / alacak ekleme: kâğıdın fotoğrafını çek, galeriden seç ya da
/// listeyi yaz/yapıştır; satırlar kontrol tablosunda düzeltilip kaydedilir.
class TopluHesapEkle extends StatefulWidget {
  const TopluHesapEkle({super.key, required this.durum, required this.yon});
  final Durum durum;
  final String yon; // 'borc' | 'alacak'

  @override
  State<TopluHesapEkle> createState() => _TopluHesapEkleState();
}

class _TopluHesapEkleState extends State<TopluHesapEkle> {
  final List<_Satir> _satirlar = [];
  bool _okunuyor = false;
  bool _kaydediliyor = false;

  bool get borc => widget.yon != 'alacak';
  Durum get durum => widget.durum;

  @override
  void dispose() {
    for (final s in _satirlar) {
      s.dispose();
    }
    super.dispose();
  }

  void _ekle(List<TopluSatir> l) {
    if (l.isEmpty) {
      bildir(context, 'Satır bulunamadı. Her satıra bir kişi ve tutarlarını yazın.');
      return;
    }
    setState(() => _satirlar.addAll(l.map(_Satir.new)));
  }

  Future<void> _fotograf(ImageSource kaynak) async {
    try {
      final x = await ImagePicker().pickImage(source: kaynak, imageQuality: 95, maxWidth: 3000);
      if (x == null) return;
      setState(() => _okunuyor = true);
      final okuyucu = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final sonuc = await okuyucu.processImage(InputImage.fromFilePath(x.path));
        _ekle(topluSatirCoz(_satirlaraDiz(sonuc)));
      } finally {
        await okuyucu.close();
      }
    } catch (e) {
      if (mounted) bildir(context, hataYazisi(e));
    } finally {
      if (mounted) setState(() => _okunuyor = false);
    }
  }

  /// Okunan parçaları aynı yükseklikteki satırlar halinde soldan sağa dizer.
  String _satirlaraDiz(RecognizedText sonuc) {
    final parcalar = <TextLine>[for (final b in sonuc.blocks) ...b.lines]
      ..sort((a, b) => a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy));
    final gruplar = <List<TextLine>>[];
    for (final l in parcalar) {
      final h = l.boundingBox.height;
      if (gruplar.isNotEmpty &&
          (gruplar.last.first.boundingBox.center.dy - l.boundingBox.center.dy).abs() < h * 0.6) {
        gruplar.last.add(l);
      } else {
        gruplar.add([l]);
      }
    }
    return [
      for (final g in gruplar)
        (g..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left)))
            .map((l) => l.text)
            .join('  ')
    ].join('\n');
  }

  Future<void> _yaz() async {
    final c = TextEditingController();
    final metin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Listeyi yaz ya da yapıştır'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Her satıra bir kişi: ad, toplam, ödenen.\nÖrnek:\nAli Yılmaz 12000 7000\nKırtasiye 8000',
                  style: yaziSoluk),
              const SizedBox(height: 8),
              TextField(
                controller: c,
                autofocus: true,
                maxLines: 10,
                minLines: 6,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Oku')),
        ],
      ),
    );
    c.dispose();
    if (metin == null || metin.trim().isEmpty || !mounted) return;
    _ekle(topluSatirCoz(metin));
  }

  Future<void> _kaydet() async {
    final secili = _satirlar.where((s) => s.secili && s.ad.text.trim().isNotEmpty).toList();
    if (secili.isEmpty) return;
    setState(() => _kaydediliyor = true);
    final t = DateTime.now().millisecondsSinceEpoch;
    final kayitlar = [
      for (final s in secili)
        () {
          final toplam = _Satir.sayi(s.toplam);
          final odenen = _Satir.sayi(s.odenen);
          return <String, dynamic>{
            'ad': s.ad.text.trim(),
            'tur': 'Kişi',
            'birim': 'TL',
            'yon': widget.yon,
            if (toplam == 0) 'not': 'Tutar girilecek',
            'hareketler': [
              if (toplam > 0)
                {'tip': 'artis', 'tutar': toplam, 'ac': 'Açılış', 't': t, 'k': Veri.yeniKod()},
              if (odenen > 0)
                {
                  'tip': 'odeme',
                  'tutar': odenen,
                  'ac': borc ? 'Ödenen' : 'Tahsil edilen',
                  't': t + 1,
                  'k': Veri.yeniKod()
                },
            ],
          };
        }()
    ];
    try {
      await Veri.topluEkle(durum.iid, 'hesaplar', kayitlar, uid: durum.uid);
      if (!mounted) return;
      bildir(context, '${kayitlar.length} ${borc ? 'borç' : 'alacak'} eklendi.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) bildir(context, hataYazisi(e));
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final varOlan = {
      for (final h in durum.v.hesaplar)
        if ((h.s('yon') != 'alacak') == borc) h.s('ad').trim().toLowerCase()
    };
    final secili = _satirlar.where((s) => s.secili).toList();
    final toplam = secili.fold(0.0, (a, s) => a + _Satir.sayi(s.toplam));
    final odenen = secili.fold(0.0, (a, s) => a + _Satir.sayi(s.odenen));
    return Scaffold(
      appBar: AppBar(title: Text(borc ? 'Toplu Borç Ekle' : 'Toplu Alacak Ekle')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                      'Listenin fotoğrafını çek ya da yaz. Okunan satırları aşağıda kontrol et, '
                      'yanlışları düzelt, sonra kaydet.',
                      style: yaziSoluk),
                  const SizedBox(height: 10),
                  Buton(
                    yazi: 'Fotoğraf çek',
                    ikon: Icons.photo_camera,
                    renk: ButonRenk.yesil,
                    onTap: _okunuyor ? null : () => _fotograf(ImageSource.camera),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Buton(
                          yazi: 'Galeriden',
                          ikon: Icons.photo_library,
                          renk: ButonRenk.mavi,
                          onTap: _okunuyor ? null : () => _fotograf(ImageSource.gallery),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Buton(
                          yazi: 'Yaz / yapıştır',
                          ikon: Icons.edit_note,
                          renk: ButonRenk.mor,
                          onTap: _okunuyor ? null : _yaz,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_okunuyor)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_satirlar.isNotEmpty) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${secili.length} kişi seçili', style: yaziKalin),
                    Text(
                        'Toplam ${tl0(toplam)} · ${borc ? 'ödenen' : 'tahsil'} ${tl0(odenen)} · kalan ${tl0(toplam - odenen)}',
                        style: yaziSoluk),
                    const SizedBox(height: 4),
                    const Text('El yazısında isim ve rakamları mutlaka kontrol et.',
                        style: TextStyle(color: Renk.turuncu, fontSize: 13)),
                  ],
                ),
              ),
              for (var i = 0; i < _satirlar.length; i++) _satirKarti(i, varOlan),
            ],
          ],
        ),
      ),
      bottomNavigationBar: _satirlar.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Buton(
                  yazi: _kaydediliyor
                      ? 'Kaydediliyor…'
                      : '${secili.length} ${borc ? 'borcu' : 'alacağı'} kaydet',
                  ikon: Icons.check,
                  onTap: _kaydediliyor || secili.isEmpty ? null : _kaydet,
                ),
              ),
            ),
    );
  }

  Widget _satirKarti(int i, Set<String> varOlan) {
    final s = _satirlar[i];
    final ayni = varOlan.contains(s.ad.text.trim().toLowerCase());
    InputDecoration dek(String e) => InputDecoration(
          labelText: e,
          isDense: true,
          border: const OutlineInputBorder(),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      kenarRengi: ayni ? Renk.turuncu : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: s.secili,
            onChanged: (b) => setState(() => s.secili = b ?? false),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: s.ad,
                  decoration: dek('Ad'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: s.toplam,
                        decoration: dek('Toplam'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: s.odenen,
                        decoration: dek(borc ? 'Ödenen' : 'Tahsil'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                if (ayni)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Bu isimde kayıt zaten var; eklersen ikinci kayıt olur.',
                        style: TextStyle(color: Renk.turuncu, fontSize: 12)),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Renk.soluk),
            onPressed: () => setState(() => _satirlar.removeAt(i).dispose()),
          ),
        ],
      ),
    );
  }
}
