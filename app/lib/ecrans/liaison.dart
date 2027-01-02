// Liaison avec l'iPad et l'iPhone : bouton de la fiche, appareils reliés, QR code et chapitres reçus.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import '../coeur/traduction.dart';
import 'allure.dart';
import 'commun.dart';

/// Redemande l'état tant que l'écran est montré.
mixin _Suivi<T extends StatefulWidget> on State<T> {
  late final Traduction m = Chez.moteur(context)!;
  Liaison? etat;
  bool lue = false;
  Timer? _tour;
  Duration get pas;

  Future<void> lire() async {
    _tour?.cancel();
    final e = await m.liaison();
    if (!mounted) return;
    setState(() {
      etat = e;
      lue = true;
    });
    _tour = Timer(pas, lire);
  }

  @override
  void initState() {
    super.initState();
    unawaited(lire());
  }

  @override
  void dispose() {
    _tour?.cancel();
    super.dispose();
  }
}

/// Ce que dit la pastille, comme sur l'iPad.
({String texte, Color couleur}) resume(Liaison? l, {bool lue = true}) {
  if (!lue) return (texte: 'Recherche…', couleur: CupertinoColors.systemGrey);
  if (l == null) return (texte: 'Le moteur ne répond pas', couleur: CupertinoColors.systemRed);
  if (l.appareils.isEmpty) return (texte: 'Aucun appareil relié', couleur: CupertinoColors.systemGrey);
  if (!l.ecoute) return (texte: 'Un autre Yomibulle est ouvert sur ce PC', couleur: CupertinoColors.systemOrange);
  final la = l.appareils.where(Liaison.present).map((a) => a.nom).toList();
  return la.isEmpty ? (texte: 'Aucun appareil à portée', couleur: CupertinoColors.systemGrey) : (texte: 'Relié : ${la.join(', ')}', couleur: CupertinoColors.systemGreen);
}

class BoutonLiaison extends StatefulWidget {
  const BoutonLiaison(this.reglages, {super.key});
  final VoidCallback reglages;
  @override
  State<BoutonLiaison> createState() => _BoutonLiaison();
}

class _BoutonLiaison extends State<BoutonLiaison> with _Suivi {
  @override
  Duration get pas => const Duration(seconds: 10);

  @override
  Widget build(BuildContext context) {
    final r = resume(etat, lue: lue);
    return Semantics(
      label: 'Liaison avec l’iPad et l’iPhone',
      value: r.texte,
      button: true,
      child: Builder(
        builder: (c) => CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(40, 32),
          borderRadius: BorderRadius.circular(6),
          color: context.rempli,
          onPressed: () => menu(c, titre: r.texte, [
            choix('Vérifier maintenant', lire, icone: CupertinoIcons.arrow_clockwise),
            choix('Réglages de la liaison', widget.reglages, icone: CupertinoIcons.gear),
          ]),
          child: SizedBox(
            width: 40,
            height: 32,
            child: Stack(children: [
              Center(child: Icon(CupertinoIcons.device_phone_portrait, size: 17, color: context.accent)),
              Positioned(right: 3, top: 3, child: Container(width: 9, height: 9, decoration: BoxDecoration(color: r.couleur, shape: BoxShape.circle))),
            ]),
          ),
        ),
      ),
    );
  }
}

class ReglagesLiaison extends StatefulWidget {
  const ReglagesLiaison({super.key});
  @override
  State<ReglagesLiaison> createState() => _ReglagesLiaison();
}

class _ReglagesLiaison extends State<ReglagesLiaison> with _Suivi {
  @override
  Duration get pas => const Duration(seconds: 3);

  Future<void> _relier() async {
    await showCupertinoDialog<void>(context: context, builder: (_) => CodeLiaison(m));
    await lire();
  }

  Future<void> _delier(AppareilRelie a) async {
    if (!await confirmer(context, 'Retirer « ${a.nom} » ?', 'Il ne pourra plus utiliser ce PC. Pour le remettre, il faudra lire un nouveau code.', 'Retirer')) return;
    await m.delier(a.id);
    await lire();
  }

  Future<void> _rendre(ChapitreRecu c) async {
    if (!c.fini && !await confirmer(context, 'Arrêter ce chapitre ?', 'Ses pages déjà faites ici partent aussi. L’appareil pourra le renvoyer.', 'Arrêter')) return;
    await m.rendre(c);
    await lire();
  }

