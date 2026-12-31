import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/casa.dart';
import '../theme/app_theme.dart';

/// Resumo por casa em tabela: Casa · Lucro · ROI · Acerto · Saldo. Tocar
/// numa linha abre os detalhes (apostas, odd média, total apostado, valores
/// exatos). O saldo é o mesmo da tela de saques e depósitos.
class ResumoCasasList extends StatefulWidget {
  final List<ResumoPorCasa> casas;

  const ResumoCasasList({super.key, required this.casas});

  @override
  State<ResumoCasasList> createState() => _ResumoCasasListState();
}

class _ResumoCasasListState extends State<ResumoCasasList> {
  String? _aberta;

  static final _inteiro = NumberFormat('#,##0', 'pt_BR');

  static String _curto(double v, {bool sinal = false}) =>
      '${sinal && v > 0 ? '+' : ''}${v < 0 ? '−' : ''}${_inteiro.format(v.abs())}';

  @override
  Widget build(BuildContext context) {
    if (widget.casas.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Assim que você tiver apostas em mais de uma casa, a comparação aparece aqui.',
          style: TextStyle(color: AppColors.textoSecundario, fontSize: 12.5),
        ),
      );
    }

    const cabecalho = TextStyle(fontSize: 11, color: AppColors.textoSecundario, fontWeight: FontWeight.w600);

    return Container(
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                Expanded(flex: 7, child: Text('Casa', style: cabecalho)),
                Expanded(flex: 5, child: Text('Lucro', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 4, child: Text('ROI', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 4, child: Text('Acerto', style: cabecalho, textAlign: TextAlign.right)),
                Expanded(flex: 5, child: Text('Saldo', style: cabecalho, textAlign: TextAlign.right)),
              ],
            ),
          ),
          for (final c in widget.casas) ...[
            const Divider(height: 1, color: AppColors.borda),
            _Linha(
              casa: c,
              aberta: _aberta == c.casa,
              onTap: () => setState(() => _aberta = _aberta == c.casa ? null : c.casa),
              curto: _curto,
            ),
          ],
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  final ResumoPorCasa casa;
  final bool aberta;
  final VoidCallback onTap;
  final String Function(double, {bool sinal}) curto;

  const _Linha({required this.casa, required this.aberta, required this.onTap, required this.curto});

  @override
  Widget build(BuildContext context) {
    final c = casa;
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final corLucro = c.lucroTotal >= 0 ? AppColors.green : AppColors.red;
    final saldo = c.bancaAtual;
    final roi = c.roiApostado;
    const valor = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);

    return InkWell(
      onTap: onTap,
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
                      Icon(aberta ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                          size: 16, color: AppColors.textoSecundario),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(c.casa,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Text(curto(c.lucroTotal, sinal: true),
                      textAlign: TextAlign.right, style: valor.copyWith(color: corLucro)),
                ),
                Expanded(
                  flex: 4,
                  child: Text(roi != null ? '${roi.toStringAsFixed(0)}%' : '—',
                      textAlign: TextAlign.right,
                      style: valor.copyWith(color: roi == null ? null : (roi >= 0 ? AppColors.green : AppColors.red))),
                ),
                Expanded(
                  flex: 4,
                  child: Text(c.taxaAcerto != null ? '${c.taxaAcerto!.toStringAsFixed(0)}%' : '—',
                      textAlign: TextAlign.right, style: valor),
                ),
                Expanded(
                  flex: 5,
                  child: Text(saldo != null ? curto(saldo) : '—',
                      textAlign: TextAlign.right,
                      style: valor.copyWith(color: saldo != null && saldo < 0 ? AppColors.red : null)),
                ),
              ],
            ),
            if (aberta) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _Detalhe('Apostas', '${c.totalApostas}'),
                  _Detalhe('Odd média', c.oddMedia?.toStringAsFixed(2) ?? '—'),
                  _Detalhe('Total apostado', moeda.format(c.totalApostado)),
                  _Detalhe('Lucro', moeda.format(c.lucroTotal)),
                  if (saldo != null) _Detalhe('Saldo na casa', moeda.format(saldo)),
                ],
              ),
            ],
          ],
        ),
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
