from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

from .models import ResultadoAposta, OrigemRegistro


class UsuarioCreate(BaseModel):
    nome_usuario: str
    senha: str

    @field_validator("nome_usuario")
    @classmethod
    def validar_nome(cls, v):
        v = v.strip()
        if len(v) < 3:
            raise ValueError("Nome de usuário precisa ter pelo menos 3 caracteres")
        return v

    @field_validator("senha")
    @classmethod
    def validar_senha(cls, v):
        if len(v) < 4:
            raise ValueError("Senha precisa ter pelo menos 4 caracteres")
        return v


class UsuarioLogin(BaseModel):
    nome_usuario: str
    senha: str


class UsuarioOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nome_usuario: str


class TokenOut(BaseModel):
    token: str
    usuario: UsuarioOut


class ConfiguracaoOut(BaseModel):
    banca_inicial: float
    definida: bool


class ConfiguracaoUpdate(BaseModel):
    banca_inicial: float


class PontoEvolucaoBanca(BaseModel):
    data: date
    banca: float
    descricao: str | None = None  # o que causou essa mudança, pra tooltip no gráfico


class CasaCreate(BaseModel):
    nome: str


class CasaOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nome: str
    vezes_usada: int
    banca_inicial: float | None = None
    criado_em: datetime


class ResumoPorCasa(BaseModel):
    """Estatísticas de uma casa específica — pra comparar qual está indo melhor."""
    casa: str
    total_apostas: int
    total_apostado: float
    lucro_total: float
    taxa_acerto: float | None
    odd_media: float | None
    roi_apostado: float | None  # lucro / total apostado, em %
    banca_inicial: float | None
    banca_atual: float | None
    roi_banca: float | None  # lucro / banca inicial DA CASA, em % (só existe se a banca da casa foi definida)

TiposMovimentacao = Literal["deposito", "saque", "aporte", "retirada", "ajuste"]


class MovimentacaoCreate(BaseModel):
    """deposito/saque: casa + valor. aporte/retirada: só valor (sem casa).
    ajuste: casa + saldo_informado (o saldo real que aparece na casa) — o
    servidor calcula a diferença pro que o app tinha."""
    tipo: TiposMovimentacao
    casa_id: int | None = None
    valor: float | None = None
    saldo_informado: float | None = None
    data: date = Field(default_factory=date.today)


class MovimentacaoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    casa_id: int | None
    tipo: TiposMovimentacao
    valor: float  # no ajuste é a diferença (real − app), pode ser negativa
    data: date
    criado_em: datetime
    saldo_app: float | None = None        # só no ajuste: o que o app calculava
    saldo_informado: float | None = None  # só no ajuste: o saldo real informado


class ItemBancaLocalizacao(BaseModel):
    casa: str
    valor: float  # saldo atual na casa = depósitos − saques + ajustes + lucro das apostas
    casa_id: int | None = None
    depositos: float = 0.0
    saques: float = 0.0
    ajustes: float = 0.0
    lucro: float = 0.0


class BancaPorLocalizacao(BaseModel):
    """Onde está a banca. Sempre fecha: total = banco + soma das casas."""
    banco: float  # dinheiro fora das casas (pode ficar negativo se faltar lançamento)
    casas: list[ItemBancaLocalizacao]
    total: float  # banca atual = inicial + lucro + aportes − retiradas
    banca_inicial: float = 0.0
    lucro_total: float = 0.0
    aportes: float = 0.0
    retiradas: float = 0.0


class PontoLucroDia(BaseModel):
    data: date
    lucro: float
    total_apostas: int


class BlocoOCR(BaseModel):
    """Um bloco de texto detectado pelo OCR, com posição normalizada (0 a 1)
    em relação ao tamanho da imagem. É assim que o app deve mandar cada
    trecho de texto reconhecido, em vez de um texto corrido só."""
    texto: str
    x: float       # posição horizontal do canto esquerdo, 0 = borda esquerda, 1 = borda direita
    y: float       # posição vertical do topo, 0 = topo, 1 = base
    largura: float
    altura: float


