"""
Leitores de print por casa de apostas — tudo que é regra de OCR fica aqui.

    casas_ocr/
        __init__.py     <- este arquivo: o REGISTRO (qual casa usa qual leitor)
        base.py         <- peças comuns: Linha, ApostaLida, montar_linhas...
        uma_aposta.py   <- leitores de print com UMA aposta (Betano, Bet365...)
        casa_99play.py  <- leitor da tela de histórico da 99play e da Br365 (várias por print)
        casa_stake.py   <- leitor da tela "Minhas apostas" da Stake (várias por print)

Como adicionar uma casa nova com VÁRIAS apostas por print:

1. Crie `casa_<nome>.py` com uma função
   `ler_apostas(blocos, hoje=None) -> list[ApostaLida]` (veja casa_99play.py;
   em geral é: `montar_linhas`, separar os cartões, ler cada um).
2. Registre aqui em LEITORES_DE_VARIAS: "<nome normalizado>": casa_<nome>.ler_apostas
   (a chave é comparada com o nome da casa só com letras/números minúsculos,
   e basta estar contida nele: "99play" pega "99Play", "99 Play"...).
3. Treine com as suas prints: veja backend/tests/fixtures/LEIAME.md.

Casa com UMA aposta por print: parser em uma_aposta.py + PARSERS_POR_CASA de lá.
"""
from datetime import date
from typing import Callable

from ..schemas import BlocoOCR, RascunhoAposta
from . import casa_99play, casa_stake, uma_aposta
from .base import ApostaLida, normalizar_nome_casa

LeitorDeVarias = Callable[[list[BlocoOCR], date | None], list[ApostaLida]]

LEITORES_DE_VARIAS: dict[str, LeitorDeVarias] = {
    "99play": casa_99play.ler_apostas,
    "br365": casa_99play.ler_apostas,  # mesma plataforma da 99play
    "stake": casa_stake.ler_apostas,
}


def leitor_de_varias(casa: str) -> LeitorDeVarias | None:
    """Leitor de várias apostas por print da casa, ou None se ela não tem."""
    chave = normalizar_nome_casa(casa)
    return next((leitor for k, leitor in LEITORES_DE_VARIAS.items() if k in chave), None)


def analisar_uma_aposta(casa: str, blocos: list[BlocoOCR]) -> RascunhoAposta:
    return uma_aposta.analisar(casa, blocos)
