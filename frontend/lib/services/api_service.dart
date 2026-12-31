import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show XFile;
import '../models/movimentacao.dart';
import '../models/unidade.dart';
import '../models/ciclo.dart';

import '../models/aposta.dart';
import '../models/casa.dart';
import '../models/bloco_ocr.dart';
import 'auth_service.dart';

/// Ponto único de configuração da URL do backend.
///
/// - Web (testando local com `flutter run -d chrome`): 'http://localhost:8000'
///   funciona direto, já que o navegador roda na mesma máquina que o backend.
/// - Emulador Android: use 10.0.2.2 — é o IP especial que o emulador usa
///   pra enxergar o "localhost" da sua máquina.
/// - Celular físico na mesma rede Wi-Fi: troque pelo IP da sua máquina,
///   ex: 'http://192.168.0.10:8000'.
/// - Produção: o backend roda na VM da Oracle (sempre ligado, sem o "cold
///   start" do plano grátis do Render, que fazia o app levar ~1 min pra
///   abrir depois de um tempo parado). nip.io é só um nome que aponta pro
///   IP da VM, pra ela poder ter certificado HTTPS (o navegador exige).
class ApiConfig {
  static const String baseUrl = 'https://146-235-43-48.nip.io';
}

/// Um único cliente HTTP pro app inteiro. Chamar `http.get(...)` direto
/// cria (e fecha) um cliente novo a cada requisição — no celular isso
/// significa abrir uma conexão HTTPS nova toda vez. Reaproveitando o
/// mesmo cliente, as conexões ficam abertas e são reusadas (keep-alive).
final http.Client clienteHttp = http.Client();

class ApiException implements Exception {
  final String mensagem;
  ApiException(this.mensagem);
  @override
  String toString() => mensagem;
}

class ApiService {
  final String baseUrl;
  ApiService({String? baseUrl}) : baseUrl = baseUrl ?? ApiConfig.baseUrl;

