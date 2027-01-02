// Couleur du thème : une palette, ou une couleur à soi. Mêmes couleurs et même règle de lisibilité que ThemeColor.swift.
import 'package:cupertino_ui/cupertino_ui.dart';

import 'allure.dart';
import 'commun.dart';

const rose = Color(0xFFEC445A);
const palette = <String, (String, Color)>{
  'rose': ('Rose', rose),
  'rouge': ('Rouge', Color(0xFFD92D20)),
  'orange': ('Orange', Color(0xFFF07818)),
  'ambre': ('Ambre', Color(0xFFD09000)),
  'vert': ('Vert', Color(0xFF2FA84F)),
  'turquoise': ('Turquoise', Color(0xFF12A5A0)),
  'bleu': ('Bleu', Color(0xFF2F7FF0)),
  'indigo': ('Indigo', Color(0xFF6C69EC)),
  'violet': ('Violet', Color(0xFFA855E0)),
  'gris': ('Gris', Color(0xFF8E8E93)),
};

/// Le blanc des boutons doit se lire dessus, et la couleur se voir sur fond noir.
Color lisible(Color c) {
  for (var i = 0; i < 80 && c.computeLuminance() > .40; i++) {
    c = Color.lerp(c, const Color(0xFF000000), .05)!;
  }
  for (var i = 0; i < 80 && c.computeLuminance() < .08; i++) {
    c = Color.lerp(c, const Color(0xFFFFFFFF), .05)!;
  }
  return c;
}

Color couleurTheme(String choix) {
  final p = palette[choix];
  if (p != null) return p.$2;
  final n = RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(choix) ? int.parse(choix.substring(1), radix: 16) : null;
  return n == null ? rose : lisible(Color(0xFF000000 | n));
}

String enTexte(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Pastilles de la palette, et la dernière pour une couleur à soi.
class ChoixCouleur extends StatelessWidget {
  const ChoixCouleur({super.key});
  @override
  Widget build(BuildContext context) {
    final d = Chez.de(context), choisi = d.reglage('couleur', 'rose'), sien = !palette.containsKey(choisi);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(spacing: 12, runSpacing: 12, children: [
        for (final p in palette.entries) pastille(context, p.value.$1, p.value.$2, p.key == choisi, () => d.regler('couleur', p.key)),
        pastille(context, 'Autre couleur', sien ? couleurTheme(choisi) : null, sien, () => _autre(context)),
      ]),
    );
  }

  Widget pastille(BuildContext context, String nom, Color? c, bool choisie, VoidCallback action) => Semantics(
        label: nom,
        button: true,
        selected: choisie,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(42, 42),
          onPressed: action,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 2.5, color: choisie ? context.texte : const Color(0x00000000))),
            padding: const EdgeInsets.all(3),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: c, gradient: c == null ? SweepGradient(colors: [for (var i = 0; i <= 6; i++) HSVColor.fromAHSV(1, i * 60 % 360, .75, .95).toColor()]) : null),
              child: choisie ? const Icon(CupertinoIcons.checkmark, size: 17, color: CupertinoColors.white) : null,
            ),
          ),
        ),
      );

  Future<void> _autre(BuildContext context) async {
    final d = Chez.lire(context);
    final c = await showCupertinoDialog<Color>(context: context, barrierDismissible: true, builder: (_) => Palette(couleurTheme(d.reglage('couleur', 'rose'))));
    if (c != null) await d.regler('couleur', enTexte(c));
  }
}

const colonnes = 12, lignes = 10;

/// Grille de la palette : des gris en haut, puis chaque teinte du plus sombre au plus clair.
Color caseGrille(int x, int y) => y == 0
    ? HSLColor.fromAHSL(1, 0, 0, 1 - x / (colonnes - 1)).toColor()
    : HSLColor.fromAHSL(1, (195 + x * 360 / colonnes) % 360, .85, .14 + (y - 1) * .74 / (lignes - 2)).toColor();

/// Spectre : la teinte de gauche à droite, du blanc en haut au noir en bas.
Color caseSpectre(double x, double y) => HSLColor.fromAHSL(1, x * 360 % 360, 1, 1 - y).toColor();

/// Une couleur à soi, comme le choix de couleur de l'iPad : grille, spectre, curseurs ou code.
class Palette extends StatefulWidget {
  const Palette(this.depart, {this.vue = 'Grille', super.key});
  final Color depart;
  final String vue;
  @override
  State<Palette> createState() => _Palette();
}

class _Palette extends State<Palette> {
  late HSVColor c = HSVColor.fromColor(widget.depart);
  late final code = TextEditingController(text: enTexte(widget.depart).substring(1));
  late String vue = widget.vue;
  Offset? repere;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  void _prendre(HSVColor v, {bool ecrit = false, Offset? ou}) => setState(() {
        c = v;
        repere = ou;
        if (!ecrit) code.text = enTexte(lisible(v.toColor())).substring(1);
      });

  void _code(String t) {
    final n = t.trim().replaceFirst('#', '');
    if (RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(n)) _prendre(HSVColor.fromColor(Color(0xFF000000 | int.parse(n, radix: 16))), ecrit: true);
  }

