// Procura a capa de um ISBN em APIs (Google Books, depois BrasilAPI) para QUALQUER livro,
// inclusive os do catálogo, e guarda no aparelho o endereço encontrado.
//
// Antes, os livros do catálogo só tinham a Open Library, que quase não tem edições
// brasileiras; por isso apareciam sempre com a capa desenhada.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'busca_livros.dart';

/// Devolve o endereço da capa, null se a fonte não tem, ou lança [SemConexao].
typedef BuscadorCapa = Future<String?> Function(String isbn);

class ServicoCapas extends ChangeNotifier {
  ServicoCapas({List<BuscadorCapa>? buscadores, Dio? dio})
    : _buscadores = buscadores ?? _buscadoresPadrao(dio ?? dioPadrao());

  /// Instância usada pelas telas; os testes trocam por uma sem rede.
  static ServicoCapas instancia = ServicoCapas();

  static const _chave = 'simples.capas';

  final List<BuscadorCapa> _buscadores;
  final Map<String, String?> _achadas = {}; // null = nenhuma fonte tem capa
  final Set<String> _pedindo = {};
  bool _carregou = false;

  /// Capa já encontrada para o ISBN (sem ir à internet).
  String? capa(String isbn) => _achadas[isbn];

  /// Começa a procurar a capa, se ainda não procurou. Avisa os ouvintes ao achar.
  void pedir(String isbn) {
    if (_achadas.containsKey(isbn) || _pedindo.contains(isbn) || _buscadores.isEmpty) return;
    _pedindo.add(isbn);
    _procurar(isbn);
  }

  Future<void> _procurar(String isbn) async {
    await _carregar();
    if (_achadas.containsKey(isbn)) {
      _pedindo.remove(isbn);
      notifyListeners();
      return;
    }
    var falhas = 0;
    String? achada;
    for (final b in _buscadores) {
      try {
        achada = await b(isbn);
        if (achada != null) break;
      } catch (_) {
        falhas++;
      }
    }
    _pedindo.remove(isbn);
    // Se todas as fontes falharam (rede, cota), não marca como "sem capa": tenta de novo
    // da próxima vez que o livro aparecer.
    if (achada == null && falhas == _buscadores.length) return;
    _achadas[isbn] = achada;
    notifyListeners();
    if (achada != null) await _salvar();
  }

  Future<void> _carregar() async {
    if (_carregou) return;
    _carregou = true;
    try {
      final texto = (await SharedPreferences.getInstance()).getString(_chave);
      if (texto == null) return;
      final mapa = (jsonDecode(texto) as Map<String, dynamic>).cast<String, String>();
      for (final e in mapa.entries) {
        _achadas.putIfAbsent(e.key, () => e.value);
      }
    } catch (_) {}
  }

  Future<void> _salvar() async {
    try {
      final guardar = {
        for (final e in _achadas.entries)
          if (e.value != null) e.key: e.value,
      };
      await (await SharedPreferences.getInstance()).setString(_chave, jsonEncode(guardar));
    } catch (_) {}
  }
}

List<BuscadorCapa> _buscadoresPadrao(Dio dio) => [
  (isbn) => pedirJson(dio, urlGoogleBooks(isbn), capaDoGoogleBooks),
  (isbn) => pedirJson(dio, urlBrasilApi(isbn), capaDaBrasilApi),
];

/// Melhor imagem do primeiro volume do Google Books, em https e sem o efeito de página
/// virada (`edge=curl`).
String? capaDoGoogleBooks(Map<String, dynamic> j) {
  for (final item in (j['items'] as List? ?? const [])) {
    final info = (item as Map<String, dynamic>)['volumeInfo'] as Map<String, dynamic>?;
    final imagens = info?['imageLinks'] as Map<String, dynamic>?;
    if (imagens == null) continue;
    for (final tamanho in ['thumbnail', 'smallThumbnail']) {
      final url = imagens[tamanho];
      if (url is String && url.isNotEmpty) {
        return url.replaceFirst(RegExp(r'^http://'), 'https://').replaceAll('&edge=curl', '');
      }
    }
  }
  return null;
}

String? capaDaBrasilApi(Map<String, dynamic> j) {
  final url = j['cover_url'];
  if (url is! String || url.trim().isEmpty) return null;
  return url.trim().replaceFirst(RegExp(r'^http://'), 'https://');
}