  Widget _retirer(String nom, VoidCallback a) => Semantics(
        label: nom,
        button: true,
        child: CupertinoButton(padding: EdgeInsets.zero, minimumSize: const Size(44, 44), onPressed: a, child: Icon(CupertinoIcons.xmark_circle, size: 19, color: context.gris)),
      );

  @override
  Widget build(BuildContext context) {
    final d = Chez.de(context), l = etat, gris = TextStyle(fontSize: 14, color: context.gris);
    Widget ligne(String nom, String detail, Widget bouton) => Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Row(children: [
              Expanded(child: Text(nom, maxLines: 1, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 12),
              Text(detail, style: gris),
              bouton,
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      groupe(context, 'Appareils reliés', [
        for (final a in l?.appareils ?? const <AppareilRelie>[])
          ligne(a.nom, Liaison.present(a) ? 'Connecté' : a.vu == null ? 'Pas encore vu' : 'Vu à ${heure(a.vu!)}', _retirer('Retirer ${a.nom}', () => _delier(a))),
        Survol(action: _relier, child: rang('Relier un appareil', Icon(CupertinoIcons.qrcode, size: 20, color: context.accent))),
      ], lue && l == null
          ? 'Le moteur ne répond pas. Ferme Yomibulle puis rouvre-le.'
          : l != null && l.appareils.isNotEmpty && !l.ecoute
              ? 'Un autre Yomibulle est ouvert sur ce PC et tient la liaison. Ferme-le : celui-ci prend le relais en quelques secondes.'
              : 'Sur le même Wi-Fi, avec Yomibulle ouvert ici. L’avancée, la bibliothèque et toutes les pages traduites s’échangent dès qu’un appareil se connecte.'),
      groupe(context, 'Chapitres reçus', [
        if (l == null || l.recus.isEmpty) rang('Aucun chapitre', const SizedBox.shrink()),
        for (final c in l?.recus ?? const <ChapitreRecu>[])
          ligne('${c.serie}, ${c.chap}', c.fini ? 'Fini' : c.etape.isNotEmpty ? c.etape : '${c.faites} sur ${c.total}', _retirer(c.fini ? 'Retirer ${c.serie}, ${c.chap}' : 'Arrêter ${c.serie}, ${c.chap}', () => _rendre(c))),
      ], 'Ce PC les traduit seul, même si l’app est fermée sur l’appareil. Ta lecture ici passe toujours devant. Si tu fermes Yomibulle, le chapitre en cours se termine d’abord.'),
      groupe(context, 'Envoyer des CBZ', [
        Survol(action: () => showCupertinoDialog<void>(context: context, builder: (_) => EnvoiCbz(m, d.dossierCbz)), child: rang('Envoyer mes CBZ', Icon(CupertinoIcons.share, size: 19, color: context.accent))),
      ], 'Pour télécharger tes chapitres sur l’iPad ou l’iPhone avec Safari, même sans liaison.'),
      groupe(context, 'Fiche d’une série', [
        rang('État de la liaison', CupertinoSwitch(value: d.reglage('liaison.bouton', true), activeTrackColor: context.accent, onChanged: (v) => d.regler('liaison.bouton', v))),
      ]),
    ]);
  }
}

/// Le QR code à lire avec l'appareil. Il ne vaut plus rien une fois la fenêtre fermée.
class CodeLiaison extends StatefulWidget {
  const CodeLiaison(this.moteur, {super.key});
  final Traduction moteur;
  @override
  State<CodeLiaison> createState() => _CodeLiaison();
}

class _CodeLiaison extends State<CodeLiaison> {
  ({String id, String code})? code;
  String? message;
  Timer? tour;

  @override
  void initState() {
    super.initState();
    unawaited(_nouveau());
    tour = Timer.periodic(const Duration(milliseconds: 1500), (_) => _regarder());
  }

  @override
  void dispose() {
    tour?.cancel();
    unawaited(widget.moteur.finirCode());
    super.dispose();
  }