  /// Un cadre qui suit la souris, même quand elle en sort.
  Widget _cadre(String cle, CustomPainter dessin, void Function(double x, double y) prendre) => LayoutBuilder(builder: (_, l) {
        void suivre(Offset p) => prendre((p.dx / l.maxWidth).clamp(0, 1), (p.dy / l.maxHeight).clamp(0, 1));
        return GestureDetector(
          key: ValueKey(cle),
          behavior: HitTestBehavior.opaque,
          onPanDown: (e) => suivre(e.localPosition),
          onPanUpdate: (e) => suivre(e.localPosition),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: CustomPaint(painter: dessin, size: Size.infinite)),
        );
      });

  Widget _curseur(String nom, double v, double max, HSVColor Function(double) f) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          SizedBox(width: 80, child: Text(nom)),
          Expanded(child: CupertinoSlider(value: v.clamp(0, max), max: max, activeColor: lisible(c.toColor()), onChanged: (n) => _prendre(f(n)))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final fini = lisible(c.toColor());
    return Center(
      child: Container(
        width: 420,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: context.fond, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.trait, width: .7)),
        child: DefaultTextStyle(
          style: CupertinoTheme.of(context).textTheme.textStyle,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Autre couleur', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            CupertinoSlidingSegmentedControl<String>(
              groupValue: vue,
              children: {for (final n in ['Grille', 'Spectre', 'Curseurs']) n: Text(n, style: const TextStyle(fontSize: 14))},
              onValueChanged: (v) => setState(() {
                vue = v!;
                repere = null;
              }),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 300,
              child: switch (vue) {
                'Grille' => _cadre('grille', _Grille(repere), (x, y) {
                    final i = (x * colonnes).floor().clamp(0, colonnes - 1), j = (y * lignes).floor().clamp(0, lignes - 1);
                    _prendre(HSVColor.fromColor(caseGrille(i, j)), ou: Offset(i.toDouble(), j.toDouble()));
                  }),
                'Spectre' => _cadre('spectre', _Spectre(repere), (x, y) => _prendre(HSVColor.fromColor(caseSpectre(x, y)), ou: Offset(x, y))),
                _ => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _curseur('Teinte', c.hue, 359, (n) => c.withHue(n)),
                    _curseur('Intensité', c.saturation, 1, (n) => c.withSaturation(n)),
                    _curseur('Clarté', c.value, 1, (n) => c.withValue(n)),
                  ]),
              },
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: fini, borderRadius: BorderRadius.circular(20)),
                  child: const Text('Continuer la lecture', style: TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w500)),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(width: 116, child: CupertinoTextField(controller: code, prefix: Padding(padding: const EdgeInsets.only(left: 10), child: Text('#', style: TextStyle(color: context.gris))), maxLength: 7, onChanged: _code, decoration: BoxDecoration(color: context.rempli, borderRadius: BorderRadius.circular(8)))),
            ]),
            const SizedBox(height: 8),
            Text('Une couleur trop claire ou trop sombre est un peu ajustée pour rester lisible.', style: TextStyle(fontSize: 13, color: context.gris)),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              CupertinoButton(onPressed: () => Navigator.pop(context), child: Text('Annuler', style: TextStyle(color: fini))),
              CupertinoButton(onPressed: () => Navigator.pop(context, fini), child: Text('OK', style: TextStyle(color: fini, fontWeight: FontWeight.w600))),
            ]),
          ]),
        ),
      ),
    );
  }
}

void _cercle(Canvas t, Rect r) {
  t.drawOval(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 5..color = const Color(0x66000000));
  t.drawOval(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = const Color(0xFFFFFFFF));
}

class _Grille extends CustomPainter {
  const _Grille(this.choisie);
  final Offset? choisie;
  @override
  void paint(Canvas canvas, Size s) {
    final l = s.width / colonnes, h = s.height / lignes;
    for (var y = 0; y < lignes; y++) {
      for (var x = 0; x < colonnes; x++) {
        // un demi-point de plus : sans lui, un trait fin passe entre deux cases
        canvas.drawRect(Rect.fromLTWH(x * l, y * h, l + .5, h + .5), Paint()..color = caseGrille(x, y));
      }
    }
    if (choisie case final c?) _cercle(canvas, Rect.fromCenter(center: Offset((c.dx + .5) * l, (c.dy + .5) * h), width: 22, height: 22));
  }

  @override
  bool shouldRepaint(_Grille a) => a.choisie != choisie;
}

class _Spectre extends CustomPainter {
  const _Spectre(this.repere);
  final Offset? repere;
  @override
  void paint(Canvas canvas, Size s) {
    final r = Offset.zero & s;
    canvas.drawRect(r, Paint()..shader = LinearGradient(colors: [for (var i = 0; i <= 6; i++) caseSpectre(i / 6, .5)]).createShader(r));
    canvas.drawRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF), Color(0x00000000), Color(0xFF000000)], stops: [0, .5, .5, 1]).createShader(r));
    if (repere case final p?) _cercle(canvas, Rect.fromCenter(center: Offset(p.dx * s.width, p.dy * s.height), width: 24, height: 24));
  }

  @override
  bool shouldRepaint(_Spectre a) => a.repere != repere;
}
