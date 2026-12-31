import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/casa.dart';
import '../models/movimentacao.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/barra_banca_localizacao.dart';
import '../widgets/carregando_animado.dart';
import '../widgets/seletor_periodo.dart';

final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

String _comSinal(double v) => '${v > 0 ? '+' : ''}${_moeda.format(v)}';

/// Onde está a banca (banco + cada casa) e o histórico de lançamentos.
///
/// Tudo sai de uma conta só, feita no servidor:
///   banca = inicial + lucro das apostas + aportes − retiradas
///   casa  = depósitos − saques + ajustes + lucro das apostas na casa
///   banco = banca − soma das casas
class MovimentacoesScreen extends StatefulWidget {
  const MovimentacoesScreen({super.key});

  @override
  State<MovimentacoesScreen> createState() => _MovimentacoesScreenState();
}

class _MovimentacoesScreenState extends State<MovimentacoesScreen> {
  final _api = ApiService();

  bool _carregando = true;
  String? _erro;
  List<Casa> _casas = [];
  BancaPorLocalizacao? _banca;
  List<Movimentacao> _movimentacoes = [];

  PeriodoSelecionado _periodo = PeriodoSelecionado.tudo;
  int? _casaFiltro;
  TipoMovimentacao? _tipoFiltro;

  @override
  void initState() {
    super.initState();
    _carregarTudo();
  }

  Future<List<Movimentacao>> _buscarMovimentacoes() => _api.listarMovimentacoes(
        casaId: _casaFiltro,
        dataInicio: _periodo.inicio,
        dataFim: _periodo.fim,
      );

  Future<void> _carregarTudo() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await Future.wait([_api.listarCasas(), _api.obterBancaPorLocalizacao(), _buscarMovimentacoes()]);
      setState(() {
        _casas = r[0] as List<Casa>;
        _banca = r[1] as BancaPorLocalizacao;
        _movimentacoes = r[2] as List<Movimentacao>;
      });
    } catch (e) {
      setState(() => _erro = 'Não consegui carregar: $e');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// Só o filtro mudou: a distribuição da banca continua a mesma.
  Future<void> _recarregarMovimentacoes() async {
    try {
      final m = await _buscarMovimentacoes();
      setState(() => _movimentacoes = m);
    } catch (e) {
      setState(() => _erro = 'Não consegui carregar: $e');
    }
  }

  /// Depois de criar/excluir: a distribuição e o histórico mudam.
  Future<void> _recarregarAposLancamento() async {
    try {
      final r = await Future.wait([_api.obterBancaPorLocalizacao(), _buscarMovimentacoes()]);
      setState(() {
        _banca = r[0] as BancaPorLocalizacao;
        _movimentacoes = r[1] as List<Movimentacao>;
      });
    } catch (e) {
      setState(() => _erro = 'Não consegui carregar: $e');
    }
  }

  String _nomeCasa(int? casaId) {
    if (casaId == null) return 'Banco';
    final casa = _casas.where((c) => c.id == casaId).toList();
    return casa.isEmpty ? 'Casa #$casaId' : casa.first.nome;
  }

  Future<void> _abrirFormulario({TipoMovimentacao tipo = TipoMovimentacao.deposito, int? casaId}) async {
    if (tipo.temCasa && _casas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cadastre uma casa primeiro (tela de escolher casa).')),
      );
      return;
    }
    final salvou = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.superficieAlta,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _FormularioLancamento(casas: _casas, banca: _banca, tipoInicial: tipo, casaInicial: casaId),
    );
    if (salvou == true) _recarregarAposLancamento();
  }

  void _ajustar(ItemBancaLocalizacao item) {
    if (item.casaId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${item.casa}" não está cadastrada como casa — cadastre pra poder ajustar.')),
      );
      return;
    }
    _abrirFormulario(tipo: TipoMovimentacao.ajuste, casaId: item.casaId);
  }

  Future<void> _excluir(Movimentacao mov) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.superficieAlta,
        title: Text('Excluir ${mov.tipo.rotulo.toLowerCase()}?'),
        content: Text('${_nomeCasa(mov.casaId)} · ${_moeda.format(mov.valor)} · ${DateFormat('dd/MM/yyyy').format(mov.data)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    if (confirmou != true) return;
    try {
      await _api.deletarMovimentacao(mov);
      _recarregarAposLancamento();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não consegui excluir: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visiveis = _tipoFiltro == null ? _movimentacoes : _movimentacoes.where((m) => m.tipo == _tipoFiltro).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Saques e depósitos')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _abrirFormulario(),
        child: const Icon(Icons.add),
      ),
      body: _carregando
          ? const CarregandoAnimado()
          : _erro != null
              ? Center(child: Text(_erro!, style: const TextStyle(color: AppColors.textoSecundario)))
              : RefreshIndicator(
                  onRefresh: _carregarTudo,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                    children: [
                      if (_banca != null) BarraBancaLocalizacao(dados: _banca!, onAjustar: _ajustar),
                      const SizedBox(height: 22),
                      const Text('Histórico', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      const SizedBox(height: 10),
                      SeletorPeriodo(
                        selecionado: _periodo,
                        onSelecionar: (p) {
                          setState(() => _periodo = p);
                          _recarregarMovimentacoes();
                        },
                      ),
                      const SizedBox(height: 8),
                      _LinhaDeChips(
                        itens: [
                          ('Todos os tipos', null),
                          for (final t in TipoMovimentacao.values) (t.rotulo, t),
                        ],
                        selecionado: _tipoFiltro,
                        onSelecionar: (t) => setState(() => _tipoFiltro = t),
                      ),
                      const SizedBox(height: 8),
                      _LinhaDeChips(
                        itens: [
                          ('Todas as casas', null),
                          for (final c in _casas) (c.nome, c.id),
                        ],
                        selecionado: _casaFiltro,
                        onSelecionar: (id) {
                          setState(() => _casaFiltro = id);
                          _recarregarMovimentacoes();
                        },
                      ),
                      const SizedBox(height: 14),
                      _ListaMovimentacoes(movimentacoes: visiveis, nomeCasa: _nomeCasa, onExcluir: _excluir),
                    ],
                  ),
                ),
    );
  }
}

