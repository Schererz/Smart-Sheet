"""
Peças comuns aos leitores de print de várias apostas (casa_*.py).
"""
import re
from dataclasses import dataclass, field
from datetime import date, timedelta

from ..schemas import BlocoOCR

# Etiquetas de status (em maiúsculas). Casa nova com outra palavra: acrescente aqui.
STATUS_IGNORADOS = {"DEVOLVIDA", "DEVOLVIDO", "ANULADA", "ANULADO", "CANCELADA", "CANCELADO", "REEMBOLSADA", "REEMBOLSO", "REEMBOLSADO"}
STATUS_GREEN = {"GANHA", "GANHO", "VENCEDORA", "VITÓRIA", "VITORIA"}
STATUS_RED = {"PERDIDA", "PERDIDO", "DERROTA"}


@dataclass
class Linha:
    blocos: list[BlocoOCR]

    @property
    def texto(self) -> str:
        return " ".join(b.texto.strip() for b in self.blocos if b.texto.strip())

    def esquerda(self, corte: float = 0.5) -> list[BlocoOCR]:
        """Blocos que começam antes de `corte` (fração da largura da tela)."""
        return [b for b in self.blocos if b.x < corte]

    def direita(self, corte: float = 0.5) -> list[BlocoOCR]:
        return [b for b in self.blocos if b.x >= corte]


@dataclass
class ApostaLida:
    """Uma aposta lida de um cartão da print (o que todo leitor devolve)."""
    selecao: str | None = None
    mercado: str | None = None
    times: str | None = None
    odd: float | None = None
    valor: float | None = None
    retorno: float | None = None
    status: str | None = None  # texto da etiqueta, ex "GANHA"
    data: date | None = None
    linhas: list[str] = field(default_factory=list)

    @property
    def ignorada(self) -> bool:
        return (self.status or "").upper() in STATUS_IGNORADOS

    @property
    def completa(self) -> bool:
        return self.odd is not None and self.valor is not None

    @property
    def resultado(self) -> str:
        s = (self.status or "").upper()
        if s in STATUS_GREEN:
            return "green"
        if s in STATUS_RED:
            return "red"
        return "aberto"

    @property
    def descricao(self) -> str | None:
        partes = [p for p in (self.selecao, self.mercado, self.times) if p]
        return " - ".join(partes) if partes else None

    @property
    def retorno_potencial(self) -> float | None:
        if self.odd is None or self.valor is None:
            return None
        # numa green a casa já mostra o retorno de verdade; nas outras o
        # "Retorno" é 0,00 (ou ainda não existe), então calcula pela odd
        if self.resultado == "green" and self.retorno:
            return self.retorno
        return round(self.valor * self.odd, 2)


def num(texto: str) -> float | None:
    s = texto.strip()
    if "," in s:
        s = s.replace(".", "").replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def montar_linhas(blocos: list[BlocoOCR]) -> list[Linha]:
    """Junta blocos que estão na mesma altura da tela numa linha só,
    ordenada da esquerda pra direita."""
    ordenados = sorted(blocos, key=lambda b: (b.y + b.altura / 2, b.x))
    linhas: list[list[BlocoOCR]] = []
    for bloco in ordenados:
        centro = bloco.y + bloco.altura / 2
        for linha in linhas:
            centro_linha = sum(b.y + b.altura / 2 for b in linha) / len(linha)
            altura_linha = max(b.altura for b in linha)
            if abs(centro - centro_linha) < max(altura_linha, bloco.altura) * 0.6:
                linha.append(bloco)
                break
        else:
            linhas.append([bloco])
    linhas.sort(key=lambda l: sum(b.y + b.altura / 2 for b in l) / len(l))
    return [Linha(sorted(l, key=lambda b: b.x)) for l in linhas]


def normalizar_nome_casa(nome: str) -> str:
    """"99 Play" -> "99play": só letras/números minúsculos."""
    return re.sub(r"[^a-z0-9]", "", (nome or "").lower())


# a data da print pode ser até alguns dias no futuro (a Stake mostra a data do JOGO)
FOLGA_DATA_FUTURA = timedelta(days=7)


def data_sem_ano(dia: int, mes: int, hoje: date) -> date | None:
    """As prints mostram só dia/mês. Usa o ano de `hoje`; se isso cair mais
    de uma semana no futuro, é do ano anterior (print de dezembro lida em
    janeiro). None se dia/mês não formam uma data."""
    for ano in (hoje.year, hoje.year - 1):
        try:
            data = date(ano, mes, dia)
        except ValueError:
            return None
        if data <= hoje + FOLGA_DATA_FUTURA:
            return data
    return data
