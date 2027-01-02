import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yomibulle/coeur/couvertures.dart';
import 'package:yomibulle/coeur/depot.dart';
import 'package:yomibulle/ecrans/commun.dart';
import 'package:yomibulle/ecrans/couleur.dart';

double contraste(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  test('sans choix, ou avec un choix abîmé : le rose de départ', () {
    expect(couleurTheme('rose'), rose);
    expect(couleurTheme('n’importe quoi'), rose);
    expect(couleurTheme('#12'), rose);
  });
  test('une couleur de la palette, et une couleur à soi qui se relit pareil', () {
    expect(couleurTheme('bleu'), palette['bleu']!.$2);
    expect(couleurTheme(enTexte(const Color(0xFF2F7FF0))), const Color(0xFF2F7FF0));
  });
  test('toujours lisible : texte blanc dessus, et sur fond noir ou blanc', () {
    final l = [for (final p in palette.values) p.$2, for (final x in [0xFFFFFFFF, 0xFF000000, 0xFFFFFF00, 0xFF0000FF, 0xFF00FF00]) couleurTheme(enTexte(Color(x)))];
    for (final c in l) {
      expect(contraste(c, const Color(0xFFFFFFFF)), greaterThan(2.2), reason: '$c');
      expect(contraste(c, const Color(0xFF000000)), greaterThan(2.2), reason: '$c');
    }
  });

  group('autre couleur', () {
    late Directory d;
    late Depot depot;
    setUp(() {
      d = Directory.systemTemp.createTempSync('yomi');
      depot = Depot(donnees: d.path, drive: null, cbzParDefaut: '${d.path}/cbz');
    });
    tearDown(() {
      try {
        d.deleteSync(recursive: true);
      } on FileSystemException catch (_) {}
    });

    Future<void> ouvrir(WidgetTester t) async {
      t.view.physicalSize = const Size(1000, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(Chez(depot: depot, couvertures: Couvertures(depot.couvertures), child: const CupertinoApp(home: Center(child: ChoixCouleur()))));
      await t.tap(find.bySemanticsLabel('Autre couleur'));
      await t.pumpAndSettle();
    }

    Future<String> valider(WidgetTester t) async {
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      return depot.reglage('couleur', 'rose');
    }

    testWidgets('grille : la case touchée devient la couleur, et une autre case ensuite aussi', (t) async {
      await ouvrir(t);
      final g = t.getRect(find.byKey(const ValueKey('grille')));
      Offset centre(int x, int y) => g.topLeft + Offset((x + .5) * g.width / colonnes, (y + .5) * g.height / lignes);
      await t.tapAt(centre(2, 5));
      await t.pump();
      await t.tapAt(centre(8, 5));
      await t.pumpAndSettle();
      expect(await valider(t), enTexte(lisible(caseGrille(8, 5))));
    });

    testWidgets('spectre : glisser suit le doigt, même sorti du cadre', (t) async {
      await ouvrir(t);
      await t.tap(find.text('Spectre'));
      await t.pumpAndSettle();
      final g = t.getRect(find.byKey(const ValueKey('spectre')));
      await t.dragFrom(g.center, Offset(g.width, 0));
      await t.pumpAndSettle();
      expect(await valider(t), enTexte(lisible(caseSpectre(1, .5))));
    });

    testWidgets('code : accepté sans dièse, ignoré s’il est incomplet', (t) async {
      await ouvrir(t);
      await t.enterText(find.byType(CupertinoTextField), '2f7ff0');
      await t.enterText(find.byType(CupertinoTextField), '2f7f');
      await t.pumpAndSettle();
      expect(await valider(t), '#2F7FF0');
    });

    testWidgets('annuler ne change rien', (t) async {
      await ouvrir(t);
      await t.tapAt(t.getCenter(find.byKey(const ValueKey('grille'))));
      await t.pumpAndSettle();
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(depot.reglage('couleur', 'rose'), 'rose');
    });
  });
}
