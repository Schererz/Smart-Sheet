"""
Testes do leitor da 99play (app/casas_ocr/casa_99play.py) com blocos
SINTÉTICOS — imitam o que o OCR devolve, nas mesmas posições das prints
reais da tela de histórico (inclusive a odd riscada à esquerda da válida e
o ícone de status na margem). Não dependem de internet nem de imagens; os
dados das apostas abaixo são inventados.

Os testes com as SUAS prints reais ficam em test_ocr_casas.py
(veja tests/fixtures/LEIAME.md).

Rodar (de dentro de backend/):  python -m pytest tests -q
"""
from datetime import date

import pytest

from app.casas_ocr.casa_99play import ler_apostas
from app.schemas import BlocoOCR

HOJE = date(2026, 12, 19)  # as prints não têm ano: o leitor usa o ano de "hoje"
LARGURA, ALTURA_PRINT = 1080, 1900
ALTURA_CARTAO = 643

# (cartão como aparece na tela, o que o leitor deve devolver)
CARTOES = [
    (
        dict(selecao="Fulham (+1,5)", riscada="1.20", odd="1.50", mercado="Handicap",
             times="Fulham vs. Brentford  0:2", status="PERDIDA", valor="50,00", retorno="0,00",
             data="12/12 · 03:34 · ID 1111111111"),
        dict(descricao="Fulham (+1,5) - Handicap - Fulham vs. Brentford", odd=1.50, valor=50.0,
             retorno=75.0, resultado="red", data="2026-12-12"),
    ),
    (
        dict(selecao="Ryan Conwell (MIA) mais 9,5", riscada=None, odd="2.25", mercado="Pontos (incluindo Prorrogação)",
             times="Miami Heat vs. NY Knicks  120:111", status="GANHA", valor="23,00", retorno="51,75",
             data="11/12 · 22:10 · ID 2222222222"),
        dict(descricao="Ryan Conwell (MIA) mais 9,5 - Pontos (incluindo Prorrogação) - Miami Heat vs. NY Knicks",
             odd=2.25, valor=23.0, retorno=51.75, resultado="green", data="2026-12-11"),
    ),
    (
        dict(selecao="Mais de 2,5", riscada="1.55", odd="1.70", mercado="Total de Gols",
             times="Real Madrid vs. Osasuna  2:1", status="DEVOLVIDA", valor="32,00", retorno="32,00",
             data="13/12 · 15:00 · ID 3333333333"),
        dict(ignorada=True),
    ),
    (
        dict(selecao="Sim", riscada=None, odd="1.75", mercado="Ambas equipes marcam",
             times="Ipswich vs. Newcastle  1:3", status="ANULADA", valor="24,00", retorno="24,00",
             data="12/12 · 03:33 · ID 4444444444"),
        dict(ignorada=True),
    ),
]


def _bloco(texto, x, y, w, h=40):
    return BlocoOCR(texto=texto, x=x / LARGURA, y=y / ALTURA_PRINT, largura=w / LARGURA, altura=h / ALTURA_PRINT)


def _blocos_do_cartao(topo, c):
    """Blocos de UM cartão, nas posições (em px) medidas nas prints de 1080 px."""
    icone = {"PERDIDA": "X", "GANHA": "✓"}.get(c["status"], "—")
    blocos = [
        _bloco("Simples", 73, topo + 45, 145),
        _bloco(c["status"], 770, topo + 50, 120, 30),
        _bloco(icone, 75, topo + 175, 40),
        _bloco(c["selecao"], 148, topo + 172, 20 * len(c["selecao"])),
        _bloco(c["odd"], 921, topo + 172, 85),
        _bloco(c["mercado"], 148, topo + 230, 15 * len(c["mercado"]), 32),
        _bloco(c["times"], 148, topo + 280, 15 * len(c["times"]), 32),
        _bloco("Aposta", 73, topo + 390, 100, 30),
        _bloco("Retorno", 895, topo + 390, 112, 30),
        _bloco(f"{c['valor']} BRL", 73, topo + 440, 190),
        _bloco(f"{c['retorno']} BRL", 845, topo + 440, 160),
        _bloco(c["data"], 73, topo + 530, 440, 28),
    ]
    if c["riscada"]:
        blocos.append(_bloco(c["riscada"], 838, topo + 178, 66, 32))
    return blocos


def conferir(lidas, esperadas):
    """Compara o que o leitor devolveu com o gabarito (usado também em test_ocr_casas.py)."""
    assert len(lidas) == len(esperadas), [l.linhas for l in lidas]
    for lida, esperada in zip(lidas, esperadas):
        if esperada.get("ignorada"):
            assert lida.ignorada, lida.linhas
            continue
        assert not lida.ignorada
        assert lida.descricao == esperada["descricao"]
        assert lida.odd == pytest.approx(esperada["odd"])
        assert lida.valor == pytest.approx(esperada["valor"])
        assert lida.retorno_potencial == pytest.approx(esperada["retorno"])
        assert lida.resultado == esperada["resultado"]
        assert lida.data.isoformat() == esperada["data"]


def test_print_com_varias_apostas():
    blocos = []
    for n, (cartao, _) in enumerate(CARTOES):
        blocos += _blocos_do_cartao(40 + n * ALTURA_CARTAO, cartao)
    conferir(ler_apostas(blocos, HOJE), [e for _, e in CARTOES])


@pytest.mark.parametrize("n", range(len(CARTOES)))
def test_uma_aposta_por_imagem(n):
    cartao, esperado = CARTOES[n]
    conferir(ler_apostas(_blocos_do_cartao(5, cartao), HOJE), [esperado])


def test_odd_sem_riscada_e_odd_turbinada():
    """Com duas odds na linha vale a da direita (a não riscada); com uma só, ela mesma."""
    turbinada = ler_apostas(_blocos_do_cartao(5, CARTOES[0][0]), HOJE)[0]
    simples = ler_apostas(_blocos_do_cartao(5, CARTOES[1][0]), HOJE)[0]
    assert (turbinada.odd, simples.odd) == (1.50, 2.25)


def test_ocr_juntou_selecao_e_odds_num_bloco_so():
    """Se o OCR não separar as colunas, as odds do fim da linha ainda são
    reconhecidas — e vale a última (a não riscada)."""
    cartao, esperado = CARTOES[0]
    blocos = [b for b in _blocos_do_cartao(5, cartao) if b.texto not in {"Fulham (+1,5)", "1.20", "1.50", "X"}]
    blocos.append(_bloco("X Fulham (+1,5) 1-20 1.50", 75, 177, 930))
    conferir(ler_apostas(blocos, HOJE), [esperado])


def test_cartao_cortado_no_topo_e_descartado():
    """Pedaço de cartão sem o cabeçalho "Simples" (cortado no topo da print) não vira aposta."""
    cortado = [b for b in _blocos_do_cartao(5, CARTOES[1][0]) if b.texto not in {"Simples", "GANHA"}]
    assert ler_apostas(cortado, HOJE) == []
