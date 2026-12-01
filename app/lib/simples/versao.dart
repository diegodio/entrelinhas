/// Versão do app (0.0.N). No GitHub Pages, N é o número da publicação: o workflow passa
/// --dart-define=VERSAO_APP=0.0.`run_number`. Fora dele (local, testes), "0.0.0-dev".
const versaoApp = String.fromEnvironment('VERSAO_APP', defaultValue: '0.0.0-dev');