class RascunhoAposta(BaseModel):
    """Sugestão de aposta extraída dos blocos — o usuário confirma/edita antes de salvar."""
    odd: float | None = None
    valor_apostado: float | None = None
    retorno_potencial: float | None = None
    aumento_percentual: float | None = None
    descricao: str | None = None
    resultado_sugerido: str | None = None  # "aberto" / "green" / "red", se a imagem já mostrar isso
    data_sugerida: date | None = None  # data extraída da imagem, se achou alguma
    texto_limpo: str | None = None  # texto sem ruído, pra copiar manualmente se a extração falhar


class BetBase(BaseModel):
    data: date = date.today()
    casa_de_apostas: str
    descricao: str | None = None
    odd: float
    valor_apostado: float
    retorno_potencial: float | None = None
    aumento_percentual: float | None = None  # ex: 30 = aposta turbinada com +30% no lucro
    resultado: ResultadoAposta = ResultadoAposta.aberto
    tipster: str | None = None  # de qual grupo/pessoa veio a indicação


class BetCreate(BetBase):
    origem: OrigemRegistro = OrigemRegistro.manual
    # Os dois campos abaixo só vêm preenchidos quando origem = ocr.
    # É o par (entrada, saída correta) que vira exemplo de treino.
    blocos_ocr: list[BlocoOCR] | None = None
    sugestao_original: RascunhoAposta | None = None


class BetUpdate(BaseModel):
    """Todos os campos opcionais: só manda o que quer mudar."""
    data: date | None = None
    casa_de_apostas: str | None = None
    descricao: str | None = None
    odd: float | None = None
    valor_apostado: float | None = None
    retorno_potencial: float | None = None
    aumento_percentual: float | None = None
    resultado: ResultadoAposta | None = None
    tipster: str | None = None


class BetListOut(BetBase):
    """Aposta como aparece na LISTA (GET /apostas/): sem os dados de OCR,
    que são JSONs grandes e o app não usa na listagem."""
    model_config = ConfigDict(from_attributes=True)

    id: int
    lucro: float | None
    origem: OrigemRegistro
    criado_em: datetime
    atualizado_em: datetime


class BetOut(BetListOut):
    blocos_ocr: list[BlocoOCR] | None = None
    sugestao_original: RascunhoAposta | None = None


class CalcularRetornoRequest(BaseModel):
    """Pra pedir ao backend que calcule o retorno de uma aposta turbinada,
    em vez do usuário fazer a conta na mão."""
    valor_apostado: float
    odd: float
    aumento_percentual: float


class CalcularRetornoResponse(BaseModel):
    retorno_potencial: float


class ResumoStats(BaseModel):
    """Estatísticas gerais da planilha, pra tela inicial do app."""
    total_apostas: int
    total_apostado: float
    lucro_total: float
    taxa_acerto: float | None
    roi: float | None
    banca_inicial: float
    banca_atual: float
    odd_media: float | None
    valor_medio_apostado: float | None
    maior_lucro: float | None
    maior_prejuizo: float | None
    apostas_em_aberto: int


# ---------------- Unidade ----------------

class StatusUnidade(BaseModel):
    unidade_atual: float | None
    data_ultimo_recalculo: date | None
    intervalo_dias: int
    proxima_data_recalculo: date | None
    recalculo_pendente: bool
    unidade_se_recalcular_agora: float


class IntervaloUnidadeUpdate(BaseModel):
    intervalo_dias: int  # 7 = semanal, 30 = mensal


# ---------------- Ciclos mensais ----------------

class CicloMensalOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    nome: str
    data_inicio: date
    data_fim: date | None
    banca_inicial_ciclo: float


class ResumoPorCasaCiclo(BaseModel):
    casa: str
    total_apostas: int
    lucro_total: float
    taxa_acerto: float | None


class DashboardCiclo(BaseModel):
    ciclo: CicloMensalOut
    banca_atual_ciclo: float
    lucro_ciclo: float
    total_apostas_ciclo: int
    evolucao: list[dict]  # [{"data": date, "banca": float}, ...]
    resumo_por_casa: list[ResumoPorCasaCiclo]


class ModoMensalUpdate(BaseModel):
    ativado: bool


class IniciarCicloRequest(BaseModel):
    nome: str | None = None  # se não vier, gera automático tipo "Agosto 2026"