  Uri _uri(String caminho, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$caminho').replace(queryParameters: query);

  /// Cabeçalhos padrão, já com o token de quem está logado (se houver).
  Map<String, String> _headers({bool json = false}) {
    final headers = <String, String>{};
    if (json) headers['Content-Type'] = 'application/json';
    if (SessaoAtual.token != null) headers['Authorization'] = 'Bearer ${SessaoAtual.token}';
    return headers;
  }

  void _verificarErro(http.Response resposta) {
    if (resposta.statusCode >= 400) {
      String detalhe = resposta.body;
      try {
        detalhe = (jsonDecode(resposta.body) as Map)['detail']?.toString() ?? detalhe;
      } catch (_) {}
      throw ApiException('Erro ${resposta.statusCode}: $detalhe');
    }
  }

  // ---------------- Casas ----------------

  Future<List<Casa>> listarCasas() async {
    final resposta = await clienteHttp.get(_uri('/casas/'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => Casa.fromJson(j)).toList();
  }

  Future<Casa> criarCasa(String nome) async {
    final resposta = await clienteHttp.post(
      _uri('/casas/'),
      headers: _headers(json: true),
      body: jsonEncode({'nome': nome}),
    );
    _verificarErro(resposta);
    return Casa.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  // ---------------- Apostas ----------------

  Future<List<Aposta>> listarApostas() async {
    final resposta = await clienteHttp.get(_uri('/apostas/'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => Aposta.fromJson(j)).toList();
  }

  Future<ResumoStats> obterResumo() async {
    final resposta = await clienteHttp.get(_uri('/apostas/resumo'), headers: _headers());
    _verificarErro(resposta);
    return ResumoStats.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<Aposta> criarAposta(
    Aposta aposta, {
    List<BlocoOCR>? blocosOcr,
    RascunhoAposta? sugestaoOriginal,
  }) async {
    final resposta = await clienteHttp.post(
      _uri('/apostas/'),
      headers: _headers(json: true),
      body: jsonEncode(aposta.paraCriacao(blocosOcr: blocosOcr, sugestaoOriginal: sugestaoOriginal)),
    );
    _verificarErro(resposta);
    return Aposta.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<Aposta> atualizarAposta(int id, Map<String, dynamic> campos) async {
    final resposta = await clienteHttp.patch(
      _uri('/apostas/$id'),
      headers: _headers(json: true),
      body: jsonEncode(campos),
    );
    _verificarErro(resposta);
    return Aposta.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<Aposta> ciclarStatus(int id) async {
    final resposta = await clienteHttp.post(_uri('/apostas/$id/ciclar-status'), headers: _headers());
    _verificarErro(resposta);
    return Aposta.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<void> deletarAposta(int id) async {
    final resposta = await clienteHttp.delete(_uri('/apostas/$id'), headers: _headers());
    _verificarErro(resposta);
  }

  Future<int> deletarTodasApostas() async {
    final resposta = await clienteHttp.delete(_uri('/apostas/todas', {'confirmacao': 'APAGAR TUDO'}), headers: _headers());
    _verificarErro(resposta);
    final json = jsonDecode(utf8.decode(resposta.bodyBytes));
    return json['apagadas'] as int;
  }

  Future<void> deletarCasa(int id) async {
    final resposta = await clienteHttp.delete(_uri('/casas/$id'), headers: _headers());
    _verificarErro(resposta);
  }

  Future<List<ResumoPorCasa>> obterResumoPorCasa() async {
    final resposta = await clienteHttp.get(_uri('/apostas/resumo-por-casa'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => ResumoPorCasa.fromJson(j)).toList();
  }

  Future<List<PontoLucroDia>> obterLucroPorDia() async {
    final resposta = await clienteHttp.get(_uri('/apostas/lucro-por-dia'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => PontoLucroDia.fromJson(j)).toList();
  }

  // ---------------- Configuração / banca ----------------

  Future<Configuracao> obterConfiguracao() async {
    final resposta = await clienteHttp.get(_uri('/configuracao/'), headers: _headers());
    _verificarErro(resposta);
    return Configuracao.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<Configuracao> definirBancaInicial(double valor) async {
    final resposta = await clienteHttp.put(
      _uri('/configuracao/'),
      headers: _headers(json: true),
      body: jsonEncode({'banca_inicial': valor}),
    );
    _verificarErro(resposta);
    return Configuracao.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<List<PontoEvolucaoBanca>> obterEvolucaoBanca() async {
    final resposta = await clienteHttp.get(_uri('/apostas/evolucao-banca'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => PontoEvolucaoBanca.fromJson(j)).toList();
  }

  // ---------------- Parsing (OCR) ----------------

  /// Lê TODAS as apostas de uma print (ex: histórico da 99play, com várias
  /// por imagem). Casas sem leitor próprio devolvem uma lista com uma só.
  Future<ResultadoAnaliseVarias> analisarVarias(String casa, List<BlocoOCR> blocos) async {
    final resposta = await clienteHttp.post(
      _uri('/parsing/analisar-varias'),
      headers: _headers(json: true),
      body: jsonEncode({'casa': casa, 'blocos': blocos.map((b) => b.toJson()).toList()}),
    );
    _verificarErro(resposta);
    return ResultadoAnaliseVarias.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)) as Map<String, dynamic>);
  }

  /// Salva várias apostas de uma vez (um commit só no servidor).
  Future<int> criarApostasEmLote(List<Aposta> apostas, {Map<Aposta, RascunhoAposta>? sugestoes}) async {
    final resposta = await clienteHttp.post(
      _uri('/apostas/lote'),
      headers: _headers(json: true),
      body: jsonEncode(apostas.map((a) => a.paraCriacao(sugestaoOriginal: sugestoes?[a])).toList()),
    );
    _verificarErro(resposta);
    return (jsonDecode(utf8.decode(resposta.bodyBytes))['criadas'] as num).toInt();
  }

  Future<RascunhoAposta> analisarBlocos(String casa, List<BlocoOCR> blocos) async {
    final resposta = await clienteHttp.post(
      _uri('/parsing/analisar'),
      headers: _headers(json: true),
      body: jsonEncode({'casa': casa, 'blocos': blocos.map((b) => b.toJson()).toList()}),
    );
    _verificarErro(resposta);
    return RascunhoAposta.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  /// Lê o texto de uma imagem chamando o backend (que usa a Google Cloud
  /// Vision) — usado SÓ na versão web, onde o ML Kit local não existe.
  /// No celular, prefira OcrService.lerBlocos (roda no aparelho, offline).
  Future<List<BlocoOCR>> lerImagemViaServidor(XFile imagem) async {
    final bytes = await imagem.readAsBytes();
    final request = http.MultipartRequest('POST', _uri('/ocr/ler-imagem'));
    request.headers.addAll(_headers());
    request.files.add(http.MultipartFile.fromBytes('arquivo', bytes, filename: imagem.name));
    final resposta = await clienteHttp.send(request);
    final corpo = await resposta.stream.bytesToString();
    if (resposta.statusCode >= 400) {
      String detalhe = corpo;
      try {
        detalhe = (jsonDecode(corpo) as Map)['detail']?.toString() ?? detalhe;
      } catch (_) {}
      throw ApiException('Erro ${resposta.statusCode}: $detalhe');
    }
    final lista = jsonDecode(corpo) as List;
    return lista.map((j) => BlocoOCR.fromJson(j)).toList();
  }

  // ---------------- Apostas turbinadas ----------------

  Future<double> calcularRetornoTurbinado({
    required double valorApostado,
    required double odd,
    required double aumentoPercentual,
  }) async {
    final resposta = await clienteHttp.post(
      _uri('/apostas/calcular-retorno-turbinado'),
      headers: _headers(json: true),
      body: jsonEncode({
        'valor_apostado': valorApostado,
        'odd': odd,
        'aumento_percentual': aumentoPercentual,
      }),
    );
    _verificarErro(resposta);
    final json = jsonDecode(utf8.decode(resposta.bodyBytes));
    return (json['retorno_potencial'] as num).toDouble();
  }

  // ---------------- Importação de planilha ----------------

  Future<Map<String, dynamic>> importarPlanilha(Uint8List bytes, String nomeArquivo) async {
    final request = http.MultipartRequest('POST', _uri('/importacao/planilha'));
    request.headers.addAll(_headers());
    request.files.add(http.MultipartFile.fromBytes('arquivo', bytes, filename: nomeArquivo));
    final resposta = await clienteHttp.send(request);
    final corpo = await resposta.stream.bytesToString();
    if (resposta.statusCode >= 400) {
      String detalhe = corpo;
      try {
        detalhe = (jsonDecode(corpo) as Map)['detail']?.toString() ?? detalhe;
      } catch (_) {}
      throw ApiException('Erro ${resposta.statusCode}: $detalhe');
    }
    return jsonDecode(corpo) as Map<String, dynamic>;
  }

  // ---------------- Telegram ----------------

  Future<Map<String, dynamic>> gerarCodigoTelegram() async {
    final resposta = await clienteHttp.post(_uri('/telegram/gerar-codigo'), headers: _headers());
    _verificarErro(resposta);
    return jsonDecode(utf8.decode(resposta.bodyBytes)) as Map<String, dynamic>;
  }

  Future<bool> statusTelegram() async {
    final resposta = await clienteHttp.get(_uri('/telegram/status'), headers: _headers());
    _verificarErro(resposta);
    final json = jsonDecode(utf8.decode(resposta.bodyBytes));
    return json['conectado'] as bool;
  }

  Future<void> desconectarTelegram() async {
    final resposta = await clienteHttp.post(_uri('/telegram/desconectar'), headers: _headers());
    _verificarErro(resposta);
  }


// ---------------- Movimentações (saques/depósitos) ----------------

  /// depósito/saque: casa + valor. aporte/retirada: só valor.
  /// ajuste: casa + saldoInformado (o servidor calcula a diferença).
  Future<Movimentacao> criarMovimentacao({
    required TipoMovimentacao tipo,
    int? casaId,
    double? valor,
    double? saldoInformado,
    required DateTime data,
  }) async {
    final resposta = await clienteHttp.post(
      _uri('/movimentacoes/'),
      headers: _headers(json: true),
      body: jsonEncode({
        'tipo': tipo.valor,
        if (casaId != null) 'casa_id': casaId,
        if (valor != null) 'valor': valor,
        if (saldoInformado != null) 'saldo_informado': saldoInformado,
        'data': data.toIso8601String().split('T').first,
      }),
    );
    _verificarErro(resposta);
    return Movimentacao.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<List<Movimentacao>> listarMovimentacoes({
    int? casaId,
    DateTime? dataInicio,
    DateTime? dataFim,
  }) async {
    final query = <String, String>{};
    if (casaId != null) query['casa_id'] = '$casaId';
    if (dataInicio != null) query['data_inicio'] = dataInicio.toIso8601String().split('T').first;
    if (dataFim != null) query['data_fim'] = dataFim.toIso8601String().split('T').first;

    final resposta = await clienteHttp.get(_uri('/movimentacoes/', query), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => Movimentacao.fromJson(j)).toList();
  }

  Future<void> deletarMovimentacao(Movimentacao mov) async {
    // o tipo diz em qual tabela está (ids de saque/depósito e de aporte/ajuste podem repetir)
    final resposta = await clienteHttp.delete(
      _uri('/movimentacoes/${mov.id}', {'tipo': mov.tipo.valor}),
      headers: _headers(),
    );
    _verificarErro(resposta);
  }

  Future<BancaPorLocalizacao> obterBancaPorLocalizacao() async {
    final resposta = await clienteHttp.get(_uri('/movimentacoes/banca-por-localizacao'), headers: _headers());
    _verificarErro(resposta);
    return BancaPorLocalizacao.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  // ---------------- Unidade ----------------

  Future<StatusUnidade> obterStatusUnidade() async {
    final resposta = await clienteHttp.get(_uri('/configuracao/unidade'), headers: _headers());
    _verificarErro(resposta);
    return StatusUnidade.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<StatusUnidade> recalcularUnidade() async {
    final resposta = await clienteHttp.post(_uri('/configuracao/unidade/recalcular'), headers: _headers());
    _verificarErro(resposta);
    return StatusUnidade.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<StatusUnidade> definirIntervaloUnidade(int dias) async {
    final resposta = await clienteHttp.put(
      _uri('/configuracao/unidade/intervalo'),
      headers: _headers(json: true),
      body: jsonEncode({'intervalo_dias': dias}),
    );
    _verificarErro(resposta);
    return StatusUnidade.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  // ---------------- Sugestão de depósito ----------------

  Future<SugestaoDeposito> obterSugestaoDeposito({required double bancaTotalMes, int diasPeriodo = 30}) async {
    final resposta = await clienteHttp.post(
      _uri('/movimentacoes/sugestao-deposito'),
      headers: _headers(json: true),
      body: jsonEncode({'banca_total_mes': bancaTotalMes, 'dias_periodo': diasPeriodo}),
    );
    _verificarErro(resposta);
    return SugestaoDeposito.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  // ---------------- Ciclos mensais ----------------

  Future<bool> obterModoMensal() async {
    final resposta = await clienteHttp.get(_uri('/ciclos/modo-mensal'), headers: _headers());
    _verificarErro(resposta);
    return (jsonDecode(utf8.decode(resposta.bodyBytes)) as Map)['ativado'] as bool;
  }

  Future<bool> definirModoMensal(bool ativado) async {
    final resposta = await clienteHttp.put(
      _uri('/ciclos/modo-mensal'),
      headers: _headers(json: true),
      body: jsonEncode({'ativado': ativado}),
    );
    _verificarErro(resposta);
    return (jsonDecode(utf8.decode(resposta.bodyBytes)) as Map)['ativado'] as bool;
  }

  Future<CicloMensal?> obterCicloAtual() async {
    final resposta = await clienteHttp.get(_uri('/ciclos/atual'), headers: _headers());
    _verificarErro(resposta);
    final corpo = utf8.decode(resposta.bodyBytes);
    if (corpo == 'null') return null;
    return CicloMensal.fromJson(jsonDecode(corpo));
  }

  Future<CicloMensal> iniciarCiclo({String? nome}) async {
    final resposta = await clienteHttp.post(
      _uri('/ciclos/iniciar'),
      headers: _headers(json: true),
      body: jsonEncode({'nome': nome}),
    );
    _verificarErro(resposta);
    return CicloMensal.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }

  Future<List<CicloMensal>> listarCiclos() async {
    final resposta = await clienteHttp.get(_uri('/ciclos/'), headers: _headers());
    _verificarErro(resposta);
    final lista = jsonDecode(utf8.decode(resposta.bodyBytes)) as List;
    return lista.map((j) => CicloMensal.fromJson(j)).toList();
  }

  Future<DashboardCiclo> obterDashboardCiclo(int cicloId) async {
    final resposta = await clienteHttp.get(_uri('/ciclos/$cicloId/dashboard'), headers: _headers());
    _verificarErro(resposta);
    return DashboardCiclo.fromJson(jsonDecode(utf8.decode(resposta.bodyBytes)));
  }
}