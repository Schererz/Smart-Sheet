import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/movimentacao.dart';
import '../theme/app_theme.dart';

/// Paleta das fatias — repete se tiver mais casas que cores.
const _cores = [
  AppColors.destaque,
  Color(0xFF2FB67C), // verde
  Color(0xFFE0A64B), // amarelo/laranja
  Color(0xFF7C6FE0), // roxo
  Color(0xFF4BC0E0), // azul claro
  Color(0xFFE06FB0), // rosa
  Color(0xFFB0C04B), // oliva
];
const _corBanco = Color(0xFF8A94A6);

/// "Onde está sua banca": o total, de onde ele vem, e a divisão entre o
/// banco e cada casa — tudo como fatia da MESMA banca, então as
/// porcentagens somam 100%. Tocar numa casa abre o "Ajustar saldo".
class BarraBancaLocalizacao extends StatelessWidget {
  final BancaPorLocalizacao dados;
  final void Function(ItemBancaLocalizacao casa)? onAjustar;

  const BarraBancaLocalizacao({super.key, required this.dados, this.onAjustar});

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final total = dados.total;

    final linhas = <_Fatia>[
      for (var i = 0; i < dados.casas.length; i++)
        _Fatia(nome: dados.casas[i].casa, valor: dados.casas[i].valor, cor: _cores[i % _cores.length], casa: dados.casas[i]),
      _Fatia(nome: 'No banco', valor: dados.banco, cor: _corBanco),
    ];
    final positivas = linhas.where((f) => f.valor > 0).toList();
    final somaPositivas = positivas.fold<double>(0, (s, f) => s + f.valor);
    final temNegativo = linhas.any((f) => f.valor < -0.005);

    String pct(double v) => total.abs() < 0.01 ? '—' : '${(100 * v / total).toStringAsFixed(1).replaceAll('.', ',')}%';

    final composicao = [
      'inicial ${moeda.format(dados.bancaInicial)}',
      '${dados.lucroTotal >= 0 ? '+' : '−'} lucro ${moeda.format(dados.lucroTotal.abs())}',
      if (dados.aportes > 0) '+ aportes ${moeda.format(dados.aportes)}',
      if (dados.retiradas > 0) '− retiradas ${moeda.format(dados.retiradas)}',
    ].join('  ');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.superficie, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Onde está sua banca', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
          const SizedBox(height: 6),
          Text(moeda.format(total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
          Text(composicao, style: const TextStyle(fontSize: 11.5, color: AppColors.textoSecundario)),
          const SizedBox(height: 14),
          if (somaPositivas > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 14,
                child: Row(
                  children: positivas
                      .map((f) => Expanded(
                            flex: (f.valor / somaPositivas * 1000).round().clamp(1, 1000),
                            child: Container(color: f.cor),
                          ))
                      .toList(),
                ),
              ),
            ),
          if (temNegativo)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.red.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8)),
              child: const Text(
                'Saldo negativo = lançamento faltando (depósito antigo sem registrar, por exemplo). '
                'Toque na casa e use "Ajustar saldo" com o valor real que aparece nela.',
                style: TextStyle(fontSize: 11.5, color: AppColors.textoSecundario),
              ),
            ),
          const SizedBox(height: 8),
          for (final f in linhas)
            InkWell(
              onTap: f.casa != null && onAjustar != null ? () => onAjustar!(f.casa!) : null,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: f.valor > 0 ? f.cor : AppColors.borda, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.nome, style: TextStyle(fontSize: 13, fontWeight: f.casa == null ? FontWeight.w700 : FontWeight.w500)),
                          if (f.casa != null && f.casa!.ajustes.abs() >= 0.01)
                            Text(
                              'ajustes: ${f.casa!.ajustes > 0 ? '+' : ''}${moeda.format(f.casa!.ajustes)}',
                              style: const TextStyle(fontSize: 11, color: AppColors.textoSecundario),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      moeda.format(f.valor),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: f.valor < -0.005 ? AppColors.red : null),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(pct(f.valor),
                          textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: AppColors.textoSecundario)),
                    ),
                    SizedBox(
                      width: 22,
                      child: f.casa != null && onAjustar != null
                          ? const Icon(Icons.tune_rounded, size: 15, color: AppColors.textoSecundario)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 18),
          Row(
            children: [
              const Expanded(child: Text('Total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
              Text(moeda.format(total), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(width: 56, child: Text('100%', textAlign: TextAlign.right, style: TextStyle(fontSize: 12))),
              const SizedBox(width: 22),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fatia {
  final String nome;
  final double valor;
  final Color cor;
  final ItemBancaLocalizacao? casa; // null = banco

  _Fatia({required this.nome, required this.valor, required this.cor, this.casa});
}
