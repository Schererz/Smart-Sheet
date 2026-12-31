import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/aposta.dart';
import '../models/bloco_ocr.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import 'aposta_form_screen.dart';

/// Uma aposta encontrada pelo OCR, do jeito que aparece na revisão.
class ItemRevisaoOcr {
  RascunhoAposta rascunho; // o que o OCR sugeriu (vira sugestao_original)
  Aposta? aposta; // null enquanto faltar odd ou valor
  bool selecionada;
  final bool jaRegistrada;
  final int? atualizarId; // salva em aberto: salvar = atualizar o resultado dela
  final Uint8List? imagemBytes; // print de onde veio, mostrada ao editar

  ItemRevisaoOcr({
    required this.rascunho,
    required this.aposta,
    required this.selecionada,
    required this.jaRegistrada,
    this.atualizarId,
    this.imagemBytes,
  });
}

/// Lista tudo que o OCR achou nas prints (podem ser várias apostas por
/// imagem) pra conferir antes de salvar: dá pra desmarcar, tocar pra
/// corrigir, e salvar todas de uma vez. As que já existem no app vêm
/// desmarcadas; as que estão salvas em aberto e a print mostra resolvidas
/// vêm marcadas pra ATUALIZAR o resultado (em vez de criar outra).
class RevisarApostasOcrScreen extends StatefulWidget {
  final String casa;
  final List<ItemRevisaoOcr> itens;
  final int ignoradas;
  final int incompletas;

  const RevisarApostasOcrScreen({
    super.key,
    required this.casa,
    required this.itens,
    this.ignoradas = 0,
    this.incompletas = 0,
  });

  /// Monta um item a partir do que o servidor devolveu.
  static ItemRevisaoOcr itemDoRascunho(String casa, RascunhoOcr r, Uint8List? imagem) {
    final s = r.rascunho;
    final aposta = (s.odd != null && s.valorApostado != null)
        ? Aposta(
            data: s.dataSugerida ?? DateTime.now(),
            casaDeApostas: casa,
            descricao: s.descricao,
            odd: s.odd!,
            valorApostado: s.valorApostado!,
            retornoPotencial: s.retornoPotencial,
            aumentoPercentual: s.aumentoPercentual,
            resultado: s.resultadoSugerido != null ? resultadoFromString(s.resultadoSugerido!) : ResultadoAposta.aberto,
            origem: 'ocr',
            tipster: r.tipster,
          )
        : null;
    return ItemRevisaoOcr(
      rascunho: s,
      aposta: aposta,
      selecionada: aposta != null && !r.jaRegistrada,
      jaRegistrada: r.jaRegistrada,
      atualizarId: r.atualizarId,
      imagemBytes: imagem,
    );
  }

  @override
  State<RevisarApostasOcrScreen> createState() => _RevisarApostasOcrScreenState();
}

class _RevisarApostasOcrScreenState extends State<RevisarApostasOcrScreen> {
  final _api = ApiService();
  final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  bool _salvando = false;

  List<ItemRevisaoOcr> get _marcadas => widget.itens.where((i) => i.selecionada && i.aposta != null).toList();

  Future<void> _editar(ItemRevisaoOcr item) async {
    final a = item.aposta;
    // o formulário parte do que já está na lista (inclusive correções feitas antes)
    final base = RascunhoAposta(
      odd: a?.odd ?? item.rascunho.odd,
      valorApostado: a?.valorApostado ?? item.rascunho.valorApostado,
      retornoPotencial: a?.retornoPotencial ?? item.rascunho.retornoPotencial,
      aumentoPercentual: a?.aumentoPercentual ?? item.rascunho.aumentoPercentual,
      descricao: a?.descricao ?? item.rascunho.descricao,
      resultadoSugerido: a?.resultado.name ?? item.rascunho.resultadoSugerido,
      dataSugerida: a?.data ?? item.rascunho.dataSugerida,
      textoLimpo: item.rascunho.textoLimpo,
    );
    final editada = await Navigator.push<Aposta>(
      context,
      MaterialPageRoute(
        builder: (_) => ApostaFormScreen(
          casa: widget.casa,
          origem: 'ocr',
          rascunho: base,
          imagemBytes: item.imagemBytes,
          tipsterInicial: a?.tipster,
          apenasRetornar: true,
        ),
      ),
    );
    if (editada != null) {
      setState(() {
        item.aposta = editada;
        item.selecionada = true;
      });
    }
  }