class _LinhaDeChips<T> extends StatelessWidget {
  final List<(String, T?)> itens;
  final T? selecionado;
  final ValueChanged<T?> onSelecionar;

  const _LinhaDeChips({required this.itens, required this.selecionado, required this.onSelecionar});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (rotulo, valor) in itens)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _Chip(rotulo: rotulo, selecionado: valor == selecionado, onTap: () => onSelecionar(valor)),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String rotulo;
  final bool selecionado;
  final VoidCallback onTap;

  const _Chip({required this.rotulo, required this.selecionado, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selecionado ? AppColors.destaque.withValues(alpha: 0.18) : AppColors.superficie,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selecionado ? AppColors.destaque.withValues(alpha: 0.6) : AppColors.borda),
        ),
        child: Text(
          rotulo,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selecionado ? AppColors.destaque : AppColors.textoSecundario,
          ),
        ),
      ),
    );
  }
}

/// Visual de cada tipo no histórico.
({IconData icone, Color cor, String descricao}) _visual(TipoMovimentacao t) => switch (t) {
      TipoMovimentacao.deposito => (icone: Icons.arrow_downward_rounded, cor: AppColors.green, descricao: 'banco → casa'),
      TipoMovimentacao.saque => (icone: Icons.arrow_upward_rounded, cor: const Color(0xFFE0A64B), descricao: 'casa → banco'),
      TipoMovimentacao.aporte => (icone: Icons.add_circle_outline_rounded, cor: AppColors.green, descricao: 'entrou na banca'),
      TipoMovimentacao.retirada => (icone: Icons.remove_circle_outline_rounded, cor: AppColors.red, descricao: 'saiu da banca'),
      TipoMovimentacao.ajuste => (icone: Icons.tune_rounded, cor: AppColors.destaque, descricao: 'ajuste de saldo'),
    };

