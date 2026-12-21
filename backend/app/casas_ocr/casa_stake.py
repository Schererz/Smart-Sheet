"""
Leitura de prints da Stake — a tela "Minhas apostas", que mostra VÁRIAS
apostas por print, uma por cartão:

    (ícone) Modena Volley (-1.5)                    [Vitória]
            Handicap de sets
            Dom., 20 De Dez.  14:00
    (escudo) Modena Volley                              3
    (escudo) Power Volley Milano                        1
            ─────────────  Stake  ─────────────
            Probabilidades                           1,72
            Aposta                               R$53.00
            Pagamento                            R$91.16

Regras (as mesmas da 99play):
- descrição = seleção (linha em negrito) + mercado + "time 1 vs. time 2",
  sem placar;
- Vitória -> green, Derrota -> red; Reembolso/Anulada -> ignorada;
  sem etiqueta conhecida -> aberto;
- a data é a do jogo (é a única que a Stake mostra) e não traz ano: usa o
  ano atual;
- o cartão termina em "Pagamento". Pedaço de cartão cortado no topo da
  print (sem seleção/mercado antes da data) é descartado.

Os escudos dos times e o ícone do esporte ficam numa coluna à esquerda e às
vezes viram letras soltas no OCR: tudo que termina antes de COLUNA_TEXTO é
descartado (veja _texto_util). O placar fica numa coluna à direita (a partir
de COLUNA_PLACAR).
"""
import re
from datetime import date

from ..schemas import BlocoOCR
from .base import ApostaLida, Linha, montar_linhas

COLUNA_TEXTO = 0.145   # o texto começa em ~0.15 da largura; ícones/escudos acabam antes
COLUNA_PLACAR = 0.78   # placar (e etiqueta de status) ficam daqui pra direita

MESES = {"jan": 1, "fev": 2, "mar": 3, "abr": 4, "mai": 5, "jun": 6,
         "jul": 7, "ago": 8, "set": 9, "out": 10, "nov": 11, "dez": 12}
PADRAO_DATA = re.compile(r"\b(\d{1,2})\s+de\s+([a-zç]{3})", re.IGNORECASE)
PADRAO_ODD = re.compile(r"\d+[.,]\d{2}")
PADRAO_DINHEIRO = re.compile(r"R\s*\$\s*([\d.,]*\d)")
# sobras de ícone/seta ("◄", "→") nas pontas do texto
PADRAO_SIMBOLOS_NAS_PONTAS = re.compile(r"^[^\wÀ-ú(+\-]+|[^\wÀ-ú).]+$")


def _dinheiro(texto: str) -> float | None:
    """ "R$53.00" / "R$ 1,234.50" / "R$1.234,50" -> float. O separador decimal
    é o último ponto/vírgula seguido de exatamente 2 dígitos."""
    m = PADRAO_DINHEIRO.search(texto)
    if not m:
        return None
    s = m.group(1)
    decimal = re.search(r"[.,](\d{2})$", s)
    inteiro = re.sub(r"[.,]", "", s[: decimal.start()] if decimal else s)
    try:
        return float(f"{inteiro}.{decimal.group(1)}" if decimal else inteiro)
    except ValueError:
        return None


def _texto_util(linha: Linha, recuada: bool = True) -> str:
    """Texto da coluna do meio, sem placar/etiqueta (direita).

    Linhas RECUADAS (seleção e times) começam depois do ícone/escudo: blocos
    inteiros na coluna do ícone são descartados, e um bloco que começa nela
    traz o ícone grudado na 1ª palavra (ex: o ícone do vôlei lido como "T"
    em "TRR Vilsbiburg") — aí sai o 1º caractere (ou a palavra, se for um
    caractere só). Mercado e data começam mais à esquerda e ficam inteiros."""
    partes = []
    for b in linha.blocos:
        texto = b.texto.strip()
        if not texto or b.x >= COLUNA_PLACAR:
            continue
        if recuada:
            if b.x + b.largura <= COLUNA_TEXTO:
                continue
            if b.x < COLUNA_TEXTO - 0.02:
                primeira, _, resto = texto.partition(" ")
                texto = (primeira[1:] + " " + resto if len(primeira) > 1 else resto).strip()
        partes.append(texto)
    return PADRAO_SIMBOLOS_NAS_PONTAS.sub("", " ".join(partes)).strip()


def _status(linha: Linha) -> str | None:
    direita = [b.texto.strip() for b in linha.blocos if b.x >= COLUNA_PLACAR and b.texto.strip()]
    return direita[-1].split()[0].upper() if direita else None


def _rotulo(linha: Linha, nome: str) -> bool:
    return bool(re.match(rf"^\W*{nome}\b", linha.texto, re.IGNORECASE))


def _ler_cartao(linhas: list[Linha], hoje: date) -> ApostaLida | None:
    idx_data = next((i for i, l in enumerate(linhas) if PADRAO_DATA.search(l.texto)), None)
    if idx_data is None or idx_data < 2:
        return None  # cortado no topo: sem seleção e mercado

    aposta = ApostaLida(linhas=[l.texto for l in linhas])

    # cabeçalho = a linha da seleção, que tem a etiqueta de status à direita;
    # sem etiqueta, assume a linha que vem 2 antes da data
    idx_cab = next((i for i in range(idx_data - 1, -1, -1) if _status(linhas[i])), idx_data - 2)
    aposta.selecao = _texto_util(linhas[idx_cab]) or None
    aposta.status = _status(linhas[idx_cab])
    aposta.mercado = " ".join(_texto_util(l, recuada=False) for l in linhas[idx_cab + 1:idx_data]).strip() or None

    m = PADRAO_DATA.search(linhas[idx_data].texto)
    mes = MESES.get(m.group(2).lower())
    if mes:
        try:
            aposta.data = date(hoje.year, mes, int(m.group(1)))
        except ValueError:
            pass

    times = []
    for linha in linhas[idx_data + 1:]:
        if _rotulo(linha, "Stake") or _rotulo(linha, "Probabilidades"):
            break
        nome = _texto_util(linha)
        if nome:
            times.append(nome)
    if times:
        aposta.times = " vs. ".join(times[:2])

    for linha in linhas[idx_data + 1:]:
        if _rotulo(linha, "Probabilidades"):
            odds = PADRAO_ODD.findall(" ".join(b.texto for b in linha.blocos if b.x >= 0.5))
            aposta.odd = float(odds[-1].replace(",", ".")) if odds else None
        elif _rotulo(linha, "Aposta"):
            aposta.valor = _dinheiro(linha.texto)
        elif _rotulo(linha, "Pagamento"):
            aposta.retorno = _dinheiro(linha.texto)
    return aposta


def ler_apostas(blocos: list[BlocoOCR], hoje: date | None = None) -> list[ApostaLida]:
    """Separa a print em cartões (cada um termina em "Pagamento") e lê cada
    um. O pedaço depois do último "Pagamento" (cartão cortado embaixo) ainda
    é lido: se faltar odd ou valor, sai como incompleto."""
    hoje = hoje or date.today()
    linhas = montar_linhas(blocos)
    fins = [i + 1 for i, l in enumerate(linhas) if _rotulo(l, "Pagamento")]
    if not fins or fins[-1] < len(linhas):
        fins.append(len(linhas))
    apostas, inicio = [], 0
    for fim in fins:
        cartao = _ler_cartao(linhas[inicio:fim], hoje)
        if cartao:
            apostas.append(cartao)
        inicio = fim
    return apostas
