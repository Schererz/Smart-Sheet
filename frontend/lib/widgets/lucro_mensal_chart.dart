import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

import '../models/aposta.dart';
import '../theme/app_theme.dart';

const _meses = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

/// Lucro de cada mês em barras (verde/vermelho). Recebe as apostas já
/// filtradas pelo período do dashboard: em "Tudo" aparecem todos os meses,
/// do primeiro ao último com aposta (meses sem aposta ficam em zero).
class LucroMensalChart extends StatelessWidget {
  final List<Aposta> apostas;

  const LucroMensalChart({super.key, required this.apostas});

  static String _rotuloMes(DateTime m) => '${_meses[m.month - 1]}/${(m.year % 100).toString().padLeft(2, '0')}';

  /// "R$30 mil", "R$500", "R$-10 mil"
  static String _valorEixo(double v) {
    final a = v.abs();
    final sinal = v < 0 ? '-' : '';
    if (a >= 1000) {
      final mil = a / 1000;
      final txt = mil == mil.roundToDouble() ? mil.toStringAsFixed(0) : mil.toStringAsFixed(1).replaceAll('.', ',');
      return 'R\$$sinal$txt mil';
    }
    return 'R\$$sinal${a.toStringAsFixed(0)}';
  }

  /// Passo "redondo" (1, 2, 5 × 10^n) pra ter umas 4 linhas no eixo.
  static double _passo(double faixa) {
    final bruto = faixa / 4;
    if (bruto <= 0) return 10;
    var base = 1.0;
    while (base * 10 <= bruto) {
      base *= 10;
    }
    for (final m in [1, 2, 5, 10]) {
      if (base * m >= bruto) return base * m;
    }
    return base * 10;
  }

  @override
  Widget build(BuildContext context) {
    final porMes = <DateTime, double>{};
    for (final a in apostas) {
      if (a.lucro == null) continue;
      final m = DateTime(a.data.year, a.data.month);
      porMes[m] = (porMes[m] ?? 0) + a.lucro!;
    }
    if (porMes.isEmpty) {
      return const SizedBox(
        height: 80,
        child: Center(
          child: Text('Sem apostas resolvidas nesse período.',
              style: TextStyle(color: AppColors.textoSecundario, fontSize: 12.5)),
        ),
      );
    }

    // todos os meses entre o primeiro e o último (sem buracos)
    final chaves = porMes.keys.toList()..sort();
    final meses = <DateTime>[];
    for (var m = chaves.first; !m.isAfter(chaves.last); m = DateTime(m.year, m.month + 1)) {
      meses.add(m);
    }
    final valores = [for (final m in meses) porMes[m] ?? 0.0];

    final maior = valores.reduce((a, b) => a > b ? a : b).clamp(0, double.infinity).toDouble();
    final menor = valores.reduce((a, b) => a < b ? a : b).clamp(double.negativeInfinity, 0).toDouble();
    final passo = _passo(maior - menor);
    final maxY = ((maior / passo).ceil() * passo).toDouble() + (maior == 0 ? passo : 0);
    final minY = (menor / passo).floor() * passo;

    // ~5 rótulos de mês no eixo X, no máximo
    final pulo = (meses.length / 5).ceil().clamp(1, 1000);
    final larguraBarra = (220 / meses.length).clamp(4, 22).toDouble();
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    const estiloEixo = TextStyle(color: AppColors.textoSecundario, fontSize: 10.5);

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 14, 12, 6),
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        height: 220,
        child: BarChart(
          BarChartData(
            minY: minY,
            maxY: maxY,
            alignment: BarChartAlignment.spaceAround,
            gridData: FlGridData(
              show: true,
              horizontalInterval: passo,
              drawVerticalLine: false,
              getDrawingHorizontalLine: (v) => FlLine(
                color: v == 0 ? AppColors.textoSecundario.withValues(alpha: 0.6) : AppColors.borda.withValues(alpha: 0.6),
                strokeWidth: v == 0 ? 1 : 0.6,
                dashArray: v == 0 ? null : [4, 4],
              ),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 62,
                  interval: passo,
                  getTitlesWidget: (v, meta) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(_valorEixo(v), style: estiloEixo, textAlign: TextAlign.right),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  getTitlesWidget: (v, meta) {
                    final i = v.toInt();
                    // conta a partir do último mês, pra ele sempre aparecer
                    if (i < 0 || i >= meses.length || (meses.length - 1 - i) % pulo != 0) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_rotuloMes(meses[i]), style: estiloEixo),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => AppColors.superficieAlta,
                getTooltipItem: (grupo, i1, barra, i2) => BarTooltipItem(
                  '${_rotuloMes(meses[grupo.x])}\n${moeda.format(barra.toY)}',
                  TextStyle(
                    color: barra.toY >= 0 ? AppColors.green : AppColors.red,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < meses.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: valores[i],
                      width: larguraBarra,
                      color: valores[i] >= 0 ? AppColors.green : AppColors.red,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(valores[i] >= 0 ? 6 : 0),
                        bottom: Radius.circular(valores[i] < 0 ? 6 : 0),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
