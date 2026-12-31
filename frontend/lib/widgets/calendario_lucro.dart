import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/casa.dart';
import '../theme/app_theme.dart';

const _nomesMeses = [
  'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
  'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
];
const _diasSemana = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];

/// Lucro por dia num calendário: cada dia é um quadradinho com o lucro em
/// verde ou vermelho (mais forte quanto maior o valor). As setas trocam o
/// mês; tocar num dia mostra o valor exato e quantas apostas.
class CalendarioLucro extends StatefulWidget {
  final List<PontoLucroDia> pontos;

  /// Mês a mostrar (ex: quando o filtro do dashboard é um mês). Null = o
  /// mês mais recente com aposta.
  final DateTime? mesInicial;

  const CalendarioLucro({super.key, required this.pontos, this.mesInicial});

  @override
  State<CalendarioLucro> createState() => _CalendarioLucroState();
}

class _CalendarioLucroState extends State<CalendarioLucro> {
  late DateTime _mes;

  @override
  void initState() {
    super.initState();
    _mes = _mesPadrao();
  }

  @override
  void didUpdateWidget(CalendarioLucro antigo) {
    super.didUpdateWidget(antigo);
    if (widget.mesInicial != antigo.mesInicial && widget.mesInicial != null) {
      _mes = DateTime(widget.mesInicial!.year, widget.mesInicial!.month);
    }
  }

  DateTime _mesPadrao() {
    final base = widget.mesInicial ?? (widget.pontos.isNotEmpty ? widget.pontos.last.data : DateTime.now());
    return DateTime(base.year, base.month);
  }

  static String _compacto(double v) {
    final sinal = v > 0 ? '+' : (v < 0 ? '−' : '');
    final a = v.abs();
    if (a >= 1000) return '$sinal${(a / 1000).toStringAsFixed(1).replaceAll('.', ',')}k';
    return '$sinal${a.round()}';
  }

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final doMes = {
      for (final p in widget.pontos)
        if (p.data.year == _mes.year && p.data.month == _mes.month) p.data.day: p,
    };
    final totalMes = doMes.values.fold<double>(0, (s, p) => s + p.lucro);
    final maiorAbs = doMes.values.fold<double>(0, (m, p) => p.lucro.abs() > m ? p.lucro.abs() : m);
    final diasNoMes = DateTime(_mes.year, _mes.month + 1, 0).day;
    final vazios = DateTime(_mes.year, _mes.month, 1).weekday % 7; // domingo na 1ª coluna
    final hoje = DateTime.now();
    final diasPositivos = doMes.values.where((p) => p.lucro > 0).length;
    final diasNegativos = doMes.values.where((p) => p.lucro < 0).length;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Column(
                  children: [
                    Text('${_nomesMeses[_mes.month - 1]} ${_mes.year}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    if (doMes.isNotEmpty)
                      Text(
                        '${totalMes >= 0 ? '+' : ''}${moeda.format(totalMes)}  ·  $diasPositivos ▲  $diasNegativos ▼',
                        style: TextStyle(fontSize: 12, color: totalMes >= 0 ? AppColors.green : AppColors.red),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final d in _diasSemana)
                Expanded(
                  child: Center(
                    child: Text(d, style: const TextStyle(fontSize: 11, color: AppColors.textoSecundario)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 0.85,
            children: [
              for (var i = 0; i < vazios; i++) const SizedBox.shrink(),
              for (var dia = 1; dia <= diasNoMes; dia++)
                _Dia(
                  dia: dia,
                  ponto: doMes[dia],
                  intensidade: doMes[dia] != null && maiorAbs > 0 ? doMes[dia]!.lucro.abs() / maiorAbs : 0,
                  ehHoje: hoje.year == _mes.year && hoje.month == _mes.month && hoje.day == dia,
                  textoValor: doMes[dia] != null ? _compacto(doMes[dia]!.lucro) : null,
                  dica: doMes[dia] != null
                      ? '${dia.toString().padLeft(2, '0')}/${_mes.month.toString().padLeft(2, '0')} · '
                          '${doMes[dia]!.totalApostas == 1 ? '1 aposta' : '${doMes[dia]!.totalApostas} apostas'} · '
                          '${moeda.format(doMes[dia]!.lucro)}'
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Dia extends StatelessWidget {
  final int dia;
  final PontoLucroDia? ponto;
  final double intensidade; // 0..1, pelo maior valor do mês
  final bool ehHoje;
  final String? textoValor;
  final String? dica;

  const _Dia({
    required this.dia,
    required this.ponto,
    required this.intensidade,
    required this.ehHoje,
    this.textoValor,
    this.dica,
  });

  @override
  Widget build(BuildContext context) {
    final p = ponto;
    final cor = p == null ? null : (p.lucro >= 0 ? AppColors.green : AppColors.red);
    final quadrado = Container(
      decoration: BoxDecoration(
        color: cor == null ? AppColors.superficieAlta : cor.withValues(alpha: 0.12 + 0.30 * intensidade),
        borderRadius: BorderRadius.circular(8),
        border: ehHoje ? Border.all(color: AppColors.destaque, width: 1.5) : null,
      ),
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$dia', style: const TextStyle(fontSize: 10.5, color: AppColors.textoSecundario)),
          const Spacer(),
          if (textoValor != null)
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(textoValor!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cor)),
              ),
            ),
          const Spacer(),
        ],
      ),
    );
    if (dica == null) return quadrado;
    return Tooltip(message: dica!, triggerMode: TooltipTriggerMode.tap, child: quadrado);
  }
}
