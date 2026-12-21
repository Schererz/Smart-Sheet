"""
Testes do leitor da Stake (app/casas_ocr/casa_stake.py) com blocos
SINTÉTICOS, nas posições medidas nas prints reais da tela "Minhas apostas"
(1080 px de largura). Os dados das apostas são inventados.

Os testes com prints reais ficam em test_ocr_casas.py.
"""
from datetime import date

import pytest

from app.casas_ocr.casa_stake import ler_apostas
from app.schemas import BlocoOCR
from test_ocr_99play import conferir

HOJE = date(2026, 12, 19)
LARGURA, ALTURA_PRINT = 1080, 1650
ALTURA_CARTAO = 835

CARTOES = [
    (
        dict(selecao="Modena Volley (-1.5)", status="Vitória", mercado="Handicap de sets",
             data="Dom., 20 De Dez. 14:00", time1="Modena Volley", time2="Power Volley Milano",
             placar=("3", "1"), odd="1,72", valor="R$53.00", pagamento="R$91.16"),
        dict(descricao="Modena Volley (-1.5) - Handicap de sets - Modena Volley vs. Power Volley Milano",
             odd=1.72, valor=53.0, retorno=91.16, resultado="green", data="2026-12-20"),
    ),
    (
        dict(selecao="menos de 3.5", status="Derrota", mercado="Total sets",
             data="Sáb., 19 De Dez. 01:05", time1="Toray Arrows", time2="Blue Cats",
             placar=("3", "2"), odd="2,75", valor="R$1,021.00", pagamento="R$0.00"),
        dict(descricao="menos de 3.5 - Total sets - Toray Arrows vs. Blue Cats",
             odd=2.75, valor=1021.0, retorno=2807.75, resultado="red", data="2026-12-19"),
    ),
    (
        dict(selecao="Aras Kargo", status="Reembolso", mercado="Vencedor",
             data="Dom., 20 De Dez. 10:00", time1="Zeren Spor", time2="Aras Kargo",
             placar=("0", "0"), odd="1,64", valor="R$40.00", pagamento="R$40.00"),
        dict(ignorada=True),
    ),
]


def _bloco(texto, x, y, w, h=34):
    return BlocoOCR(texto=texto, x=x / LARGURA, y=y / ALTURA_PRINT, largura=w / LARGURA, altura=h / ALTURA_PRINT)


def _blocos_do_cartao(topo, c, icone="", escudos=("", "")):
    blocos = [
        _bloco(c["selecao"], 162, topo + 52, 20 * len(c["selecao"])),
        _bloco(c["status"], 885, topo + 55, 100, 22),
        _bloco(c["mercado"], 92, topo + 125, 18 * len(c["mercado"])),
        _bloco(c["data"], 92, topo + 215, 430),
        _bloco(c["time1"], 162, topo + 287, 20 * len(c["time1"])),
        _bloco(c["placar"][0], 950, topo + 290, 22),
        _bloco(c["time2"], 162, topo + 360, 20 * len(c["time2"])),
        _bloco(c["placar"][1], 950, topo + 362, 22),
        _bloco("Stake", 465, topo + 470, 150, 60),
        _bloco("Probabilidades", 92, topo + 597, 265),
        _bloco(c["odd"], 910, topo + 597, 80),
        _bloco("Aposta", 92, topo + 660, 125),
        _bloco(c["valor"], 775, topo + 660, 155),
        _bloco("Pagamento", 92, topo + 720, 200),
        _bloco(c["pagamento"], 775, topo + 720, 155),
    ]
    if icone:
        blocos.append(_bloco(icone, 95, topo + 52, 45))
    for escudo, y in zip(escudos, (287, 360)):
        if escudo:
            blocos.append(_bloco(escudo, 98, topo + y + 10, 38, 10))
    return blocos


def test_print_com_varias_apostas():
    blocos = []
    for n, (cartao, _) in enumerate(CARTOES):
        blocos += _blocos_do_cartao(10 + n * ALTURA_CARTAO, cartao)
    conferir(ler_apostas(blocos, HOJE), [e for _, e in CARTOES])


@pytest.mark.parametrize("n", range(len(CARTOES)))
def test_uma_aposta_por_imagem(n):
    cartao, esperado = CARTOES[n]
    conferir(ler_apostas(_blocos_do_cartao(10, cartao), HOJE), [esperado])


def test_icones_e_escudos_lidos_como_letras_sao_descartados():
    cartao, esperado = CARTOES[0]
    blocos = _blocos_do_cartao(10, cartao, icone="W", escudos=("MV", "POWER"))
    conferir(ler_apostas(blocos, HOJE), [esperado])


def test_icone_grudado_na_selecao():
    """A Vision às vezes lê o ícone do esporte como uma letra grudada na 1ª
    palavra da seleção ("TRR Vilsbiburg"): o bloco começa na coluna do ícone."""
    cartao, esperado = CARTOES[0]
    blocos = [b for b in _blocos_do_cartao(10, cartao) if b.texto != cartao["selecao"]]
    blocos.append(_bloco("TModena Volley (-1.5)", 95, 62, 420))
    conferir(ler_apostas(blocos, HOJE), [esperado])


def test_cartao_cortado_no_topo_e_descartado():
    """Sobrou só o rodapé do cartão de cima (sem seleção/mercado/data)."""
    cartao, esperado = CARTOES[1]
    de_cima = [b for b in _blocos_do_cartao(-600, CARTOES[0][0]) if b.y >= 0]
    blocos = de_cima + _blocos_do_cartao(300, cartao)
    conferir(ler_apostas(blocos, HOJE), [esperado])


def test_cartao_cortado_embaixo_sai_incompleto():
    """Cartão de baixo cortado antes da odd/valor: é lido, mas sai incompleto."""
    cheio = _blocos_do_cartao(10, CARTOES[0][0])
    cortado = [b for b in _blocos_do_cartao(10 + ALTURA_CARTAO, CARTOES[1][0]) if b.y < 1300 / ALTURA_PRINT]
    lidas = ler_apostas(cheio + cortado, HOJE)
    assert len(lidas) == 2
    assert lidas[0].completa and not lidas[1].completa