class _ListaMovimentacoes extends StatelessWidget {
  final List<Movimentacao> movimentacoes;
  final String Function(int?) nomeCasa;
  final void Function(Movimentacao) onExcluir;

  const _ListaMovimentacoes({required this.movimentacoes, required this.nomeCasa, required this.onExcluir});

  @override
  Widget build(BuildContext context) {
    final formatoData = DateFormat('dd/MM/yyyy');

    if (movimentacoes.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text('Nenhum lançamento nesse período/filtro.', style: TextStyle(color: AppColors.textoSecundario, fontSize: 13)),
        ),
      );
    }

    return Column(
      children: movimentacoes.map((mov) {
        final v = _visual(mov.tipo);
        final ehAjuste = mov.tipo == TipoMovimentacao.ajuste;
        final corValor = ehAjuste ? (mov.valor >= 0 ? AppColors.green : AppColors.red) : v.cor;
        final detalhe = ehAjuste && mov.saldoApp != null && mov.saldoInformado != null
            ? 'no app ${_moeda.format(mov.saldoApp)} → real ${_moeda.format(mov.saldoInformado)}'
            : v.descricao;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              Icon(v.icone, color: v.cor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mov.tipo.temCasa ? '${mov.tipo.rotulo} · ${nomeCasa(mov.casaId)}' : mov.tipo.rotulo,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    Text(
                      '${formatoData.format(mov.data)} · $detalhe',
                      style: const TextStyle(color: AppColors.textoSecundario, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Text(
                ehAjuste ? _comSinal(mov.valor) : _moeda.format(mov.valor),
                style: TextStyle(fontWeight: FontWeight.w700, color: corValor),
              ),
              IconButton(
                onPressed: () => onExcluir(mov),
                icon: const Icon(Icons.close, size: 18),
                color: AppColors.textoSecundario,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _FormularioLancamento extends StatefulWidget {
  final List<Casa> casas;
  final BancaPorLocalizacao? banca; // pra mostrar o saldo atual da casa no ajuste
  final TipoMovimentacao tipoInicial;
  final int? casaInicial;

  const _FormularioLancamento({required this.casas, this.banca, required this.tipoInicial, this.casaInicial});

  @override
  State<_FormularioLancamento> createState() => _FormularioLancamentoState();
}

class _FormularioLancamentoState extends State<_FormularioLancamento> {
  final _api = ApiService();
  Casa? _casa;
  late TipoMovimentacao _tipo;
  final _valorController = TextEditingController();
  DateTime _data = DateTime.now();
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _tipo = widget.tipoInicial;
    _casa = widget.casas.where((c) => c.id == widget.casaInicial).firstOrNull ?? widget.casas.firstOrNull;
    _valorController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _valorController.dispose();
    super.dispose();
  }

  /// "1.234,56" e "1234,56" (vírgula decimal) ou "1234.56" (ponto decimal).
  double? get _valorDigitado {
    final t = _valorController.text.trim().replaceAll('R\$', '').trim();
    return double.tryParse(t.contains(',') ? t.replaceAll('.', '').replaceAll(',', '.') : t);
  }

  /// Saldo que o app calcula hoje pra casa escolhida (pro ajuste).
  double get _saldoNoApp =>
      widget.banca?.casas.where((c) => c.casaId == _casa?.id).firstOrNull?.valor ?? 0;

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (escolhida != null) setState(() => _data = escolhida);
  }

  Future<void> _salvar() async {
    final valor = _valorDigitado;
    final ehAjuste = _tipo == TipoMovimentacao.ajuste;
    if (valor == null || (!ehAjuste && valor <= 0) || (ehAjuste && valor < 0)) {
      setState(() => _erro = ehAjuste ? 'Digite o saldo real (0 ou mais).' : 'Digite um valor maior que zero.');
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      await _api.criarMovimentacao(
        tipo: _tipo,
        casaId: _tipo.temCasa ? _casa?.id : null,
        valor: ehAjuste ? null : valor,
        saldoInformado: ehAjuste ? valor : null,
        data: _data,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  static const _explicacao = {
    TipoMovimentacao.deposito: 'Dinheiro do banco pra casa. A banca não muda.',
    TipoMovimentacao.saque: 'Dinheiro da casa pro banco. A banca não muda.',
    TipoMovimentacao.aporte: 'Dinheiro novo do seu bolso entrando na banca. A banca aumenta.',
    TipoMovimentacao.retirada: 'Dinheiro saindo da banca pra gastar. A banca diminui.',
    TipoMovimentacao.ajuste: 'Digite o saldo que aparece na casa. A diferença vai pro banco (ou sai dele) e fica registrada no histórico.',
  };

  @override
  Widget build(BuildContext context) {
    final ehAjuste = _tipo == TipoMovimentacao.ajuste;
    final real = _valorDigitado;
    final diferenca = ehAjuste && real != null ? real - _saldoNoApp : null;

    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Novo lançamento', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in TipoMovimentacao.values)
                  ChoiceChip(
                    label: Text(t == TipoMovimentacao.ajuste ? 'Ajustar saldo' : t.rotulo),
                    selected: _tipo == t,
                    onSelected: (_) => setState(() => _tipo = t),
                    selectedColor: _visual(t).cor.withValues(alpha: 0.2),
                    labelStyle: TextStyle(color: _tipo == t ? _visual(t).cor : null, fontWeight: FontWeight.w600),
                    side: BorderSide(color: _tipo == t ? _visual(t).cor : AppColors.borda),
                    showCheckmark: false,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_explicacao[_tipo]!, style: const TextStyle(fontSize: 12, color: AppColors.textoSecundario)),
            const SizedBox(height: 14),
            if (_tipo.temCasa) ...[
              DropdownButtonFormField<Casa>(
                initialValue: _casa,
                decoration: const InputDecoration(labelText: 'Casa'),
                items: widget.casas.map((c) => DropdownMenuItem(value: c, child: Text(c.nome))).toList(),
                onChanged: (c) => setState(() => _casa = c),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _valorController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: ehAjuste ? 'Saldo real na casa' : 'Valor',
                hintText: 'R\$ 0,00',
              ),
            ),
            if (ehAjuste) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LinhaValor('No app', _moeda.format(_saldoNoApp)),
                    _LinhaValor('Real (digitado)', real != null ? _moeda.format(real) : '—'),
                    const Divider(height: 14),
                    _LinhaValor(
                      'Diferença',
                      diferenca != null ? _comSinal(diferenca) : '—',
                      cor: diferenca == null ? null : (diferenca >= 0 ? AppColors.green : AppColors.red),
                      negrito: true,
                    ),
                    if (diferenca != null && diferenca.abs() >= 0.01)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          diferenca > 0
                              ? 'Tem mais na casa do que o app sabia: provavelmente faltou registrar um depósito (ou um green).'
                              : 'Tem menos na casa do que o app sabia: provavelmente faltou registrar um saque (ou um red).',
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textoSecundario),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            InkWell(
              onTap: _escolherData,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Data'),
                child: Text(DateFormat('dd/MM/yyyy').format(_data)),
              ),
            ),
            if (_erro != null) ...[
              const SizedBox(height: 10),
              Text(_erro!, style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
            ],
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _salvando ? null : _salvar,
              child: _salvando
                  ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(ehAjuste ? 'Salvar ajuste' : 'Salvar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinhaValor extends StatelessWidget {
  final String rotulo;
  final String valor;
  final Color? cor;
  final bool negrito;

  const _LinhaValor(this.rotulo, this.valor, {this.cor, this.negrito = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(rotulo, style: const TextStyle(fontSize: 13, color: AppColors.textoSecundario))),
          Text(valor, style: TextStyle(fontSize: 13.5, color: cor, fontWeight: negrito ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }
}
