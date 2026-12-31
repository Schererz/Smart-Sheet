/// Tipos de lançamento de dinheiro:
/// - depósito/saque: move dinheiro entre o banco e uma casa (a banca não muda);
/// - aporte/retirada: dinheiro entrando/saindo da banca (sem casa);
/// - ajuste: acerta o saldo de uma casa pro valor real (move a diferença
///   entre a casa e o banco; a banca não muda).
enum TipoMovimentacao { deposito, saque, aporte, retirada, ajuste }

extension TipoMovimentacaoJson on TipoMovimentacao {
  String get valor => name;

  String get rotulo => switch (this) {
        TipoMovimentacao.deposito => 'Depósito',
        TipoMovimentacao.saque => 'Saque',
        TipoMovimentacao.aporte => 'Aporte',
        TipoMovimentacao.retirada => 'Retirada',
        TipoMovimentacao.ajuste => 'Ajuste',
      };

  /// Lançamento ligado a uma casa (aporte/retirada são só do banco).
  bool get temCasa => this != TipoMovimentacao.aporte && this != TipoMovimentacao.retirada;

  static TipoMovimentacao fromJson(String v) =>
      TipoMovimentacao.values.firstWhere((t) => t.name == v, orElse: () => TipoMovimentacao.deposito);
}

class Movimentacao {
  final int id;
  final int? casaId; // null em aporte/retirada
  final TipoMovimentacao tipo;
  final double valor; // no ajuste é a diferença (real − app), pode ser negativa
  final DateTime data;
  final double? saldoApp; // só no ajuste: o que o app calculava pra casa
  final double? saldoInformado; // só no ajuste: o saldo real informado

  Movimentacao({
    required this.id,
    required this.casaId,
    required this.tipo,
    required this.valor,
    required this.data,
    this.saldoApp,
    this.saldoInformado,
  });

  factory Movimentacao.fromJson(Map<String, dynamic> json) {
    return Movimentacao(
      id: json['id'] as int,
      casaId: json['casa_id'] as int?,
      tipo: TipoMovimentacaoJson.fromJson(json['tipo'] as String),
      valor: (json['valor'] as num).toDouble(),
      data: DateTime.parse(json['data'] as String),
      saldoApp: (json['saldo_app'] as num?)?.toDouble(),
      saldoInformado: (json['saldo_informado'] as num?)?.toDouble(),
    );
  }
}

/// Saldo de uma casa = depósitos − saques + ajustes + lucro das apostas nela.
class ItemBancaLocalizacao {
  final String casa;
  final double valor;
  final int? casaId;
  final double depositos;
  final double saques;
  final double ajustes;
  final double lucro;

  ItemBancaLocalizacao({
    required this.casa,
    required this.valor,
    this.casaId,
    this.depositos = 0,
    this.saques = 0,
    this.ajustes = 0,
    this.lucro = 0,
  });

  factory ItemBancaLocalizacao.fromJson(Map<String, dynamic> json) {
    double n(String k) => (json[k] as num?)?.toDouble() ?? 0;
    return ItemBancaLocalizacao(
      casa: json['casa'] as String,
      valor: n('valor'),
      casaId: json['casa_id'] as int?,
      depositos: n('depositos'),
      saques: n('saques'),
      ajustes: n('ajustes'),
      lucro: n('lucro'),
    );
  }
}

/// Onde está a banca. Sempre fecha: total = banco + soma das casas.
class BancaPorLocalizacao {
  final double banco;
  final List<ItemBancaLocalizacao> casas;
  final double total; // banca atual = inicial + lucro + aportes − retiradas
  final double bancaInicial;
  final double lucroTotal;
  final double aportes;
  final double retiradas;

  BancaPorLocalizacao({
    required this.banco,
    required this.casas,
    required this.total,
    this.bancaInicial = 0,
    this.lucroTotal = 0,
    this.aportes = 0,
    this.retiradas = 0,
  });

  factory BancaPorLocalizacao.fromJson(Map<String, dynamic> json) {
    double n(String k) => (json[k] as num?)?.toDouble() ?? 0;
    return BancaPorLocalizacao(
      banco: n('banco'),
      casas: (json['casas'] as List).map((j) => ItemBancaLocalizacao.fromJson(j)).toList(),
      total: n('total'),
      bancaInicial: n('banca_inicial'),
      lucroTotal: n('lucro_total'),
      aportes: n('aportes'),
      retiradas: n('retiradas'),
    );
  }
}
