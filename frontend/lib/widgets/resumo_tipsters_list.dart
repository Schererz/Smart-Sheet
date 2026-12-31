import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';
import '../utils/resumo_calculado.dart';

/// Resumo por tipster no mesmo modelo da tabela das casas:
/// Tipster · Lucro · ROI · Acerto · Apostas. Tocar abre os detalhes.
class ResumoTipstersList extends StatefulWidget {
  final List<ResumoPorTipster> tipsters;

  const ResumoTipstersList({super.key, required this.tipsters});

  @override
  State<ResumoTipstersList> createState() => _ResumoTipstersListState();
}

class _ResumoTipstersListState extends State<ResumoTipstersList> {
  String? _aberto;

  static final _inteiro = NumberFormat('#,##0', 'pt_BR');

  static String _curto(double v) => '${v > 0 ? '+' : ''}${v < 0 ? '−' : ''}${_inteiro.format(v.abs())}';

  @override
  Widget build(BuildContext context) {
    if (widget.tipsters.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Assim que suas apostas tiverem um tipster marcado, a comparação aparece aqui.',
          style: TextStyle(color: AppColors.textoSecundario, fontSize: 12.5),
        ),
      );
    }

    const cabecalho = TextStyle(fontSize: 11, color: AppColors.textoSecundario, fontWeight: FontWeight.w600);
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    const valor = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);

    return Container(
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                Expanded(flex: 7, child: Text('Tipster', style: cabecalho)),
                Expanded(flex: 5, child: Text('Lucro', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 4, child: Text('ROI', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 4, child: Text('Acerto', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 4, child: Text('Apostas', style: cabecalho, textAlign: TextAlign.right)),
              ],
            ),
          ),
          for (final t in widget.tipsters) ...[
            const Divider(height: 1, color: AppColors.borda),
            InkWell(
              onTap: () => setState(() => _aberto = _aberto == t.tipster ? null : t.tipster),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 7,
                          child: Row(
                            children: [
                              Icon(_aberto == t.tipster ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                  size: 16, color: AppColors.textoSecundario),
                              const SizedBox(width: 2),
                              Expanded(
                                child: Text(t.tipster,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 5,
                          child: Text(_curto(t.lucroTotal),
                              textAlign: TextAlign.right,
                              style: valor.copyWith(color: t.lucroTotal >= 0 ? AppColors.green : AppColors.red)),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text(t.roiApostado != null ? '${t.roiApostado!.toStringAsFixed(0)}%' : '—',
                              textAlign: TextAlign.right,
                              style: valor.copyWith(
                                  color: t.roiApostado == null
                                      ? null
                                      : (t.roiApostado! >= 0 ? AppColors.green : AppColors.red))),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text(t.taxaAcerto != null ? '${t.taxaAcerto!.toStringAsFixed(0)}%' : '—',
                              textAlign: TextAlign.right, style: valor),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text('${t.totalApostas}', textAlign: TextAlign.right, style: valor),
                        ),
                      ],
                    ),
                    if (_aberto == t.tipster) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        children: [
                          _Detalhe('Total apostado', moeda.format(t.totalApostado)),
                          _Detalhe('Lucro', moeda.format(t.lucroTotal)),
                          if (t.totalApostas > 0) _Detalhe('Ticket médio', moeda.format(t.totalApostado / t.totalApostas)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Detalhe extends StatelessWidget {
  final String rotulo;
  final String valor;
  const _Detalhe(this.rotulo, this.valor);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(rotulo, style: const TextStyle(fontSize: 10.5, color: AppColors.textoSecundario)),
        Text(valor, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