  Future<void> _nouveau() async {
    final c = await widget.moteur.nouveauCode();
    if (!mounted) return;
    setState(() {
      code = c;
      if (c == null) message = 'La liaison ne s’ouvre pas. Ferme l’autre Yomibulle ouvert sur ce PC, vérifie le réseau, puis réessaie.';
    });
  }

  Future<void> _regarder() async {
    final c = code;
    if (c == null) return;
    final a = (await widget.moteur.liaison())?.appareils.where((x) => x.id == c.id).firstOrNull;
    if (!mounted || a == null) return;
    setState(() {
      message = '« ${a.nom} » est relié.';
      code = null;
    });
    tour?.cancel();
  }

  @override
  Widget build(BuildContext context) => CupertinoAlertDialog(
        title: Text(message == null ? 'Relier un appareil' : message!),
        content: message != null
            ? null
            : Column(children: [
                const SizedBox(height: 12),
                SizedBox(width: 216, height: 216, child: code == null ? const CupertinoActivityIndicator() : CustomPaint(key: const ValueKey('qr'), painter: DessinCode(code!.code))),
                const SizedBox(height: 12),
                const Text('Mets l’appareil sur le même Wi-Fi, lis ce code avec son appareil photo, puis ouvre-le dans Yomibulle. Si Windows demande une autorisation, clique sur Autoriser. Ce code vaut une clé : ne le partage pas.'),
              ]),
        actions: [
          if (code != null)
            CupertinoDialogAction(
              onPressed: () => Clipboard.setData(ClipboardData(text: code!.code)),
              child: const Text('Copier le code'),
            ),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        ],
      );
}

/// Une adresse secrète, ouverte sur le Wi-Fi seulement tant que cette fenêtre est là.
class EnvoiCbz extends StatefulWidget {
  const EnvoiCbz(this.moteur, this.dossier, {super.key});
  final Traduction moteur;
  final String dossier;
  @override
  State<EnvoiCbz> createState() => _EnvoiCbz();
}

class _EnvoiCbz extends State<EnvoiCbz> {
  String? adresse, souci;

  @override
  void initState() {
    super.initState();
    unawaited(_ouvrir());
  }

  @override
  void dispose() {
    unawaited(widget.moteur.demander('DELETE', 'phone').catchError((Object _) => null));
    super.dispose();
  }

  Future<void> _ouvrir() async {
    try {
      await widget.moteur.demander('PUT', 'cbz/dossier', widget.dossier);
      adresse = ((await widget.moteur.demander('POST', 'phone')) as List).first as String;
    } catch (e) {
      souci = raison(e);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => CupertinoAlertDialog(
        title: const Text('Envoyer mes CBZ'),
        content: souci != null
            ? Text(souci!)
            : Column(children: [
                const SizedBox(height: 12),
                SizedBox(width: 216, height: 216, child: adresse == null ? const CupertinoActivityIndicator() : CustomPaint(key: const ValueKey('qr'), painter: DessinCode(adresse!))),
                const SizedBox(height: 12),
                const Text('Mets l’appareil sur le même Wi-Fi et lis ce code avec son appareil photo. Garde cette fenêtre ouverte pendant le téléchargement : la fermer arrête l’envoi. Si Windows demande une autorisation, clique sur Autoriser.'),
              ]),
        actions: [
          if (adresse != null) CupertinoDialogAction(onPressed: () => Clipboard.setData(ClipboardData(text: adresse!)), child: const Text('Copier l’adresse')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
        ],
      );
}

/// Toujours noir sur blanc : un appareil photo lit mal l'inverse.
class DessinCode extends CustomPainter {
  DessinCode(this.texte) : image = QrImage(QrCode(payload: QrPayload.fromString(texte)));
  final String texte;
  final QrImage image;
  @override
  void paint(Canvas canvas, Size size) {
    const marge = 4;
    final n = image.moduleCount, c = size.width / (n + 2 * marge), noir = Paint()..color = const Color(0xFF000000)..isAntiAlias = false;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)), Paint()..color = const Color(0xFFFFFFFF));
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (image.isDark(y, x)) canvas.drawRect(Rect.fromLTRB((x + marge) * c, (y + marge) * c, (x + marge + 1) * c, (y + marge + 1) * c), noir);
      }
    }
  }

  @override
  bool shouldRepaint(DessinCode a) => a.texte != texte;
}
