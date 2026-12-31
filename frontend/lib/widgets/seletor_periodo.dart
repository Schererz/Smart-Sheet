import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/app_theme.dart';

/// Períodos "rolantes" (contados de hoje pra trás) e o "Tudo". Os meses do
/// calendário (DEZ, NOV, OUT...) e o intervalo personalizado (📅) ficam em
/// PeriodoSelecionado.
enum PeriodoFiltro { dia1, semana1, mes1, tudo }

extension PeriodoFiltroRotulo on PeriodoFiltro {
  String get rotulo => switch (this) {
        PeriodoFiltro.dia1 => '1D',
        PeriodoFiltro.semana1 => '1S',
        PeriodoFiltro.mes1 => '1M',
        PeriodoFiltro.tudo => 'Tudo',
      };

  DateTime? dataDeCorte() {
    final hoje = DateTime.now();
    return switch (this) {
      PeriodoFiltro.dia1 => hoje.subtract(const Duration(days: 1)),
      PeriodoFiltro.semana1 => hoje.subtract(const Duration(days: 7)),
      PeriodoFiltro.mes1 => hoje.subtract(const Duration(days: 30)),
      PeriodoFiltro.tudo => null,
    };
  }
}

const _mesesAbreviados = ['JAN', 'FEV', 'MAR', 'ABR', 'MAI', 'JUN', 'JUL', 'AGO', 'SET', 'OUT', 'NOV', 'DEZ'];

/// Quantos meses do calendário aparecem como atalho (o atual e os anteriores).
const quantidadeMesesAtalho = 3;

/// Os meses que viram atalho: o atual e os 2 anteriores (ex: DEZ, NOV, OUT).
List<DateTime> mesesAtalho([DateTime? referencia]) {
  final r = referencia ?? DateTime.now();
  return [for (var i = 0; i < quantidadeMesesAtalho; i++) DateTime(r.year, r.month - i)];
}

class PeriodoSelecionado {
  final PeriodoFiltro? preset; // 1D/1S/1M/Tudo
  final DateTime? mes; // um mês do calendário (dia 1 dele)
  final DateTimeRange? personalizado; // escolhido no 📅

  const PeriodoSelecionado.preset(PeriodoFiltro this.preset)
      : mes = null,
        personalizado = null;
  PeriodoSelecionado.doMes(DateTime qualquerDiaDoMes)
      : preset = null,
        mes = DateTime(qualquerDiaDoMes.year, qualquerDiaDoMes.month),
        personalizado = null;
  const PeriodoSelecionado.range(DateTimeRange intervalo)
      : preset = null,
        mes = null,
        personalizado = intervalo;

  static const tudo = PeriodoSelecionado.preset(PeriodoFiltro.tudo);

  bool get ehPersonalizado => personalizado != null;
  bool get ehMes => mes != null;
  bool get ehTudo => preset == PeriodoFiltro.tudo;

  /// Data de início do filtro (inclusive). Null = sem limite inferior.
  DateTime? get inicio {
    if (personalizado != null) {
      final i = personalizado!.start;
      return DateTime(i.year, i.month, i.day);
    }
    if (mes != null) return mes;
    return preset?.dataDeCorte();
  }

  /// Fim do filtro (inclusive). Null = até hoje.
  DateTime? get fim {
    if (personalizado != null) {
      final f = personalizado!.end;
      return DateTime(f.year, f.month, f.day, 23, 59, 59);
    }
    if (mes != null) return DateTime(mes!.year, mes!.month + 1, 0, 23, 59, 59);
    return null;
  }

  String get rotulo {
    if (personalizado != null) {
      final formato = DateFormat('dd/MM');
      return '${formato.format(personalizado!.start)} - ${formato.format(personalizado!.end)}';
    }
    if (mes != null) return rotuloMes(mes!);
    return preset!.rotulo;
  }

  /// "DEZ"; meses de outro ano levam o ano junto ("DEZ/26").
  static String rotuloMes(DateTime mes) {
    final nome = _mesesAbreviados[mes.month - 1];
    return mes.year == DateTime.now().year ? nome : '$nome/${mes.year % 100}';
  }

  @override
  bool operator ==(Object other) =>
      other is PeriodoSelecionado &&
      other.preset == preset &&
      other.mes == mes &&
      other.personalizado?.start == personalizado?.start &&
      other.personalizado?.end == personalizado?.end;

  @override
  int get hashCode => Object.hash(preset, mes, personalizado?.start, personalizado?.end);
}

/// 1D · 1S · 1M · DEZ · NOV · OUT · Tudo · 📅 — o mesmo seletor em todas as telas.
class SeletorPeriodo extends StatelessWidget {
  final PeriodoSelecionado selecionado;
  final ValueChanged<PeriodoSelecionado> onSelecionar;

  const SeletorPeriodo({super.key, required this.selecionado, required this.onSelecionar});

  Future<void> _escolherIntervalo(BuildContext context) async {
    final agora = DateTime.now();
    final intervalo = await showDateRangePicker(
      context: context,
      firstDate: DateTime(agora.year - 5),
      lastDate: agora,
      initialDateRange: selecionado.personalizado ??
          DateTimeRange(start: agora.subtract(const Duration(days: 30)), end: agora),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: AppColors.destaque,
                onPrimary: Colors.white,
                surface: AppColors.superficieAlta,
              ),
        ),
        child: child!,
      ),
    );
    if (intervalo != null) {
      onSelecionar(PeriodoSelecionado.range(intervalo));
    }
  }

  Widget _chip(PeriodoSelecionado periodo) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: _Chip(
          rotulo: periodo.rotulo,
          ativo: periodo == selecionado,
          onTap: () => onSelecionar(periodo),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final p in [PeriodoFiltro.dia1, PeriodoFiltro.semana1, PeriodoFiltro.mes1])
            _chip(PeriodoSelecionado.preset(p)),
          for (final m in mesesAtalho()) _chip(PeriodoSelecionado.doMes(m)),
          _chip(PeriodoSelecionado.tudo),
          _Chip(
            rotulo: selecionado.ehPersonalizado ? selecionado.rotulo : '📅',
            ativo: selecionado.ehPersonalizado,
            onTap: () => _escolherIntervalo(context),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String rotulo;
  final bool ativo;
  final VoidCallback onTap;

  const _Chip({required this.rotulo, required this.ativo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: ativo ? AppColors.destaque.withValues(alpha: 0.18) : AppColors.superficie,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ativo ? AppColors.destaque.withValues(alpha: 0.6) : AppColors.borda),
        ),
        child: Text(
          rotulo,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: ativo ? AppColors.destaque : AppColors.textoSecundario,
          ),
        ),
      ),
    );
  }
}
