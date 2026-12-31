"""
Rotas que transformam os blocos de texto do OCR em apostas.

A leitura em si (as regras de cada casa) fica em app/casas_ocr/ — aqui só
ficam as rotas:

- POST /parsing/analisar: print de UMA aposta -> um rascunho;
- POST /parsing/analisar-varias: print com VÁRIAS apostas (telas de
  histórico, ex: 99play) -> lista pra tela de revisão, já marcando o que
  já está registrado. Casas sem leitor de várias caem no de uma aposta.
"""
from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import casas_ocr, crud, models
from ..database import get_db
from ..deps import obter_usuario_atual
from ..schemas import BlocoOCR, RascunhoAposta

router = APIRouter(prefix="/parsing", tags=["parsing"])

TIPSTER_PADRAO_OCR = "Águas"


class TextoParaAnalisar(BaseModel):
    casa: str
    blocos: list[BlocoOCR]


@router.post("/analisar", response_model=RascunhoAposta)
def analisar_blocos(payload: TextoParaAnalisar):
    return casas_ocr.analisar_uma_aposta(payload.casa, payload.blocos)


class RascunhoOcr(RascunhoAposta):
    """Uma aposta encontrada na print, pronta pra tela de revisão."""
    tipster: str | None = TIPSTER_PADRAO_OCR
    ja_registrada: bool = False  # já existe aposta igual (casa, data, odd, valor, descrição)
    # já existe aposta igual EM ABERTO e a print mostra o resultado: é pra
    # atualizar essa aposta (PATCH /apostas/{id}) em vez de criar outra
    atualizar_id: int | None = None


class ResultadoAnaliseVarias(BaseModel):
    apostas: list[RascunhoOcr]
    ignoradas: int = 0    # devolvidas/anuladas — ficam de fora de propósito
    incompletas: int = 0  # cartões cortados na borda da print (sem odd ou sem valor)


@router.post("/analisar-varias", response_model=ResultadoAnaliseVarias)
def analisar_varias(
    payload: TextoParaAnalisar,
    db: Session = Depends(get_db),
    usuario: models.Usuario = Depends(obter_usuario_atual),
):
    """Lê TODAS as apostas de uma print. Pra casas com leitor de várias
    apostas (ex: 99play) devolve uma por cartão; pras outras, cai no
    parser de uma aposta só e devolve uma lista com um item.

    Marca como `ja_registrada` o que já existe no banco (e repetições
    dentro da própria lista), pra a tela de revisão já vir desmarcada."""
    leitor = casas_ocr.leitor_de_varias(payload.casa)

    ignoradas = incompletas = 0
    rascunhos: list[RascunhoOcr] = []
    if leitor:
        for lida in leitor(payload.blocos):
            if lida.ignorada:
                ignoradas += 1
                continue
            if not lida.completa:
                incompletas += 1
                continue
            rascunhos.append(RascunhoOcr(
                odd=lida.odd,
                valor_apostado=lida.valor,
                retorno_potencial=lida.retorno_potencial,
                descricao=lida.descricao,
                resultado_sugerido=lida.resultado,
                data_sugerida=lida.data,
                texto_limpo="\n".join(lida.linhas),
            ))
    else:
        unico = analisar_blocos(payload)
        rascunhos.append(RascunhoOcr(**unico.model_dump()))

    _marcar_ja_registradas(db, usuario.id, payload.casa, rascunhos)
    return ResultadoAnaliseVarias(apostas=rascunhos, ignoradas=ignoradas, incompletas=incompletas)


def _chave_aposta(data, odd, valor, descricao) -> tuple:
    return (data, round(odd or 0, 2), round(valor or 0, 2), (descricao or "").strip().lower())


def _marcar_ja_registradas(db: Session, usuario_id: int, casa: str, rascunhos: list[RascunhoOcr]) -> None:
    """Compara com o que já está salvo (mesma casa, data, odd, valor e descrição):
    - igual e já resolvida (ou a print também está em aberto): `ja_registrada`;
    - igual mas salva EM ABERTO, e a print já mostra green/red: `atualizar_id`
      (a aposta resolveu depois de registrada);
    - repetida dentro da própria lista: `ja_registrada`."""
    datas = {r.data_sugerida for r in rascunhos if r.data_sugerida}
    existentes: dict[tuple, tuple[int, str]] = {}
    if datas:
        nome_casa = crud.canonicalizar_nome_casa(db, usuario_id, casa)
        for a in (
            db.query(models.Bet.id, models.Bet.data, models.Bet.odd, models.Bet.valor_apostado,
                     models.Bet.descricao, models.Bet.resultado)
            .filter(
                models.Bet.usuario_id == usuario_id,
                models.Bet.casa_de_apostas == nome_casa,
                models.Bet.data.in_(datas),
            )
        ):
            resultado = a.resultado.value if hasattr(a.resultado, "value") else str(a.resultado)
            existentes[_chave_aposta(a.data, a.odd, a.valor_apostado, a.descricao)] = (a.id, resultado)

    vistas = set()
    for r in rascunhos:
        chave = _chave_aposta(r.data_sugerida, r.odd, r.valor_apostado, r.descricao)
        if chave in vistas:
            r.ja_registrada = True
        elif chave in existentes:
            aposta_id, resultado_salvo = existentes[chave]
            if resultado_salvo == "aberto" and r.resultado_sugerido in ("green", "red"):
                r.atualizar_id = aposta_id
            else:
                r.ja_registrada = True
        vistas.add(chave)


@router.get("/dataset-treino")
def dataset_treino(
    casa: str | None = None,
    db: Session = Depends(get_db),
    usuario: models.Usuario = Depends(obter_usuario_atual),
):
    """Exporta os exemplos acumulados (blocos + sugestão + valores corretos)
    pra usar num script de treino/calibração futuro. Filtra por casa se informado."""
    return crud.obter_dataset_treino(db, usuario.id, casa)
