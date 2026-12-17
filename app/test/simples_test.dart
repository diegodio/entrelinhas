import 'dart:convert';
import 'dart:math';

import 'package:entrelinhas/simples/app_simples.dart';
import 'package:entrelinhas/simples/busca_livros.dart';
import 'package:entrelinhas/simples/catalogo.dart';
import 'package:entrelinhas/simples/componentes.dart';
import 'package:entrelinhas/simples/ean13.dart';
import 'package:entrelinhas/simples/ficha_simples.dart';
import 'package:entrelinhas/simples/historico.dart';
import 'package:entrelinhas/simples/servico_capas.dart';
import 'package:entrelinhas/simples/tela_livro_simples.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final catalogo = Catalogo(const [
  Livro(
    isbn: '9780306406157',
    titulo: 'O Livro de Teste',
    autor: 'Autora Fictícia',
    editora: 'Editora Exemplo',
  ),
  Livro(isbn: '9788543111537', titulo: 'Murdoku', autor: 'Manuel Garand'),
]);

/// Abre o app com um "leitor" que devolve os códigos da fila, um por vez.
Future<Historico> abrirApp(
  WidgetTester tester,
  List<String?> leituras, {
  List<FonteExterna> fontes = const [],
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final hoje = DateTime.now();
  final historico = Historico(relogio: () => DateTime(hoje.year, hoje.month, hoje.day, 10, 30));
  await tester.pumpWidget(
    AppSimples(
      catalogo: catalogo,
      historico: historico,
      abrirLeitor: (_) async => leituras.isEmpty ? null : leituras.removeAt(0),
      fontesExternas: fontes,
    ),
  );
  await tester.pumpAndSettle();
  return historico;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ServicoCapas.instancia = ServicoCapas(buscadores: const []);
  });

  test('o banco de livros: 100+, ISBNs válidos, sem capas armazenadas e o Murdoku', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = Catalogo.deJson(await rootBundle.loadString('assets/livros.json'));
    expect(c.livros.length, greaterThanOrEqualTo(100));
    expect(c.livros.map((l) => l.isbn).toSet().length, c.livros.length);
    for (final l in c.livros) {
      expect(digitoVerificadorOk(l.isbn), isTrue, reason: l.isbn);
      expect(l.isbn, startsWith('978'));
      expect(l.titulo, isNotEmpty);
      expect(l.autor, isNotEmpty, reason: l.isbn);
      expect(l.sinopse, isNotEmpty, reason: l.isbn);
      // Capas não são armazenadas: vêm na hora das APIs, com crédito da fonte.
      expect(l.capaUrl, isNull, reason: l.isbn);
    }
    expect(c.buscar('978-85-431-1153-7')?.titulo, startsWith('Murdoku'));
    expect(c.buscar('9788543111537')?.editora, 'Sextante');
    expect(c.buscar('9788543111537')?.posicaoRanking, 20);
    // Ranking: posições em ordem, sem ISBN repetido.
    final ranking = c.livros.where((l) => l.posicaoRanking != null).toList();
    expect(ranking.length, greaterThanOrEqualTo(30));
    final posicoes = [for (final l in ranking) l.posicaoRanking!];
    expect(posicoes, [...posicoes]..sort());
    expect(c.livros.where((l) => l.capaUrl != null), isEmpty);
  });

  test('busca por título, autor e ISBN, sem acento', () {
    expect(catalogo.filtrar('').length, 2);
    expect(catalogo.filtrar('livro de teste').single.isbn, '9780306406157');
    expect(catalogo.filtrar('autora ficticia').single.isbn, '9780306406157');
    expect(catalogo.filtrar('GARAND').single.titulo, 'Murdoku');
    expect(catalogo.filtrar('978-85-431').single.titulo, 'Murdoku');
    expect(catalogo.filtrar('xyz'), isEmpty);
  });

  test('histórico: mais recente primeiro, sem repetir, salvo no aparelho', () async {
    var agora = DateTime(2026, 11, 26, 9);
    final h = Historico(relogio: () => agora);
    await h.registrar('1');
    agora = agora.add(const Duration(minutes: 5));
    await h.registrar('2');
    await h.registrar('1');
    expect(h.itens.map((i) => i.isbn), ['1', '2']);
    final outro = Historico();
    await outro.carregar();
    expect(outro.itens.map((i) => i.isbn), ['1', '2']);
    await outro.limpar();
    expect(outro.itens, isEmpty);
  });

  test('capas: texto branco com contraste de 4,5:1 e cor estável por ISBN', () {
    double lum(Color c) {
      double canal(double v) => v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
      final r = canal(c.r), g = canal(c.g), b = canal(c.b);
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    for (final tom in tonsCapa) {
      expect(1.05 / (lum(tom) + 0.05), greaterThanOrEqualTo(4.5), reason: '$tom');
    }
    expect(corDaCapa('9788543111537'), corDaCapa('9788543111537'));
  });

  group('busca externa', () {
    test('ordem: catálogo, depois as fontes na sequência', () async {
      final chamadas = <String>[];
      final b = BuscaLivros(
        catalogo,
        fontes: [
          (i) async {
            chamadas.add('brasil');
            return null;
          },
          (i) async {
            chamadas.add('google');
            return Livro(isbn: i, titulo: 'G', fonte: FonteLivro.googleBooks);
          },
        ],
      );
      expect(await b.buscar('9780306406157'), isA<Encontrado>());
      expect(chamadas, isEmpty); // estava no catálogo
      final r = await b.buscar('9788535902778');
      expect((r as Encontrado).livro.titulo, 'G');
      expect(chamadas, ['brasil', 'google']);
      expect(b.conhecido('9788535902778')?.titulo, 'G');
    });

    test('não encontrado x falha de todas as fontes', () async {
      final nada = BuscaLivros(catalogo, fontes: [(_) async => null, (_) async => null]);
      expect(await nada.buscar('9788535902778'), isA<NaoEncontrado>());
      final fora = BuscaLivros(
        catalogo,
        fontes: [(_) async => throw const SemConexao(), (_) async => throw const SemConexao()],
      );
      expect(await fora.buscar('9788535902778'), isA<FalhaConsulta>());
      final meio = BuscaLivros(
        catalogo,
        fontes: [(_) async => throw const SemConexao(), (_) async => null],
      );
      expect(await meio.buscar('9788535902778'), isA<NaoEncontrado>());
    });

    test('o que vem da internet fica guardado no aparelho', () async {
      final b = BuscaLivros(
        catalogo,
        fontes: [(i) async => Livro(isbn: i, titulo: 'Guardado', fonte: FonteLivro.brasilApi)],
      );
      await b.buscar('9788535902778');
      final depois = BuscaLivros(catalogo, fontes: const []);
      await depois.carregar();
      expect(depois.conhecido('9788535902778')?.titulo, 'Guardado');
      expect(depois.conhecido('9788535902778')?.fonte, FonteLivro.brasilApi);
    });

    test('converte a resposta da BrasilAPI', () {
      final l = livroDaBrasilApi({
        'isbn': '9788543111537',
        'title': 'Murdoku',
        'subtitle': '80 mistérios para resolver usando a lógica',
        'authors': ['Manuel Garand'],
        'publisher': 'Sextante',
        'synopsis': 'Quebra-cabeças.',
        'year': 2024,
        'cover_url': 'http://exemplo.org/capa.jpg',
      }, '9788543111537')!;
      expect(l.titulo, 'Murdoku: 80 mistérios para resolver usando a lógica');
      expect(l.autor, 'Manuel Garand');
      expect(l.editora, 'Sextante');
      expect(l.ano, '2024');
      expect(l.capaUrl, 'https://exemplo.org/capa.jpg');
      expect(l.fonte, FonteLivro.brasilApi);
      expect(livroDaBrasilApi({'title': ''}, '1'), isNull);
    });

    test('converte a resposta do Google Books', () {
      final l = livroDoGoogleBooks({
        'totalItems': 1,
        'items': [
          {
            'volumeInfo': {
              'title': 'O Pequeno Príncipe',
              'authors': ['Antoine de Saint-Exupéry', 'Tradução X'],
              'publisher': 'HarperCollins',
              'publishedDate': '2018-03-01',
              'description': 'Clássico.',
              'imageLinks': {'thumbnail': 'http://books.google.com/x.jpg'},
            },
          },
        ],
      }, '9788595081512')!;
      expect(l.titulo, 'O Pequeno Príncipe');
      expect(l.autor, 'Antoine de Saint-Exupéry, Tradução X');
      expect(l.ano, '2018');
      expect(l.capaUrl, 'https://books.google.com/x.jpg');
      expect(l.fonte, FonteLivro.googleBooks);
      expect(livroDoGoogleBooks({'totalItems': 0}, '1'), isNull);
    });
  });

  test('capas: catálogo/API primeiro, depois Open Library pelo ISBN', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const comCapa = Livro(isbn: '9788543111537', titulo: 'M', capaUrl: 'assets/capas/x.jpg');
    expect(fontesDeCapa(comCapa), [
      'assets/capas/x.jpg',
      'https://covers.openlibrary.org/b/isbn/9788543111537-M.jpg?default=false',
    ]);
    const semCapa = Livro(isbn: '9780306406157', titulo: 'T');
    expect(fontesDeCapa(semCapa, grande: true), [
      'https://covers.openlibrary.org/b/isbn/9780306406157-L.jpg?default=false',
    ]);
    // Sem capa no banco, a primeira fonte é a Open Library pelo ISBN.
    final c = Catalogo.deJson(await rootBundle.loadString('assets/livros.json'));
    expect(fontesDeCapa(c.buscar('9788543111537')!).first, contains('openlibrary.org'));
  });

  test('crédito da capa: fonte pelo endereço e link para a página do livro', () {
    expect(
      fonteDaCapa('https://books.google.com/books/content?id=X&img=1'),
      FonteCapa.googleBooks,
    );
    expect(
      fonteDaCapa('https://covers.openlibrary.org/b/isbn/1-M.jpg?default=false'),
      FonteCapa.openLibrary,
    );
    expect(fonteDaCapa('https://exemplo.org/capa.jpg'), FonteCapa.outra);
    expect(
      linkDaFonte(FonteCapa.googleBooks, '9788543111537'),
      'https://books.google.com/books?vid=ISBN9788543111537',
    );
    expect(
      linkDaFonte(FonteCapa.openLibrary, '9788543111537'),
      'https://openlibrary.org/isbn/9788543111537',
    );
    expect(linkDaFonte(FonteCapa.outra, '9788543111537'), isNull);
  });

  group('capas', () {
    test('procura nas fontes em ordem e guarda no aparelho', () async {
      final chamadas = <String>[];
      final s = ServicoCapas(
        buscadores: [
          (i) async {
            chamadas.add('google');
            return null;
          },
          (i) async {
            chamadas.add('brasil');
            return 'https://capa/$i.jpg';
          },
        ],
      );
      var avisos = 0;
      s.addListener(() => avisos++);
      s.pedir('9780306406157');
      s.pedir('9780306406157'); // não repete a busca em andamento
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(s.capa('9780306406157'), 'https://capa/9780306406157.jpg');
      expect(chamadas, ['google', 'brasil']);
      expect(avisos, 1);
      final depois = ServicoCapas(buscadores: [(_) async => throw StateError('não devia')]);
      depois.pedir('9780306406157');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(depois.capa('9780306406157'), 'https://capa/9780306406157.jpg');
    });

    test('falha de todas as fontes não vira "sem capa": tenta de novo depois', () async {
      var falhar = true;
      final s = ServicoCapas(
        buscadores: [
          (i) async {
            if (falhar) throw const SemConexao();
            return 'https://capa.jpg';
          },
        ],
      );
      s.pedir('1');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(s.capa('1'), isNull);
      falhar = false;
      s.pedir('1');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(s.capa('1'), 'https://capa.jpg');
    });

    test('lê a capa das respostas do Google Books e da BrasilAPI', () {
      expect(
        capaDoGoogleBooks({
          'items': [
            {
              'volumeInfo': {'title': 'Sem imagem'},
            },
            {
              'volumeInfo': {
                'imageLinks': {
                  'smallThumbnail': 'http://books.google.com/p.jpg',
                  'thumbnail': 'http://books.google.com/books/content?id=X&zoom=1&edge=curl',
                },
              },
            },
          ],
        }),
        'https://books.google.com/books/content?id=X&zoom=1',
      );
      expect(capaDoGoogleBooks({'totalItems': 0}), isNull);
      expect(capaDaBrasilApi({'cover_url': 'http://x/c.jpg'}), 'https://x/c.jpg');
      expect(capaDaBrasilApi({'cover_url': null}), isNull);
    });

    test('ordem das fontes: catálogo, encontrada, Open Library', () {
      const l = Livro(isbn: '9780306406157', titulo: 'T');
      expect(fontesDeCapa(l, encontrada: 'https://g.jpg'), [
        'https://g.jpg',
        'https://covers.openlibrary.org/b/isbn/9780306406157-M.jpg?default=false',
      ]);
    });

    test('chave do Google Books vai na URL quando existe', () {
      expect(
        urlGoogleBooks('1', chave: ''),
        'https://www.googleapis.com/books/v1/volumes?q=isbn:1',
      );
      expect(urlGoogleBooks('1', chave: 'abc'), endsWith('q=isbn:1&key=abc'));
    });

    testWidgets('livro do catálogo sem capa pede a capa ao serviço', (tester) async {
      final servico = ServicoCapas(buscadores: [(i) async => 'https://capa-achada/$i.jpg']);
      ServicoCapas.instancia = servico;
      await abrirApp(tester, []);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(servico.capa('9780306406157'), 'https://capa-achada/9780306406157.jpg');
    });
  });

  test('datas legíveis', () {
    final agora = DateTime(2026, 11, 26, 18);
    expect(quandoLegivel(DateTime(2026, 11, 26, 9, 5), agora), 'Hoje, 09:05');
    expect(quandoLegivel(DateTime(2026, 11, 25, 22, 40), agora), 'Ontem, 22:40');
    expect(quandoLegivel(DateTime(2026, 10, 3, 8), agora), '03/10/2026');
  });

  testWidgets('início mostra busca, atalho e livros; a busca filtra', (tester) async {
    await abrirApp(tester, []);
    expect(find.text('Escanear um livro'), findsOneWidget);
    expect(find.text('O Livro de Teste'), findsWidgets);
    expect(find.text('Murdoku'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'garand');
    await tester.pump();
    expect(find.text('O Livro de Teste'), findsNothing);
    expect(find.text('Murdoku'), findsWidgets);
    expect(find.text('1 resultado'), findsOneWidget);
  });

  testWidgets('mostra a versão no fim do Início', (tester) async {
    await abrirApp(tester, []);
    await tester.scrollUntilVisible(
      find.textContaining('versão'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Entrelinhas · versão 0.0.0-dev'), findsOneWidget);
  });

  testWidgets('escanear abre a página do livro e entra no histórico', (tester) async {
    final historico = await abrirApp(tester, ['9780306406157']);
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('Livro cadastrado'), findsOneWidget);
    expect(find.text('O Livro de Teste'), findsWidgets);
    expect(find.text('Editora Exemplo'), findsOneWidget);
    expect(historico.itens.single.isbn, '9780306406157');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Vistos recentemente'), findsOneWidget);
    await tester.tap(find.text('Histórico'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hoje, 10:30'), findsOneWidget);
  });

  testWidgets('página mostra ranking, categoria e sinopse do catálogo', (tester) async {
    const l = Livro(
      isbn: '9780306406157',
      titulo: 'Livro do Ranking',
      categoria: 'Ficção',
      posicaoRanking: 3,
      vendidosRanking: 16939,
      sinopse: 'Uma sinopse.',
    );
    final historico = Historico();
    await tester.pumpWidget(
      AppSimples(
        catalogo: Catalogo(const [l]),
        historico: historico,
        abrirLeitor: (_) async => '9780306406157',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('3º'), findsOneWidget);
    expect(find.text('Entre os mais vendidos do mês'), findsOneWidget);
    expect(find.textContaining('16.939 exemplares'), findsOneWidget);
    expect(find.text('Ficção'), findsOneWidget);
    expect(find.text('Uma sinopse.'), findsOneWidget);
  });

  test('ficha de A cabeça do santo: faixa calculada, eixos e sem termo proibido', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final c = Catalogo.deJson(await rootBundle.loadString('assets/livros.json'));
    final livro = c.buscar('9788535923698')!;
    expect(livro.fichaUrl, 'assets/fichas/9788535923698.json');
    final bruto = await rootBundle.loadString(livro.fichaUrl!);
    expect(bruto.toLowerCase(), isNot(contains('classificação indicativa')));
    final f = FichaSimples.fromJson(jsonDecode(bruto) as Map<String, dynamic>);
    expect(f.eixos.map((e) => e.id), ['A1', 'A2', 'A3', 'A4', 'A5', 'A6']);
    // Faixa recalculada aqui pela regra da seção 5 (máximo por eixo + agravante).
    const tabela = {
      'A1': ['Livre', '10+', '12+', '14+', '16+'],
      'A2': ['Livre', '10+', '12+', '16+', '18+'],
      'A3': ['Livre', '10+', '12+', '14+', '16+'],
      'A4': ['Livre', '10+', '12+', '14+', '16+'],
      'A5': ['Livre', '12+', '14+', '16+', '18+'],
      'A6': ['Livre', '10+', '14+', '16+', '18+'],
    };
    const degraus = ['Livre', '10+', '12+', '14+', '16+', '18+'];
    final faixas = [for (final e in f.eixos) degraus.indexOf(tabela[e.id]![e.nivel])];
    var base = faixas.reduce(max);
    if (faixas.where((i) => i >= 4).length >= 2) base = min(base + 1, 5);
    expect(f.faixa, degraus[base]);
    expect(f.confianca, lessThan(1));
  });

  testWidgets('página mostra a Orientação de Leitura quando o livro tem ficha', (tester) async {
    // Leitura de assets é E/S real: fora do relógio simulado do teste.
    final c = (await tester.runAsync(
      () async => Catalogo.deJson(await rootBundle.loadString('assets/livros.json')),
    ))!;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppSimples(catalogo: c, historico: Historico(), abrirLeitor: (_) async => '9788535923698'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Orientação de Leitura'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('14+'), findsWidgets);
    expect(find.textContaining('mediação de adulto'), findsOneWidget);
  });

  test('formata milhar', () {
    expect(formatarMilhar(16939), '16.939');
    expect(formatarMilhar(1805), '1.805');
    expect(formatarMilhar(512), '512');
    expect(formatarMilhar(1234567), '1.234.567');
  });

  testWidgets('ISBN que ninguém conhece e "escanear outro"', (tester) async {
    await abrirApp(tester, ['9788535902778', '9788543111537'], fontes: [(_) async => null]);
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('Livro não encontrado'), findsWidgets);
    expect(find.textContaining('9788535902778'), findsWidgets);
    await tester.tap(find.text('Escanear outro livro'));
    await tester.pumpAndSettle();
    expect(find.text('Murdoku'), findsWidgets);
    expect(find.text('Livro cadastrado'), findsOneWidget);
  });

  testWidgets('ISBN fora do catálogo vem da API, com sinopse, e fica no histórico', (tester) async {
    const externo = Livro(
      isbn: '9788535902778',
      titulo: 'Livro da Internet',
      autor: 'Pessoa Autora',
      editora: 'Editora X',
      ano: '2004',
      sinopse: 'Uma história qualquer.',
      fonte: FonteLivro.brasilApi,
    );
    await abrirApp(tester, ['9788535902778'], fontes: [(_) async => externo]);
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('Encontrado na BrasilAPI'), findsOneWidget);
    expect(find.text('Uma história qualquer.'), findsOneWidget);
    expect(find.text('2004'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Histórico'));
    await tester.pumpAndSettle();
    expect(find.text('Livro da Internet'), findsWidgets);
  });

  testWidgets('sem conexão: avisa e deixa tentar de novo', (tester) async {
    var falhar = true;
    await abrirApp(
      tester,
      ['9788535902778'],
      fontes: [
        (isbn) async {
          if (falhar) throw const SemConexao();
          return Livro(isbn: isbn, titulo: 'Achado na segunda', fonte: FonteLivro.googleBooks);
        },
      ],
    );
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('Sem conexão'), findsOneWidget);
    falhar = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(find.text('Encontrado no Google Books'), findsOneWidget);
    expect(find.text('Achado na segunda'), findsWidgets);
  });

  testWidgets('fechar o leitor sem ler não muda nada', (tester) async {
    final historico = await abrirApp(tester, [null]);
    await tester.tap(find.byTooltip('Escanear'));
    await tester.pumpAndSettle();
    expect(find.text('Escanear um livro'), findsOneWidget);
    expect(historico.itens, isEmpty);
  });
}
