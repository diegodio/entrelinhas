// Ficha de Orientação de Leitura (Rubrica Entrelinhas v1.0) no modo simples.
//
// O arquivo vem pronto de assets/fichas/<isbn>.json: os níveis dos eixos foram atribuídos
// pela análise e a faixa foi CALCULADA pelo código de agregação do backend
// (backend/app/core/agregacao.py), nunca escolhida à mão.

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../l10n/textos.dart';
import '../nucleo/tema/tema.dart';
import 'componentes.dart';

class EixoFicha {
  const EixoFicha({
    required this.id,
    required this.nome,
    required this.nivel,
    required this.rotuloNivel,
    required this.justificativa,
  });
  final String id;
  final String nome;
  final int nivel;
  final String rotuloNivel;
  final String justificativa;
}

class FichaSimples {
  const FichaSimples({
    required this.faixa,
    required this.recomendacaoTexto,
    required this.eixoDeterminante,
    required this.eixos,
    required this.alertas,
    required this.nivelLeitura,
    required this.rotuloLeitura,
    required this.repertorio,
    required this.valorFormativo,
    required this.marcadoresFormativos,
    required this.justificativaFormativa,
    required this.fonteTexto,
    required this.confianca,
    required this.versaoRubrica,
  });

  factory FichaSimples.fromJson(Map<String, dynamic> j) {
    final perfil = j['perfil_leitura'] as Map<String, dynamic>;
    final valor = j['valor_formativo'] as Map<String, dynamic>;
    return FichaSimples(
      faixa: j['faixa'] as String,
      recomendacaoTexto: j['recomendacao_texto'] as String,
      eixoDeterminante: j['eixo_determinante'] as String? ?? '',
      eixos: [
        for (final e in (j['eixos'] as List).cast<Map<String, dynamic>>())
          EixoFicha(
            id: e['id'] as String,
            nome: e['nome'] as String,
            nivel: e['nivel'] as int,
            rotuloNivel: e['rotulo_nivel'] as String,
            justificativa: e['justificativa'] as String? ?? '',
          ),
      ],
      alertas: [
        for (final a in (j['alertas'] as List).cast<Map<String, dynamic>>()) a['rotulo'] as String,
      ],
      nivelLeitura: perfil['nivel'] as int,
      rotuloLeitura: perfil['rotulo'] as String,
      repertorio: (perfil['exigencia_repertorio'] as List? ?? const []).cast<String>(),
      valorFormativo: valor['nivel'] as String,
      marcadoresFormativos: (valor['marcadores'] as List? ?? const []).cast<String>(),
      justificativaFormativa: valor['justificativa'] as String? ?? '',
      fonteTexto: j['fonte_texto'] as String? ?? '',
      confianca: (j['confianca'] as num).toDouble(),
      versaoRubrica: j['rubrica_versao'] as String? ?? '1.0',
    );
  }

  static Future<FichaSimples> carregar(String caminho) async => FichaSimples.fromJson(
    jsonDecode(await rootBundle.loadString(caminho)) as Map<String, dynamic>,
  );

  final String faixa;
  final String recomendacaoTexto;
  final String eixoDeterminante;
  final List<EixoFicha> eixos;
  final List<String> alertas;
  final int nivelLeitura;
  final String rotuloLeitura;
  final List<String> repertorio;
  final String valorFormativo;
  final List<String> marcadoresFormativos;
  final String justificativaFormativa;
  final String fonteTexto;
  final double confianca;
  final String versaoRubrica;
}

/// Seção da página do livro: selo, recomendação, eixos, alertas, perfil e procedência.
class SecaoOrientacao extends StatelessWidget {
  const SecaoOrientacao({super.key, required this.ficha});
  final FichaSimples ficha;