  Future<void> _salvarTodas() async {
    final marcadas = _marcadas;
    if (marcadas.isEmpty) return;
    setState(() => _salvando = true);
    try {
      final novas = marcadas.where((i) => i.atualizarId == null).toList();
      final atualizar = marcadas.where((i) => i.atualizarId != null).toList();
      final criadas = novas.isEmpty
          ? 0
          : await _api.criarApostasEmLote(
              novas.map((i) => i.aposta!).toList(),
              sugestoes: {for (final i in novas) i.aposta!: i.rascunho},
            );
      for (final i in atualizar) {
        await _api.atualizarAposta(i.atualizarId!, {
          'resultado': i.aposta!.resultado.name,
          if (i.aposta!.retornoPotencial != null) 'retorno_potencial': i.aposta!.retornoPotencial,
        });
      }
      if (!mounted) return;
      final partes = [
        if (criadas > 0) criadas == 1 ? '1 aposta salva' : '$criadas apostas salvas',
        if (atualizar.isNotEmpty) atualizar.length == 1 ? '1 atualizada' : '${atualizar.length} atualizadas',
      ];
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(partes.join(', '))));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não consegui salvar: $e')));
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quantidade = _marcadas.length;
    final avisos = [
      if (widget.ignoradas > 0)
        widget.ignoradas == 1 ? '1 devolvida/anulada ignorada' : '${widget.ignoradas} devolvidas/anuladas ignoradas',
      if (widget.incompletas > 0)
        widget.incompletas == 1
            ? '1 aposta cortada na borda da print ficou de fora'
            : '${widget.incompletas} apostas cortadas na borda da print ficaram de fora',
    ];

    return Scaffold(
      appBar: AppBar(title: Text('Revisar — ${widget.casa}')),
      body: Column(
        children: [
          if (avisos.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.destaque.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(avisos.join('\n'), style: const TextStyle(fontSize: 12.5, color: AppColors.textoSecundario)),
            ),
          Expanded(
            child: widget.itens.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Não encontrei nenhuma aposta nas prints.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textoSecundario),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                    itemCount: widget.itens.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _CartaoRevisao(
                      item: widget.itens[i],
                      moeda: _moeda,
                      onAlternar: (v) => setState(() => widget.itens[i].selecionada = v),
                      onEditar: () => _editar(widget.itens[i]),
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: ElevatedButton(
            onPressed: quantidade == 0 || _salvando ? null : _salvarTodas,
            child: Text(
              _salvando
                  ? 'Salvando...'
                  : quantidade == 0
                      ? 'Nenhuma aposta marcada'
                      : quantidade == 1
                          ? 'Salvar 1 aposta'
                          : 'Salvar $quantidade apostas',
            ),
          ),
        ),
      ),
    );
  }
}

class _CartaoRevisao extends StatelessWidget {
  final ItemRevisaoOcr item;
  final NumberFormat moeda;
  final ValueChanged<bool> onAlternar;
  final VoidCallback onEditar;

  const _CartaoRevisao({required this.item, required this.moeda, required this.onAlternar, required this.onEditar});

  @override
  Widget build(BuildContext context) {
    final a = item.aposta;
    final corStatus = switch (a?.resultado) {
      ResultadoAposta.green => AppColors.green,
      ResultadoAposta.red => AppColors.red,
      _ => AppColors.textoSecundario,
    };
    final rotuloStatus = switch (a?.resultado) {
      ResultadoAposta.green => 'GREEN',
      ResultadoAposta.red => 'RED',
      _ => 'ABERTO',
    };

    return Material(
      color: AppColors.superficie,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onEditar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: item.selecionada && a != null,
                onChanged: a == null ? null : (v) => onAlternar(v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.jaRegistrada)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: Text('Já registrada no app',
                            style: TextStyle(fontSize: 11.5, color: AppColors.textoSecundario, fontWeight: FontWeight.w600)),
                      )
                    else if (item.atualizarId != null && a != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('Em aberto no app — vai atualizar para $rotuloStatus',
                            style: TextStyle(fontSize: 11.5, color: corStatus, fontWeight: FontWeight.w600)),
                      ),
                    if (a == null)
                      const Text('Faltou odd ou valor — toque pra completar',
                          style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w600))
                    else ...[
                      Text(a.descricao ?? '(sem descrição)', style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(DateFormat('dd/MM').format(a.data),
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textoSecundario)),
                          Text('Odd ${a.odd.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12.5)),
                          Text(moeda.format(a.valorApostado), style: const TextStyle(fontSize: 12.5)),
                          Text(rotuloStatus,
                              style: TextStyle(fontSize: 12.5, color: corStatus, fontWeight: FontWeight.w700)),
                          if (a.tipster != null)
                            Text(a.tipster!, style: const TextStyle(fontSize: 12.5, color: AppColors.textoSecundario)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: AppColors.textoSecundario),
            ],
          ),
        ),
      ),
    );
  }
}
