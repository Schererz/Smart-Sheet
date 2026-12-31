"""
Leitura de prints da 99play e da Br365 — mesma plataforma, mesma tela de
histórico, que mostra VÁRIAS apostas por print, uma por cartão:

    Simples                              PERDIDA
    (x) Fulham (+1,5)                  1.20 1.50     <- 1.20 vem riscada
        Handicap
        Fulham vs. Brentford  0:2
    Aposta                               Retorno
    50,00 BRL                           0,00 BRL
    12/12 · 03:34 · ID 5770348979

Na Br365 o cabeçalho vem com o valor e um botão ("50,00 Simples  GANHA
Compartilhar"); aposta em aberto não tem etiqueta, mostra "Retorno
potencial", a hora do jogo no lugar do placar ("Hoje 21:00", "Amanhã
00:30") e às vezes um botão "Cashout 42,56 BRL" antes da data.

Regras (combinadas com o usuário):
- descrição = seleção (linha em negrito) + mercado + times, sem o placar;
- odd = a que NÃO está riscada. Quando a casa turbina, a riscada (antiga)
  vem à esquerda e a nova à direita — então vale sempre a mais à direita;
- GANHA -> green, PERDIDA -> red; DEVOLVIDA/ANULADA -> ignorada;
  qualquer outra etiqueta (ex: em aberto) -> aberto;
- a data não traz ano: usa o ano de hoje (ou o anterior, se cair no futuro).

Funciona com os blocos vindos tanto da Cloud Vision (web) quanto do ML Kit
(celular): primeiro remonta as LINHAS da tela pela posição vertical dos
blocos, e dentro de cada linha usa a posição horizontal (esquerda/direita).
"""
import re
from datetime import date

from ..schemas import BlocoOCR
from .base import ApostaLida, Linha, data_sem_ano, montar_linhas, num


# Tipos de bilhete que abrem um cartão. A 99play mostra "Simples"; os
# outros estão aqui pra um cartão de múltipla não ser engolido pelo
# anterior (mesmo que, por enquanto, só leiamos a seleção principal).
PADRAO_CABECALHO = re.compile(r"^(?:[\d.,]+\s+)?(Simples|Dupla|Tripla|M[úu]ltipla|Combinada)\b", re.IGNORECASE)
# botões do cabeçalho que não são etiqueta de status
BOTOES_CABECALHO = {"COMPARTILHAR"}
PADRAO_ODD = re.compile(r"\d+[.,]\d{2}")
# odd riscada que o OCR às vezes lê torto ("1-20", "1:20", "+.20")
PADRAO_ODD_TORTA = re.compile(r"^[\d+\-]{0,2}[.,:\-]\d{2}$")
PADRAO_DINHEIRO = re.compile(r"(\d{1,3}(?:\.\d{3})*,\d{2})")
PADRAO_DATA = re.compile(r"(\d{1,2})\s*/\s*(\d{1,2})")
PADRAO_PLACAR_NO_FIM = re.compile(r"\s+\d+\s*[:x]\s*\d+\s*$")
# aposta em aberto: hora do jogo no lugar do placar; ao vivo: "● 0:0"
PADRAO_HORA_DO_JOGO_NO_FIM = re.compile(r"\s+(?:Hoje|Amanh[ãa]|Ontem)\b.*$", re.IGNORECASE)
PADRAO_SIMBOLOS_NO_FIM = re.compile(r"[\s●•·]+$")
PADRAO_VS = re.compile(r"\bvs\.?(\s|$)", re.IGNORECASE)
# o ícone de status (X vermelho / check azul / traço cinza) fica na margem
# esquerda e às vezes vira um caractere solto no OCR
MARGEM_ICONE = 0.12
COLUNA_DIREITA = 0.55


