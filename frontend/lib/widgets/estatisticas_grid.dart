import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/resumo_calculado.dart';
import '../theme/app_theme.dart';

/// Os números do período num cartão só: ROI e acerto em destaque em cima,
/// e o resto (volume e médias) numa grade embaixo.
class EstatisticasGrid extends StatelessWidget {
  final ResumoCalculado resumo;

  const EstatisticasGrid({super.key, required this.resumo});

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final roi = resumo.roi;
    final acerto = resumo.taxaAcerto;
    final corRoi = roi == null ? AppColors.textoSecundario : (roi >= 0 ? AppColors.green : AppColors.red);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _Destaque(
                  icone: roi != null && roi < 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
                  rotulo: 'ROI',
                  valor: roi != null ? '${roi >= 0 ? '+' : ''}${roi.toStringAsFixed(1)}%' : '—',
                  cor: corRoi,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Destaque(
                  icone: Icons.track_changes_rounded,
                  rotulo: 'Acerto',
                  valor: acerto != null ? '${acerto.toStringAsFixed(0)}%' : '—',
                  cor: AppColors.destaque,
                  progresso: acerto != null ? (acerto / 100).clamp(0.0, 1.0) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, restricoes) {
            const espaco = 8.0;
            final largura = (restricoes.maxWidth - 2 * espaco) / 3;
            Widget item(String rotulo, String valor, {int colunas = 1}) => SizedBox(
                  width: largura * colunas + espaco * (colunas - 1),
                  child: _Item(rotulo: rotulo, valor: valor),
                );
            return Wrap(
              spacing: espaco,
              runSpacing: espaco,
              children: [
                item('Apostas', '${resumo.totalApostas}'),
                item('Em aberto', '${resumo.apostasEmAberto}'),
                item('Odd média', resumo.oddMedia?.toStringAsFixed(2) ?? '—'),
                item('Ticket médio', resumo.valorMedioApostado != null ? moeda.format(resumo.valorMedioApostado) : '—'),
                item('Total investido', moeda.format(resumo.totalApostado), colunas: 2),
              ],
            );
          }),
        ],
      ),
    );
  }
}

class _Destaque extends StatelessWidget {
  final IconData icone;
  final String rotulo;
  final String valor;
  final Color cor;
  final double? progresso;

  const _Destaque({required this.icone, required this.rotulo, required this.valor, required this.cor, this.progresso});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cor.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 16, color: cor),
              const SizedBox(width: 6),
              Text(rotulo, style: const TextStyle(fontSize: 12, color: AppColors.textoSecundario)),
            ],
          ),
          const SizedBox(height: 6),
          Text(valor, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: cor)),
          if (progresso != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progresso,
                minHeight: 5,
                backgroundColor: AppColors.borda,
                valueColor: AlwaysStoppedAnimation(cor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  final String rotulo;
  final String valor;

  const _Item({required this.rotulo, required this.valor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.superficieAlta,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: const TextStyle(fontSize: 11, color: AppColors.textoSecundario)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(valor, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