  @override
  Widget build(BuildContext context) {
    final t = Textos.of(context);
    final c = context.cores;
    final e = context.estilos;
    final corFaixa = c.corDaFaixa(ficha.faixa);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TituloSecao(t.simplesOrientacao),
        // Selo e recomendação.
        Container(
          padding: const EdgeInsets.all(Espaco.m),
          decoration: BoxDecoration(
            color: c.superficie,
            border: Border.all(color: c.pauta),
            borderRadius: BorderRadius.circular(Raio.cartao),
          ),
          child: Row(
            children: [
              Semantics(
                label: t.simplesSeloFaixa(ficha.faixa),
                excludeSemantics: true,
                child: Container(
                  width: 64,
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: corFaixa, shape: BoxShape.circle),
                  child: Text(ficha.faixa, style: e.tituloSecao.copyWith(color: c.sobreFaixa)),
                ),
              ),
              const SizedBox(width: Espaco.m),
              Expanded(child: Text(ficha.recomendacaoTexto, style: e.destaque)),
            ],
          ),
        ),
        const SizedBox(height: Espaco.m),
        Text(t.simplesConteudoSensivel, style: e.rotuloMaiusculo),
        const SizedBox(height: Espaco.xs),
        for (final eixo in ficha.eixos)
          _LinhaEixo(eixo: eixo, determinante: eixo.id == ficha.eixoDeterminante),
        if (ficha.alertas.isNotEmpty) ...[
          const SizedBox(height: Espaco.m),
          Text(t.simplesAlertas, style: e.rotuloMaiusculo),
          const SizedBox(height: Espaco.xs),
          Wrap(
            spacing: Espaco.xs,
            runSpacing: Espaco.xs,
            children: [
              for (final a in ficha.alertas)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Espaco.s, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.superficieSuave,
                    borderRadius: BorderRadius.circular(Raio.pilula),
                  ),
                  child: Text(a, style: e.apoio.copyWith(color: c.tinta)),
                ),
            ],
          ),
        ],
        const SizedBox(height: Espaco.m),
        Text(t.simplesPerfilLeitura, style: e.rotuloMaiusculo),
        const SizedBox(height: Espaco.xxs),
        Text('${ficha.rotuloLeitura} (${ficha.nivelLeitura}/5)', style: e.destaque),
        if (ficha.repertorio.isNotEmpty)
          Text(t.simplesRepertorio(ficha.repertorio.join('; ')), style: e.apoio),
        const SizedBox(height: Espaco.m),
        Text(t.simplesValorFormativo, style: e.rotuloMaiusculo),
        const SizedBox(height: Espaco.xxs),
        Text([ficha.valorFormativo, ...ficha.marcadoresFormativos].join(' · '), style: e.destaque),
        if (ficha.justificativaFormativa.isNotEmpty)
          Text(ficha.justificativaFormativa, style: e.apoio),
        const SizedBox(height: Espaco.m),
        Text(
          t.simplesProcedencia(
            ficha.fonteTexto,
            (ficha.confianca * 100).round().toString(),
            ficha.versaoRubrica,
          ),
          style: e.legenda.copyWith(color: c.tintaFraca),
        ),
        const SizedBox(height: Espaco.xxs),
        Text(t.avisoIndependencia, style: e.legenda.copyWith(color: c.tintaFraca)),
      ],
    );
  }
}

class _LinhaEixo extends StatelessWidget {
  const _LinhaEixo({required this.eixo, required this.determinante});
  final EixoFicha eixo;
  final bool determinante;

  @override
  Widget build(BuildContext context) {
    final c = context.cores;
    final e = context.estilos;
    return Semantics(
      label: '${eixo.nome}: ${eixo.rotuloNivel}, nível ${eixo.nivel} de 4',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Espaco.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(eixo.nome, style: determinante ? e.destaque : e.corpo)),
                Text(eixo.rotuloNivel, style: e.apoio),
              ],
            ),
            const SizedBox(height: Espaco.xxs),
            Row(
              children: [
                for (var i = 1; i <= 4; i++) ...[
                  Expanded(
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: i <= eixo.nivel ? c.tinta : c.pauta,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  if (i < 4) const SizedBox(width: 3),
                ],
              ],
            ),
            if (eixo.nivel > 0 && eixo.justificativa.isNotEmpty) ...[
              const SizedBox(height: Espaco.xxs),
              Text(eixo.justificativa, style: e.apoio),
            ],
          ],
        ),
      ),
    );
  }
}
