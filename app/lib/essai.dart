// ignore_for_file: use_build_context_synchronously
// Essai automatique : avec YOMIBULLE_ESSAI=<dossier>, l'app parcourt ses écrans, les photographie, mesure sa fluidité et se ferme.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'coeur/depot.dart';
import 'ecrans/bibliotheque.dart';
import 'ecrans/cles.dart';
import 'ecrans/commun.dart';
import 'ecrans/convertir.dart';
import 'ecrans/couleur.dart';
import 'ecrans/lecteur.dart';
import 'ecrans/lecteur_bande.dart';
import 'ecrans/lecteur_pages.dart';
import 'ecrans/liaison.dart';
import 'ecrans/panneau.dart';
import 'ecrans/reglages.dart';
import 'ecrans/serie_reglages.dart';
import 'ecrans/traducteur.dart';
import 'main.dart';

class Essai {
  Essai(this.a);
  static final dossier = Platform.environment['YOMIBULLE_ESSAI'];
  final AccueilState a;

  Future<void> attendre(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> photo(String nom) async {
    await attendre(900);
    RenderObject? r = a.context.findRenderObject();
    RenderRepaintBoundary? tout;
    for (; r != null; r = r.parent) {
      if (r is RenderRepaintBoundary) tout = r;
    }
    final i = await tout!.toImage();
    File('$dossier/$nom.png').writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  }

  Future<void> lancer() async {
    final j = <String, Object>{'series': a.depot.series.length, 'historique': a.depot.historique.length, 'erreur': a.depot.erreur ?? ''};
    await attendre(3000);
    final lectures = Platform.environment['YOMIBULLE_ESSAI_LECTEUR'];
    if (lectures != null) {
      for (final n in lectures.split('|')) {
        j[n] = await lecture(n).catchError((Object e, StackTrace s) => <String, Object>{'panne': '$e $s'});
      }
      j['memoire Mo'] = ProcessInfo.currentRss >> 20;
      File('$dossier/mesure.json').writeAsStringSync(jsonEncode(j));
      exit(0);
    }
    final longue = Platform.environment['YOMIBULLE_ESSAI_MEMOIRE'];
    if (longue != null) {
      for (final n in longue.split('|')) {
        j[n] = await memoire(n).catchError((Object e, StackTrace s) => <String, Object>{'panne': '$e $s'});
      }
      File('$dossier/mesure-memoire.json').writeAsStringSync(jsonEncode(j));
      exit(0);
    }
    final traduite = Platform.environment['YOMIBULLE_ESSAI_TRADUIRE'];
    if (traduite != null) {
      j[traduite] = await traduction(traduite).catchError((Object e, StackTrace s) => <String, Object>{'panne': '$e $s'});
      File('$dossier/mesure-traduction.json').writeAsStringSync(jsonEncode(j));
      exit(0);
    }
    if (Platform.environment['YOMIBULLE_ESSAI_FENETRES'] case final dossierAConvertir?) {
      await fenetres(dossierAConvertir, j).catchError((Object e, StackTrace s) => j['panne'] = '$e $s');
      File('$dossier/mesure-fenetres.json').writeAsStringSync(jsonEncode(j));
      exit(0);
    }
    await photo('1-bibliotheque');
    final images = <FrameTiming>[];
    void noter(List<FrameTiming> l) => images.addAll(l);
    SchedulerBinding.instance.addTimingsCallback(noter);
    BibliothequeState? b;
    void chercher(Element e) => e is StatefulElement && e.state is BibliothequeState ? b ??= e.state as BibliothequeState : e.visitChildren(chercher);
    a.context.visitChildElements(chercher);
    if (b!.defile.hasClients && b!.defile.position.maxScrollExtent > 0) {
      await b!.defile.animateTo(b!.defile.position.maxScrollExtent, duration: const Duration(seconds: 4), curve: Curves.linear);
      await attendre(1000);
      final t = [for (var i = 1; i < images.length; i++) (images[i].timestampInMicroseconds(ui.FramePhase.rasterFinish) - images[i - 1].timestampInMicroseconds(ui.FramePhase.rasterFinish)) / 1000]..sort();
      if (t.length > 10) j['defilement'] = {'images': t.length, 'median ms': t[t.length ~/ 2], '99% ms': t[(t.length * .99).floor()], 'pire ms': t.last};
      b!.defile.jumpTo(0);
    }
    SchedulerBinding.instance.removeTimingsCallback(noter);
    for (final (nom, s) in [('2-fiche-cbz', a.depot.series.where((s) => s.locale && s.chapitres.any((c) => c.surPC)).firstOrNull), ('3-fiche-en-ligne', a.depot.series.where((s) => !s.locale).firstOrNull)]) {
      if (s == null) continue;
      a.ouvrir(s);
      await photo(nom);
      if (nom.startsWith('2')) {
        menuSerie(a.context, s, const Offset(300, 250));
        await photo('2b-menu');
        Navigator.of(a.context, rootNavigator: true).pop();
      }
      a.retour();
    }
    a.aller(Onglet.historique);
    await photo('4-historique');
    a.aller(Onglet.reglages);
    await photo('5-parametres');
    await a.depot.regler('couleur', 'bleu');
    await photo('5b-couleur');
    for (final r in Rubrique.values.skip(1)) {
      etat<ReglagesState>()!.choisir(r);
      await attendre(250);
      await photo('5c-${r.name}');
    }
    a.aller(Onglet.recherche);
    a.recherche.text = 'so';
    await photo('6-recherche');
    a.aller(Onglet.bibliotheque);
    await a.depot.regler('theme', a.context.mounted && CupertinoTheme.brightnessOf(a.context) == Brightness.dark ? 'clair' : 'sombre');
    await photo('7-autre-theme');
    if (Platform.environment['YOMIBULLE_ESSAI_AJOUT'] != null) {
      // la fenêtre de Windows est remplie par le script d'essai
      await a.ajouter();
      j['apres ajout'] = a.depot.series.length;
    }
    j['memoire Mo'] = ProcessInfo.currentRss >> 20;
    File('$dossier/mesure.json').writeAsStringSync(jsonEncode(j));
    exit(0);
  }

  /// Les fenêtres de réglages avec le vrai moteur. Rien n'est modifié, sauf une conversion du dossier donné.
  Future<void> fenetres(String source, Map<String, Object> j) async {
    final m = Chez.moteur(a.context)!, serie = a.depot.series.firstWhere((s) => s.locale).titre;
    Future<void> montrer(String nom, Widget w, [Future<void> Function()? avec]) async {
      panneau(a.context, nom, w).ignore();
      for (var i = 0; i < 100; i++) {
        await attendre(200);
        if (!charge()) break;
      }
      await avec?.call();
      await photo(nom);
      Navigator.of(a.context, rootNavigator: true).pop();
      await attendre(400);
    }

    for (final v in ['Grille', 'Spectre', 'Curseurs']) {
      showCupertinoDialog<void>(context: a.context, builder: (_) => Palette(couleurTheme('bleu'), vue: v)).ignore();
      await photo('0-palette-$v');
      Navigator.of(a.context, rootNavigator: true).pop();
      await attendre(400);
    }
    await montrer('a-cles', const ClesStyle());
    final services = [for (final s in (await m.reglage('cles'))['services'] as List) Service.lire(s as Map)];
    await montrer('b-service', CleService(services.first));
    await montrer('c-ia', const IaDuPc());
    await montrer('d-lexique', Lexique(serie));
    await montrer('e-personnages', Personnages(serie));
    await montrer('f-police', PoliceSerie(serie));
    await montrer('g-polices', const MesPolices());
    await m.fonction('convertir', {'q': 'vider'});
    await m.fonction('convertir', {'q': 'ajouter', 'fichiers': await m.demander('POST', 'convertir/fichiers', fichiersDuDossier(source))});
    Map<Object?, Object?> e = const {};
    Future<void> finir(String quoi) async {
      for (var i = 0; i < 150; i++) {
        e = await m.fonction('convertir', {'q': 'etat'}) as Map;
        if (e[quoi] != true) return;
        await attendre(200);
      }
    }

    await finir('lecture');
    await montrer('h-convertir', const Convertir());
    final bon = (e['fichiers'] as List).firstWhere((f) => f['mauvais'] == false);
    await montrer('i-apercu', Apercu(bon['id'] as int, bon['web'] as bool));
    await m.demander('PUT', 'cbz/dossier', a.depot.dossierCbz);
    await m.fonction('convertir', {'q': 'lancer', 'remplacer': true});
    await attendre(500);
    await finir('travail');
    j['converti'] = [for (final f in e['fichiers'] as List) '${f['nom']} : ${f['etat']}'];
    await a.depot.relire();
    j['series apres'] = [for (final s in a.depot.series) if (s.locale) s.titre];
    await montrer('j-converti', const Convertir());
    showCupertinoDialog<void>(context: a.context, builder: (_) => EnvoiCbz(m, a.depot.dossierCbz)).ignore();
    await attendre(1500);
    await photo('k-envoi');
    Navigator.of(a.context, rootNavigator: true).pop();
    await attendre(500);
  }

  /// Un écran attend encore le moteur.
  bool charge() {
    var r = false;
    void chercher(Element e) {
      if (e.widget is CupertinoActivityIndicator) r = true;
      e.visitChildren(chercher);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(chercher);
    return r;
  }

  T? etat<T extends State>() {
    T? r;
    void chercher(Element e) {
      if (e is StatefulElement && e.state is T) r = e.state as T;
      e.visitChildren(chercher);
    }

    WidgetsBinding.instance.rootElement!.visitChildren(chercher);
    return r;
  }

  Map<String, Object> fluidite(List<FrameTiming> images) {
    final t = [for (var i = 1; i < images.length; i++) (images[i].timestampInMicroseconds(ui.FramePhase.rasterFinish) - images[i - 1].timestampInMicroseconds(ui.FramePhase.rasterFinish)) / 1000]..sort();
    final w = [for (final i in images) i.totalSpan.inMicroseconds / 1000]..sort();
    return t.length < 10 ? {'images': t.length} : {'travail 99% ms': w[(w.length * .99).floor()], 'travail pire ms': w.last, 'images': t.length, 'median ms': t[t.length ~/ 2], '99% ms': t[(t.length * .99).floor()], 'pire ms': t.last};
  }

  /// Longue lecture en plein écran : ce que l'application garde, au fil des pages puis au repos.
  Future<Map<String, Object>> memoire(String nom) async {
    final j = <String, Object>{}, s = a.depot.serie('local', nom)!, l = <int>[], cache = PaintingBinding.instance.imageCache;
    final debut = ProcessInfo.currentRss >> 20, sortie = lire(a.context, s, s.chapitres.first);
    await attendre(1500);
    final e = etat<LecteurState>()!..ecran();
    await attendre(800);
    final b = etat<VueBandeState>();
    for (var i = 0; i < 20; i++) {
      if (b != null) {
        final d = b.defile.position;
        await b.defile.animateTo((d.pixels + 3000).clamp(0, d.maxScrollExtent), duration: const Duration(milliseconds: 450), curve: Curves.linear);
      } else {
        e.vue!.pas(1);
        await attendre(450);
      }
      if (i % 4 == 3) l.add(ProcessInfo.currentRss >> 20);
    }
    // ce qu'on fait vraiment en lisant : élargir, laisser défiler, passer de l'original au français
    Future<void> usage(String n, int fois, Future<void> Function(int) f) async {
      var haut = 0;
      for (var i = 0; i < fois; i++) {
        await f(i);
        haut = math.max(haut, ProcessInfo.currentRss >> 20);
      }
      j['$n Mo'] = [haut, ProcessInfo.currentRss >> 20];
    }

    await usage('largeur', 30, (i) async {
      e.vue!.zoomer(i % 10 < 5 ? 1.25 : .8);
      await attendre(120);
    });
    if (b != null) {
      e.defiler();
      await usage('defilement seul', 10, (_) => attendre(500));
      e.defiler();
    }
    if (e.moteur != null) {
      await usage('traduit ou non', 8, (_) async {
        e.basculer();
        await attendre(500);
      });
    }
    await usage('sauts', 20, (i) async {
      e.vue!.allerA((i * 37) % e.seance.ouvert!.total);
      await attendre(150);
    });
    await usage('fleche gardee', 300, (i) async {
      e.vue!.pas(i % 100 < 50 ? 1 : -1);
      await attendre(40);
    });
    await attendre(4000);
    j['apres la fleche Mo'] = ProcessInfo.currentRss >> 20;
    j['avant Mo'] = debut;
    j['pendant Mo'] = l;
    j['page'] = e.seance.page + 1;
    await attendre(3000);
    j['au repos Mo'] = ProcessInfo.currentRss >> 20;
    e.ecran();
    e.fermer();
    await sortie;
    await attendre(1500);
    j['lecteur ferme Mo'] = ProcessInfo.currentRss >> 20;
    await usage('ouvrir et fermer', 8, (_) async {
      final f = lire(a.context, s, s.chapitres.first);
      await attendre(700);
      etat<LecteurState>()?.fermer();
      await f;
    });
    a.aller(Onglet.bibliotheque);
    await attendre(400);
    final g = etat<BibliothequeState>()!.defile;
    await usage('bibliotheque', 6, (i) async {
      await g.animateTo(i.isEven ? g.position.maxScrollExtent : 0, duration: const Duration(milliseconds: 500), curve: Curves.linear);
      await attendre(150);
    });
    j['cache images Mo'] = cache.currentSizeBytes >> 20;
    return j;
  }

  /// Lit une série pendant que le vrai moteur la traduit : délais, fluidité et photos.
  Future<Map<String, Object>> traduction(String nom) async {
    final j = <String, Object>{}, s = a.depot.serie('local', nom)!, m = Chez.moteur(a.context)!, t = Stopwatch()..start();
    if (!traduiteSerie(s)) traduire(a.context, s);
    a.ouvrir(s);
    await photo('T-1-fiche');
    await m.charger();
    j['traducteur'] = m.choisi?.nom ?? '?';
    j['moteur pret ms'] = t.elapsedMilliseconds;
    final sortie = lire(a.context, s, s.chapitres.first);
    await attendre(600);
    final l = etat<LecteurState>()!, id = s.chapitres.first.id;
    t.reset();
    final images = <FrameTiming>[];
    void noter(List<FrameTiming> x) => images.addAll(x);
    SchedulerBinding.instance.addTimingsCallback(noter);
    Future<void> finie(int page, int secondes) async {
      for (var i = 0; i < secondes * 20 && !(m.page(id, page)?.finie ?? false); i++) {
        await attendre(50);
      }
      j['page $page prete ms'] = m.page(id, page)?.finie ?? false ? t.elapsedMilliseconds : 'jamais : ${m.erreur ?? m.page(id, page)?.etat}';
    }

    await finie(l.seance.page + 1, 30);
    await finie(l.seance.fin + 1, 30);
    await photo('T-2-page-1');
    final b = etat<VueBandeState>();
    images.clear();
    if (b != null) {
      await b.defile.animateTo(b.defile.position.pixels + 12000, duration: const Duration(seconds: 8), curve: Curves.linear);
    } else {
      for (var i = 0; i < 12; i++) {
        l.vue!.pas(1);
        await attendre(600);
      }
    }
    j['fluidite pendant la traduction'] = fluidite(images);
    SchedulerBinding.instance.removeTimingsCallback(noter);
    final p = l.seance.page + 1;
    t.reset();
    await finie(p, 20);
    await finie(l.seance.fin + 1, 30);
    await photo('T-3-plus-loin');
    await attendre(4000);
    j['faites'] = m.faites(id);
    l.basculer();
    await photo('T-4-original');
    l.fermer();
    await sortie;
    a.retour();
    a.aller(Onglet.reglages);
    await attendre(1500);
    etat<ReglagesState>()!.choisir(Rubrique.traduction);
    await attendre(600);
    await photo('T-5-reglages');
    j['memoire Mo'] = ProcessInfo.currentRss >> 20;
    return j;
  }

  bool traduiteSerie(Serie s) => traduite(a.depot, s);

  /// Ouvre une série et lit son premier chapitre comme le ferait quelqu'un de pressé.
  Future<Map<String, Object>> lecture(String nom) async {
    final j = <String, Object>{}, s = a.depot.serie('local', nom)!, t = Stopwatch()..start(), code = nom.replaceAll(' ', '-');
    final sortie = lire(a.context, s, s.chapitres.first);
    Future<LecteurState> pret() async {
      for (var i = 0; i < 2000; i++) {
        await attendre(5);
        final l = etat<LecteurState>();
        if (l?.ouvert != null && l!.vue != null && l.images[(l.seance.ouvert!.rang, l.seance.page)] != null) return l;
      }
      throw 'la page n’arrive pas';
    }

    final l = await pret();
    j['premiere page ms'] = t.elapsedMilliseconds;
    j['mode'] = l.mode.name;
    await photo('$code-1-barres');
    l.bouge();
    final images = <FrameTiming>[];
    void noter(List<FrameTiming> x) => images.addAll(x);
    SchedulerBinding.instance.addTimingsCallback(noter);
    final b = etat<VueBandeState>();
    if (b != null) {
      var vides = 0, tours = 0;
      void voir() {
        tours++;
        final p = b.defile.position.pixels;
        for (var i = 0; i < b.bouts.length; i++) {
          final x = b.bouts[i];
          if (x.page < x.c.total && b.debuts[i + 1] > p && b.debuts[i] < p + b.ecran && l.images[(x.c.rang, x.page)] == null) {
            vides++;
            break;
          }
        }
      }

      b.defile.addListener(voir);
      await b.defile.animateTo(b.defile.position.pixels + 24000, duration: const Duration(seconds: 8), curve: Curves.linear);
      b.defile.removeListener(voir);
      await attendre(700);
      j['defilement'] = {...fluidite(images), 'avec page manquante': '$vides sur $tours'};
      await photo('$code-2-lecture');
      final avant = (l.seance.ouvert!.rang, l.seance.page), ou = b.defile.position.pixels;
      l.vue!.zoomer(1.4);
      await photo('$code-3-large');
      j['place gardee en elargissant'] = avant == (l.seance.ouvert!.rang, l.seance.page) ? 'oui' : 'non : $avant ${(l.seance.ouvert!.rang, l.seance.page)}';
      l.vue!.zoomer(1 / 1.4);
      await attendre(400);
      j['retour a la meme place px'] = (b.defile.position.pixels - ou).abs();
      l.vue!.bord(1);
      await attendre(1200);
      j['chapitre fini'] = l.seance.depart(l.seance.ouvert!.rang) == 0;
      await photo('$code-4-fin');
    } else {
      var vides = 0;
      for (var i = 0; i < 20; i++) {
        l.vue!.pas(1);
        await attendre(230);
        if (l.images[(l.seance.ouvert!.rang, l.seance.page)] == null) vides++;
        await attendre(170);
      }
      j['20 pages tournees'] = {...fluidite(images), 'pas pretes': vides, 'page': l.seance.page + 1};
      await photo('$code-2-lecture');
      l.vue!.zoomer(2.2);
      await photo('$code-3-zoom');
      final p = etat<VuePagesState>()!;
      j['nette apres zoom'] = l.images[(l.seance.ouvert!.rang, l.seance.page)]!.image.width;
      l.vue!.allerA(3);
      j['zoom remis'] = p.z == 1;
      await a.depot.regler('lecteur.disposition', 'une');
      await pret();
      await photo('$code-4-une-page');
      await a.depot.regler('lecteur.rogner', true);
      await attendre(1500);
      await photo('$code-5-rognee');
      await a.depot.regler('lecteur.couper', true);
      await pret();
      await a.depot.regler('lecteur.rogner', false);
      await a.depot.regler('lecteur.couper', false);
      await a.depot.regler('lecteur.disposition', 'auto');
    }
    SchedulerBinding.instance.removeTimingsCallback(noter);
    l.toucher(const Offset(400, 400));
    await a.depot.regler('lecteur.chaud', .7);
    final r = l.reglages();
    await photo('$code-6-reglages');
    Navigator.of(l.context, rootNavigator: true).pop();
    await r;
    await a.depot.regler('lecteur.chaud', 0.0);
    final ou = (l.seance.ouvert!.rang, l.seance.page + 1);
    l.ecran();
    await photo('$code-7-plein-ecran');
    l.ecran();
    await attendre(300);
    j['memoire Mo'] = ProcessInfo.currentRss >> 20;
    l.fermer();
    await sortie;
    final g = a.depot.serie('local', nom)!.chapitres[ou.$1].lecture;
    j['avancee gardee'] = g?.page == ou.$2 ? 'oui' : 'non : ${g?.page} au lieu de ${ou.$2}';
    return j;
  }
}
