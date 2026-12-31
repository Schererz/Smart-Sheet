import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';

import '../models/aposta.dart';
import '../theme/app_theme.dart';

/// Evolução da banca: valores (R$) no eixo Y, dias no eixo X.
/// O X é em dias de verdade (não "n-ésimo ponto"), então um período sem
/// apostas aparece como trecho reto, do tamanho certo.
class EvolucaoBancaChart extends StatelessWidget {
  final List<PontoEvolucaoBanca> pontos;

  const EvolucaoBancaChart({super.key, required this.pontos});

  /// "980", "1,2k", "12k" — cabe na lateral do gráfico.
  static String _valorCurto(double v) {
    final a = v.abs();
    final sinal = v < 0 ? '−' : '';
    if (a >= 10000) return '$sinal${(a / 1000).toStringAsFixed(0)}k';
    if (a >= 1000) return '$sinal${(a / 1000).toStringAsFixed(1).replaceAll('.', ',')}k';
    return '$sinal${a.toStringAsFixed(0)}';
  }

  /// Intervalo "redondo" (1, 2, 5, 10, 20, 50...) pra ter umas 4 linhas.
  static double _passoRedondo(double faixa, int divisoes) {
    final bruto = faixa / divisoes;
    if (bruto <= 0) return 1;
    var base = 1.0;
    while (base * 10 <= bruto) {
      base *= 10;
    }
    while (base > bruto) {
      base /= 10;
    }
    for (final m in [1, 2, 5, 10]) {
      if (base * m >= bruto) return base * m;
    }
    return base * 10;
  }

  @override
  Widget build(BuildContext context) {
    if (pontos.length < 2) {
      return const SizedBox(
        height: 120,
        child: Center(
          child: Text(
            'A evolução da banca aparece aqui assim que você tiver apostas resolvidas.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textoSecundario, fontSize: 12.5),
          ),
        ),
      );
    }

    final dia0 = DateTime(pontos.first.data.year, pontos.first.data.month, pontos.first.data.day);
    double xDe(DateTime d) => DateTime(d.year, d.month, d.day).difference(dia0).inDays.toDouble();
    final spots = [for (final p in pontos) FlSpot(xDe(p.data), p.banca)];
    final maxX = spots.last.x <= 0 ? 1.0 : spots.last.x;

    final valores = pontos.map((p) => p.banca).toList();
    final menor = valores.reduce((a, b) => a < b ? a : b);
    final maior = valores.reduce((a, b) => a > b ? a : b);
    final passoY = _passoRedondo((maior - menor).abs() < 1 ? 10 : maior - menor, 4);
    final minY = (menor / passoY).floor() * passoY;
    var maxY = (maior / passoY).ceil() * passoY;
    if (maxY <= minY) maxY = minY + passoY;

    // ~4 datas no eixo X; com período longo mostra mês/ano
    final passoX = (maxX / 4).ceilToDouble().clamp(1, double.infinity).toDouble();
    final longo = maxX > 120;
    final fmtData = DateFormat(longo ? 'MM/yy' : 'dd/MM');

    final subiu = pontos.last.banca >= pontos.first.banca;
    final corLinha = subiu ? AppColors.green : AppColors.red;
    const estiloEixo = TextStyle(color: AppColors.textoSecundario, fontSize: 10.5);
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    return SizedBox(
      height: 190,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: passoY,
            getDrawingHorizontalLine: (_) => FlLine(color: AppColors.borda.withValues(alpha: 0.6), strokeWidth: 0.6),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: passoY,
                getTitlesWidget: (v, meta) {
                  // esconde os rótulos das pontas que não caem num passo redondo
                  if (v == meta.max && (v - minY) % passoY > 0.001) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(_valorCurto(v), style: estiloEixo, textAlign: TextAlign.right),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: passoX,
                getTitlesWidget: (v, meta) {
                  // o último rótulo só aparece se não for encostar no anterior
                  if (v == meta.max && v % passoX != 0 && (v % passoX) < passoX * 0.6) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(fmtData.format(dia0.add(Duration(days: v.round()))), style: estiloEixo),
                  );
                },
              ),
            ),
          ),
          borderData: FlBorderData(
            show: true,
            border: Border(bottom: BorderSide(color: AppColors.borda.withValues(alpha: 0.8), width: 0.8)),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => AppColors.superficieAlta,
              getTooltipItems: (spots) => spots.map((s) {
                final data = dia0.add(Duration(days: s.x.round()));
                return LineTooltipItem(
                  '${DateFormat('dd/MM/yy').format(data)}\n${moeda.format(s.y)}',
                  const TextStyle(color: AppColors.textoPrimario, fontWeight: FontWeight.w600, fontSize: 12),
                );
              }).toList(),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.15,
              preventCurveOverShooting: true,
              color: corLinha,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: corLinha.withValues(alpha: 0.12)),
            ),
          ],
        ),
      ),
    );
  }
}
