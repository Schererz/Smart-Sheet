/// Um bloco de texto detectado pelo OCR na imagem, com posição normalizada
/// (0 a 1) em relação ao tamanho da imagem. Espelha app/schemas.py::BlocoOCR
/// do backend.
class BlocoOCR {
  final String texto;
  final double x;
  final double y;
  final double largura;
  final double altura;

  BlocoOCR({
    required this.texto,
    required this.x,
    required this.y,
    required this.largura,
    required this.altura,
  });

  factory BlocoOCR.fromJson(Map<String, dynamic> json) {
    return BlocoOCR(
      texto: json['texto'] as String,
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      largura: (json['largura'] as num).toDouble(),
      altura: (json['altura'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'texto': texto,
        'x': x,
        'y': y,
        'largura': largura,
        'altura': altura,
      };
}

/// O rascunho que o backend sugere depois de analisar os blocos — o usuário
/// confirma ou corrige antes de salvar. Espelha schemas.py::RascunhoAposta.
class RascunhoAposta {
  final double? odd;
  final double? valorApostado;
  final double? retornoPotencial;
  final double? aumentoPercentual;
  final String? descricao;
  final String? resultadoSugerido;
  final DateTime? dataSugerida;
  final String? textoLimpo;

  RascunhoAposta({
    this.odd,
    this.valorApostado,
    this.retornoPotencial,
    this.aumentoPercentual,
    this.descricao,
    this.resultadoSugerido,
    this.dataSugerida,
    this.textoLimpo,
  });

  factory RascunhoAposta.fromJson(Map<String, dynamic> json) {
    return RascunhoAposta(
      odd: (json['odd'] as num?)?.toDouble(),
      valorApostado: (json['valor_apostado'] as num?)?.toDouble(),
      retornoPotencial: (json['retorno_potencial'] as num?)?.toDouble(),
      aumentoPercentual: (json['aumento_percentual'] as num?)?.toDouble(),
      descricao: json['descricao'] as String?,
      resultadoSugerido: json['resultado_sugerido'] as String?,
      dataSugerida: json['data_sugerida'] != null ? DateTime.parse(json['data_sugerida'] as String) : null,
      textoLimpo: json['texto_limpo'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'odd': odd,
        'valor_apostado': valorApostado,
        'retorno_potencial': retornoPotencial,
        'aumento_percentual': aumentoPercentual,
        'descricao': descricao,
        'resultado_sugerido': resultadoSugerido,
      };
}

/// Uma aposta que o OCR achou numa print, já no formato da tela de
/// revisão. Espelha routers/parsing.py::RascunhoOcr.
class RascunhoOcr {
  final RascunhoAposta rascunho;
  final String? tipster;
  final bool jaRegistrada; // já existe aposta igual salva (ou repetida nas prints)
  final int? atualizarId; // aposta igual salva EM ABERTO que a print mostra resolvida

  RascunhoOcr({required this.rascunho, this.tipster, this.jaRegistrada = false, this.atualizarId});

  factory RascunhoOcr.fromJson(Map<String, dynamic> json) {
    return RascunhoOcr(
      rascunho: RascunhoAposta.fromJson(json),
      tipster: json['tipster'] as String?,
      jaRegistrada: json['ja_registrada'] as bool? ?? false,
      atualizarId: json['atualizar_id'] as int?,
    );
  }
}

/// Resposta do POST /parsing/analisar-varias.
class ResultadoAnaliseVarias {
  final List<RascunhoOcr> apostas;
  final int ignoradas; // devolvidas/anuladas
  final int incompletas; // cartões cortados na borda da print

  ResultadoAnaliseVarias({required this.apostas, this.ignoradas = 0, this.incompletas = 0});

  factory ResultadoAnaliseVarias.fromJson(Map<String, dynamic> json) {
    return ResultadoAnaliseVarias(
      apostas: (json['apostas'] as List).map((j) => RascunhoOcr.fromJson(j as Map<String, dynamic>)).toList(),
      ignoradas: json['ignoradas'] as int? ?? 0,
      incompletas: json['incompletas'] as int? ?? 0,
    );
  }
}