def _separar_selecao_e_odd(linha: Linha) -> tuple[str | None, float | None]:
    """Na linha da seleção, a odd fica à direita. Se houver duas (riscada +
    turbinada), a válida é a mais à direita."""
    texto_direita = " ".join(b.texto for b in linha.direita(COLUNA_DIREITA))
    odds = PADRAO_ODD.findall(texto_direita)
    esquerda = [b for b in linha.esquerda(COLUNA_DIREITA) if b.x + b.largura >= MARGEM_ICONE]
    texto_esquerda = " ".join(b.texto.strip() for b in esquerda).strip()

    if not odds:
        # sem separação por coluna (OCR juntou tudo num bloco só): tira as
        # odds do FIM do texto da linha
        tokens = linha.texto.split()
        while tokens and (PADRAO_ODD.fullmatch(tokens[-1]) or PADRAO_ODD_TORTA.match(tokens[-1])):
            if PADRAO_ODD.fullmatch(tokens[-1]):
                odds.insert(0, tokens[-1])
            tokens.pop()
        texto_esquerda = " ".join(tokens)

    texto_esquerda = re.sub(r"^\W{1,2}\s+", "", texto_esquerda)  # resto do ícone
    texto_esquerda = re.sub(r"^[xX©®@Oo]\s+(?=[A-ZÀ-Ú0-9])", "", texto_esquerda)
    odd = num(odds[-1]) if odds else None
    return (texto_esquerda or None), odd


def _ler_cartao(linhas: list[Linha], hoje: date) -> ApostaLida:
    aposta = ApostaLida(linhas=[l.texto for l in linhas])

    cabecalho = linhas[0]
    etiquetas = [p.upper() for p in PADRAO_CABECALHO.sub("", cabecalho.texto).split()
                 if p.upper() not in BOTOES_CABECALHO]
    if etiquetas:
        aposta.status = etiquetas[0]

    # rótulos "Aposta ... Retorno": tudo entre o cabeçalho e eles é a seleção
    idx_rotulos = next(
        (i for i, l in enumerate(linhas) if re.match(r"^Aposta\b", l.texto, re.IGNORECASE) or
         re.search(r"\bRetorno\b", l.texto, re.IGNORECASE)),
        None,
    )
    corpo = linhas[1:idx_rotulos] if idx_rotulos is not None else linhas[1:]

    if corpo:
        aposta.selecao, aposta.odd = _separar_selecao_e_odd(corpo[0])
        mercado = []
        for linha in corpo[1:]:
            if PADRAO_VS.search(linha.texto):
                times = PADRAO_HORA_DO_JOGO_NO_FIM.sub("", linha.texto)
                times = PADRAO_PLACAR_NO_FIM.sub("", times)
                aposta.times = PADRAO_SIMBOLOS_NO_FIM.sub("", times).strip()
                break
            mercado.append(linha.texto)
        aposta.mercado = " ".join(mercado).strip() or None

    if idx_rotulos is not None:
        for linha in linhas[idx_rotulos + 1:]:
            valores = PADRAO_DINHEIRO.findall(linha.texto)
            if valores and aposta.valor is None:
                aposta.valor = num(valores[0])
                if len(valores) > 1:
                    aposta.retorno = num(valores[-1])
                continue
            m = PADRAO_DATA.search(linha.texto)
            if m and aposta.data is None:
                aposta.data = data_sem_ano(int(m.group(1)), int(m.group(2)), hoje)
    return aposta


def ler_apostas(blocos: list[BlocoOCR], hoje: date | None = None) -> list[ApostaLida]:
    """Separa a print em cartões (cada um começa num "Simples") e lê cada
    um. Pedaços antes do primeiro cabeçalho (cartão cortado no topo da
    print) são descartados."""
    hoje = hoje or date.today()
    linhas = montar_linhas(blocos)
    inicios = [i for i, l in enumerate(linhas) if PADRAO_CABECALHO.match(l.texto)]
    apostas = []
    for n, inicio in enumerate(inicios):
        fim = inicios[n + 1] if n + 1 < len(inicios) else len(linhas)
        apostas.append(_ler_cartao(linhas[inicio:fim], hoje))
    return apostas
