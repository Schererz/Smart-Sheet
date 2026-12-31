import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/aposta.dart';
import '../models/casa.dart';
import '../theme/app_theme.dart';
import '../utils/resumo_calculado.dart';
import 'evolucao_banca_chart.dart';
import 'calendario_lucro.dart';
import 'estatisticas_grid.dart';
import 'lucro_mensal_chart.dart';
import 'resumo_casas_list.dart';
import 'resumo_tipsters_list.dart';
import 'seletor_periodo.dart';

class ResumoHeader extends StatefulWidget {
  final ResumoStats resumo;
  final List<Aposta> apostas;
  final List<PontoLucroDia> lucroPorDia;
  final List<ResumoPorCasa> resumoPorCasa;
  final VoidCallback onEditarBanca;

  const ResumoHeader({
    super.key,
    required this.resumo,
    required this.apostas,
    required this.lucroPorDia,
    required this.resumoPorCasa,
    required this.onEditarBanca,
  });

  @override
  State<ResumoHeader> createState() => _ResumoHeaderState();
}

class _ResumoHeaderState extends State<ResumoHeader> {
  PeriodoSelecionado _periodo = PeriodoSelecionado.tudo;

  /// Filtra pelo período escolhido. É chamado UMA vez por build e o
  /// resultado é repassado pra todas as contas da tela — antes cada conta
  /// (resumo, por casa, por tipster, gráficos) refazia o filtro sozinha.
  List<Aposta> _filtrarPorPeriodo() {
    final inicio = _periodo.inicio;
    final fim = _periodo.fim;
    return widget.apostas.where((a) {
      if (inicio != null && a.data.isBefore(inicio)) return false;
      if (fim != null && a.data.isAfter(fim)) return false;
      return true;
    }).toList();
  }

  /// Junta o lucro/estatísticas calculadas localmente (respeitam o filtro
  /// de período) com a banca por casa que vem do backend (sempre o
  /// histórico completo de depósitos — não faz sentido "filtrar por
  /// período" quanto você já depositou no total, é uma pergunta diferente
  /// de "quanto rendeu nesse período").
  List<ResumoPorCasa> _resumoPorCasaFiltrado(List<Aposta> apostasFiltradas) {
    final semFiltro = _periodo.ehTudo;
    if (semFiltro) {
      // sem filtro: usa direto o que o backend já manda, sem recalcular
      // nada — evita duplicar lógica e os bugs de sincronia que isso já
      // causou antes.
      return widget.resumoPorCasa;
    }

    // com filtro de período: o lucro/estatísticas seguem o filtro, mas a
    // banca (inicial/atual de cada casa) continua sendo sempre o total
    // histórico do backend — não tem como saber "quanto tinha na casa
    // naquele período específico", só faz sentido como valor de sempre.
    final local = calcularResumoPorCasaLocal(apostasFiltradas);
    final bancaPorNome = {for (final c in widget.resumoPorCasa) c.casa: c};

    return local.map((c) {
      final doBackend = bancaPorNome[c.casa];
      if (doBackend == null) return c;
      return ResumoPorCasa(
        casa: c.casa,
        totalApostas: c.totalApostas,
        totalApostado: c.totalApostado,
        lucroTotal: c.lucroTotal,
        taxaAcerto: c.taxaAcerto,
        oddMedia: c.oddMedia,
        roiApostado: c.roiApostado,
        bancaInicial: doBackend.bancaInicial,
        bancaAtual: doBackend.bancaAtual,
        roiBanca: doBackend.roiBanca,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final formatoMoeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final apostasFiltradas = _filtrarPorPeriodo();
    final resumoPeriodo = calcularResumoLocal(apostasFiltradas);
    final corLucroPeriodo = resumoPeriodo.lucroTotal >= 0 ? AppColors.green : AppColors.red;
    final eTudo = _periodo.ehTudo;

    // Banca do período = banca inicial (a configurada, ex: 2000) + lucro
    // do período. Assim cada mês "começa" da mesma banca e dá pra comparar.
    final bancaInicioPeriodo = widget.resumo.bancaInicial;
    final bancaFimPeriodo = bancaInicioPeriodo + resumoPeriodo.lucroTotal;
    final variacaoPct = bancaInicioPeriodo > 0 ? 100 * resumoPeriodo.lucroTotal / bancaInicioPeriodo : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.superficieAlta,
        borderRadius: BorderRadius.only(bottomLeft: Radius.circular(24), bottomRight: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eTudo ? 'Lucro desde o início' : 'Lucro no período',
                      style: const TextStyle(color: AppColors.textoSecundario, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${resumoPeriodo.lucroTotal >= 0 ? '+' : ''}${formatoMoeda.format(resumoPeriodo.lucroTotal)}',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: corLucroPeriodo),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: widget.onEditarBanca,
                icon: const Icon(Icons.settings_outlined, size: 20),
                color: AppColors.textoSecundario,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              // banca inicial → inicial + lucro do período escolhido
              Text(
                'Banca: ${formatoMoeda.format(bancaInicioPeriodo)} → ${formatoMoeda.format(bancaFimPeriodo)}',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              if (variacaoPct != null)
                Text(
                  '${variacaoPct >= 0 ? '+' : ''}${variacaoPct.toStringAsFixed(1).replaceAll('.', ',')}%',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: corLucroPeriodo),
                ),
              if (bancaInicioPeriodo > 0)
                Text(
                  '1% = ${formatoMoeda.format(bancaInicioPeriodo / 100)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textoSecundario),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SeletorPeriodo(selecionado: _periodo, onSelecionar: (p) => setState(() => _periodo = p)),
          const SizedBox(height: 10),
          EvolucaoBancaChart(pontos: construirEvolucaoLocal(apostasFiltradas, bancaInicioPeriodo)),
          const SizedBox(height: 16),
          EstatisticasGrid(resumo: resumoPeriodo),
          const SizedBox(height: 22),
          const Text('Lucro por dia', style: TextStyle(color: AppColors.textoSecundario, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          CalendarioLucro(pontos: widget.lucroPorDia, mesInicial: _periodo.mes),
          const SizedBox(height: 22),
          const Text('Lucro por mês', style: TextStyle(color: AppColors.textoSecundario, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          LucroMensalChart(apostas: apostasFiltradas),
          const SizedBox(height: 18),
          const Text('Resumo por casa', style: TextStyle(color: AppColors.textoSecundario, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ResumoCasasList(casas: _resumoPorCasaFiltrado(apostasFiltradas)),
          const SizedBox(height: 18),
          const Text('Resumo por tipster', style: TextStyle(color: AppColors.textoSecundario, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ResumoTipstersList(tipsters: calcularResumoPorTipsterLocal(apostasFiltradas)),
        ],
      ),
    );
  }
}
