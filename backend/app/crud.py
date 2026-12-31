from datetime import date, datetime, timedelta
import re
import secrets

from sqlalchemy.orm import Session, defer
from sqlalchemy import case, func

from . import models, schemas


def obter_configuracao(db: Session, usuario_id: int) -> models.Configuracao:
    config = db.query(models.Configuracao).filter(models.Configuracao.usuario_id == usuario_id).first()
    if not config:
        config = models.Configuracao(usuario_id=usuario_id, banca_inicial=0.0, definida=False)
        db.add(config)
        db.commit()
        db.refresh(config)
    return config


def atualizar_banca_inicial(db: Session, usuario_id: int, valor: float) -> models.Configuracao:
    """Define a banca DIRETAMENTE — é um número fixo que o usuário escreve,
    não se mistura com lucro em nenhum momento (revertido em 12/09/2026 a
    pedido do usuário: a tentativa anterior de "descontar o lucro" causava
    mais confusão do que resolvia — banca e lucro são duas coisas
    separadas, ponto)."""
    config = obter_configuracao(db, usuario_id)
    config.banca_inicial = round(valor, 2)
    config.definida = True
    db.commit()
    db.refresh(config)
    return config


def atualizar_valor_por_unidade(db: Session, usuario_id: int, valor: float) -> models.Configuracao:
    """Muda quantos reais valem 1 unidade (usado pelo tipster Props via
    Telegram) — configurável por comando ("Unidade = 4"), não fixo no código."""
    config = obter_configuracao(db, usuario_id)
    config.valor_por_unidade = valor
    db.commit()
    db.refresh(config)
    return config


def obter_evolucao_banca(db: Session, usuario_id: int):
    """Busca só as 3 colunas que essa função usa (data, lucro, descrição)
    em vez do objeto Bet inteiro — evita carregar ~15 colunas por aposta
    e montar objetos completos à toa quando só precisamos de 3 campos."""
    config = obter_configuracao(db, usuario_id)
    resolvidas = (
        db.query(models.Bet.data, models.Bet.lucro, models.Bet.descricao)
        .filter(
            models.Bet.usuario_id == usuario_id,
            models.Bet.resultado.in_([models.ResultadoAposta.green, models.ResultadoAposta.red]),
        )
        .order_by(models.Bet.data.asc(), models.Bet.id.asc())
        .all()
    )

    data_inicial = resolvidas[0].data if resolvidas else date.today()
    pontos = [{"data": data_inicial, "banca": config.banca_inicial, "descricao": "Banca inicial"}]

    acumulado = config.banca_inicial
    for data_aposta, lucro, descricao in resolvidas:
        acumulado += lucro or 0
        pontos.append({"data": data_aposta, "banca": round(acumulado, 2), "descricao": descricao})
    return pontos


def _chave_normalizada(nome: str) -> str:
    return re.sub(r'\s+', '', nome.strip().lower())


def canonicalizar_nome_casa(db: Session, usuario_id: int, nome_bruto: str) -> str:

    chave = _chave_normalizada(nome_bruto)
    casas = db.query(models.Casa).filter(models.Casa.usuario_id == usuario_id).all()
    for casa in casas:
        if _chave_normalizada(casa.nome) == chave:
            return casa.nome
    return nome_bruto.strip()


def criar_casa(db: Session, usuario_id: int, nome: str):
    nome_canonico = canonicalizar_nome_casa(db, usuario_id, nome)
    existente = (
        db.query(models.Casa)
        .filter(models.Casa.usuario_id == usuario_id, func.lower(models.Casa.nome) == nome_canonico.lower())
        .first()
    )
    if existente:
        return existente, False
    nova = models.Casa(usuario_id=usuario_id, nome=nome_canonico)
    db.add(nova)
    db.commit()
    db.refresh(nova)
    return nova, True


def listar_casas(db: Session, usuario_id: int):
    return (
        db.query(models.Casa)
        .filter(models.Casa.usuario_id == usuario_id)
        .order_by(models.Casa.vezes_usada.desc(), models.Casa.nome.asc())
        .all()
    )


def deletar_casa(db: Session, usuario_id: int, casa_id: int):
    casa = db.query(models.Casa).filter(models.Casa.id == casa_id, models.Casa.usuario_id == usuario_id).first()
    if not casa:
        return None
    db.delete(casa)
    db.commit()
    return casa



def _mapa_casas(db: Session, usuario_id: int) -> dict[str, models.Casa]:
    """Todas as casas do usuário indexadas pela chave normalizada — uma
    consulta só, reaproveitada pra canonicalizar o nome e achar (ou criar)
    a casa ao registrar apostas."""
    casas = db.query(models.Casa).filter(models.Casa.usuario_id == usuario_id).all()
    mapa: dict[str, models.Casa] = {}
    for casa in casas:
        mapa.setdefault(_chave_normalizada(casa.nome), casa)
    return mapa


def _montar_aposta(
    usuario_id: int, aposta: schemas.BetCreate, casas_por_chave: dict[str, models.Casa], db: Session
) -> models.Bet:
    """Prepara a aposta (nome de casa canônico, retorno e lucro calculados)
    e sobe o contador de uso da casa — criando a casa na hora se ela ainda
    não existir (app desatualizado, importação, Telegram...). Não faz
    commit: quem chama decide quando gravar, o que permite gravar várias
    apostas de uma vez só."""
    dados = aposta.model_dump()

    nome_bruto = dados["casa_de_apostas"]
    chave = _chave_normalizada(nome_bruto)
    casa = casas_por_chave.get(chave)
    if casa is None:
        casa = models.Casa(usuario_id=usuario_id, nome=nome_bruto.strip(), vezes_usada=0)
        db.add(casa)
        casas_por_chave[chave] = casa
    casa.vezes_usada = (casa.vezes_usada or 0) + 1
    dados["casa_de_apostas"] = casa.nome

    if dados.get("aumento_percentual"):
        dados["retorno_potencial"] = models.calcular_retorno_com_aumento(
            dados["valor_apostado"], dados["odd"], dados["aumento_percentual"]
        )
    if dados["resultado"] == models.ResultadoAposta.green and dados["retorno_potencial"] is None:
        dados["retorno_potencial"] = round(dados["valor_apostado"] * dados["odd"], 2)
    lucro = models.calcular_lucro(dados["valor_apostado"], dados["retorno_potencial"], dados["resultado"], dados["odd"])
    return models.Bet(**dados, usuario_id=usuario_id, lucro=lucro)


def criar_aposta(db: Session, usuario_id: int, aposta: schemas.BetCreate):
    db_aposta = _montar_aposta(usuario_id, aposta, _mapa_casas(db, usuario_id), db)
    db.add(db_aposta)
    db.commit()
    db.refresh(db_aposta)
    return db_aposta


def criar_apostas_em_lote(db: Session, usuario_id: int, apostas: list[schemas.BetCreate]) -> int:
    """Mesma regra do criar_aposta, mas pra muitas apostas (importação de
    planilha): lê as casas uma vez e grava tudo num único commit, em vez
    de várias idas ao banco por linha."""
    if not apostas:
        return 0
    casas_por_chave = _mapa_casas(db, usuario_id)
    for aposta in apostas:
        db.add(_montar_aposta(usuario_id, aposta, casas_por_chave, db))
    db.commit()
    return len(apostas)


def listar_apostas(db: Session, usuario_id: int, skip: int = 0, limit: int = 10_000):
    """Os dados de OCR (blocos + sugestão) são JSONs grandes que a lista
    não usa — ficam de fora da consulta (defer) e da resposta."""
    return (
        db.query(models.Bet)
        .options(defer(models.Bet.blocos_ocr), defer(models.Bet.sugestao_original))
        .filter(models.Bet.usuario_id == usuario_id)
        .order_by(models.Bet.data.desc(), models.Bet.id.desc())
        .offset(skip)
        .limit(limit)
        .all()
    )


def obter_aposta(db: Session, usuario_id: int, aposta_id: int):
    return db.query(models.Bet).filter(models.Bet.id == aposta_id, models.Bet.usuario_id == usuario_id).first()


def atualizar_aposta(db: Session, usuario_id: int, aposta_id: int, aposta_update: schemas.BetUpdate):
    db_aposta = obter_aposta(db, usuario_id, aposta_id)
    if not db_aposta:
        return None

    dados = aposta_update.model_dump(exclude_unset=True)
    for campo, valor in dados.items():
        setattr(db_aposta, campo, valor)

    if db_aposta.aumento_percentual:
        db_aposta.retorno_potencial = models.calcular_retorno_com_aumento(
            db_aposta.valor_apostado, db_aposta.odd, db_aposta.aumento_percentual
        )
    if db_aposta.resultado == models.ResultadoAposta.green and db_aposta.retorno_potencial is None:
        db_aposta.retorno_potencial = round(db_aposta.valor_apostado * db_aposta.odd, 2)

    db_aposta.lucro = models.calcular_lucro(
        db_aposta.valor_apostado, db_aposta.retorno_potencial, db_aposta.resultado, db_aposta.odd
    )

    db.commit()
    db.refresh(db_aposta)
    return db_aposta


def ciclar_status(db: Session, usuario_id: int, aposta_id: int):
    """Avança o status da aposta: aberto -> green -> red -> aberto ..."""
    db_aposta = obter_aposta(db, usuario_id, aposta_id)
    if not db_aposta:
        return None

    db_aposta.resultado = models.proximo_status(db_aposta.resultado)
    if db_aposta.resultado == models.ResultadoAposta.green and db_aposta.retorno_potencial is None:
        db_aposta.retorno_potencial = round(db_aposta.valor_apostado * db_aposta.odd, 2)
    db_aposta.lucro = models.calcular_lucro(
        db_aposta.valor_apostado, db_aposta.retorno_potencial, db_aposta.resultado, db_aposta.odd
    )

    db.commit()
    db.refresh(db_aposta)
    return db_aposta


def deletar_aposta(db: Session, usuario_id: int, aposta_id: int):
    db_aposta = obter_aposta(db, usuario_id, aposta_id)
    if not db_aposta:
        return None
    db.delete(db_aposta)
    db.commit()
    return db_aposta


def deletar_todas_apostas(db: Session, usuario_id: int) -> int:

    apagadas = db.query(models.Bet).filter(models.Bet.usuario_id == usuario_id).delete()
    db.commit()
    return apagadas


def obter_dataset_treino(db: Session, usuario_id: int, casa: str | None = None):
    
    query = db.query(models.Bet).filter(
        models.Bet.usuario_id == usuario_id,
        models.Bet.origem == models.OrigemRegistro.ocr,
        models.Bet.blocos_ocr.isnot(None),
    )
    if casa:
        query = query.filter(models.Bet.casa_de_apostas == casa)

    exemplos = []
    for aposta in query.all():
        exemplos.append({
            "casa": aposta.casa_de_apostas,
            "blocos_ocr": aposta.blocos_ocr,
            "sugestao_original": aposta.sugestao_original,
            "valores_corretos": {
                "odd": aposta.odd,
                "valor_apostado": aposta.valor_apostado,
                "retorno_potencial": aposta.retorno_potencial,
                "descricao": aposta.descricao,
            },
        })
    return exemplos


def calcular_resumo(db: Session, usuario_id: int) -> dict:
    """Junta o que antes eram 9 consultas separadas numa única consulta
    agregada — cada uma dessas idas ao banco custava uma volta de rede
    inteira (Neon fica longe da VM), então isso é bem mais rápido na
    prática do que parece só olhando o código."""
    stats = (
        db.query(
            func.count(models.Bet.id),
            func.sum(models.Bet.valor_apostado),
            func.sum(models.Bet.lucro),
            func.avg(models.Bet.odd),
            func.avg(models.Bet.valor_apostado),
            func.max(models.Bet.lucro),
            func.min(models.Bet.lucro),
            func.sum(case((models.Bet.resultado == models.ResultadoAposta.aberto, 1), else_=0)),
            func.sum(case((models.Bet.resultado == models.ResultadoAposta.green, 1), else_=0)),
            func.sum(case(
                (models.Bet.resultado.in_([models.ResultadoAposta.green, models.ResultadoAposta.red]), 1),
                else_=0,
            )),
        )
        .filter(models.Bet.usuario_id == usuario_id)
        .one()
    )
    (
        total_apostas, total_apostado, lucro_total, odd_media, valor_medio_apostado,
        maior_lucro, maior_prejuizo, apostas_em_aberto, ganhas, resolvidas_count,
    ) = stats

    total_apostado = total_apostado or 0.0
    lucro_total = lucro_total or 0.0
    apostas_em_aberto = apostas_em_aberto or 0
    ganhas = ganhas or 0
    resolvidas_count = resolvidas_count or 0

    taxa_acerto = round(100 * ganhas / resolvidas_count, 1) if resolvidas_count else None
    roi = round(100 * lucro_total / total_apostado, 1) if total_apostado else None

    config = obter_configuracao(db, usuario_id)

    return {
        "total_apostas": total_apostas,
        "total_apostado": round(total_apostado, 2),
        "lucro_total": round(lucro_total, 2),
        "taxa_acerto": taxa_acerto,
        "roi": roi,
        "banca_inicial": config.banca_inicial,
        "banca_atual": _banca_atual(db, usuario_id, config),
        "odd_media": round(odd_media, 2) if odd_media else None,
        "valor_medio_apostado": round(valor_medio_apostado, 2) if valor_medio_apostado else None,
        "maior_lucro": round(maior_lucro, 2) if maior_lucro is not None and maior_lucro > 0 else None,
        "maior_prejuizo": round(maior_prejuizo, 2) if maior_prejuizo is not None and maior_prejuizo < 0 else None,
        "apostas_em_aberto": apostas_em_aberto,
    }


def obter_resumo_por_casa(db: Session, usuario_id: int) -> list[dict]:
    """Estatísticas separadas por casa — uma consulta agrupada (GROUP BY)
    pras apostas, não importa quantas casas existam.

    O saldo de cada casa (`banca_atual`) vem de calcular_distribuicao_banca,
    a mesma conta da tela de saques e depósitos — os números batem nas duas."""
    distribuicao = {_chave_normalizada(c["casa"]): c for c in calcular_distribuicao_banca(db, usuario_id)["casas"]}

    linhas = (
        db.query(
            models.Bet.casa_de_apostas,
            func.count(models.Bet.id),
            func.sum(models.Bet.valor_apostado),
            func.sum(models.Bet.lucro),
            func.avg(models.Bet.odd),
            func.sum(case((models.Bet.resultado == models.ResultadoAposta.green, 1), else_=0)),
            func.sum(case(
                (models.Bet.resultado.in_([models.ResultadoAposta.green, models.ResultadoAposta.red]), 1),
                else_=0,
            )),
        )
        .filter(models.Bet.usuario_id == usuario_id)
        .group_by(models.Bet.casa_de_apostas)
        .all()
    )
    stats_por_chave = {_chave_normalizada(linha[0] or ""): linha for linha in linhas}

    # quem já apostou e quem só tem dinheiro parado (casa recém-criada, sem aposta ainda)
    chaves = set(stats_por_chave) | set(distribuicao)

    resultado = []
    for chave in chaves:
        if chave in stats_por_chave:
            nome, total_apostas, total_apostado, lucro_total, odd_media, ganhas, resolvidas_count = stats_por_chave[chave]
        else:
            nome, total_apostas, total_apostado, lucro_total, odd_media, ganhas, resolvidas_count = (
                distribuicao[chave]["casa"], 0, 0.0, 0.0, None, 0, 0)

        total_apostado = total_apostado or 0.0
        lucro_total = lucro_total or 0.0
        ganhas = ganhas or 0
        resolvidas_count = resolvidas_count or 0
        saldo = distribuicao.get(chave)

        resultado.append({
            "casa": saldo["casa"] if saldo else nome,
            "total_apostas": total_apostas,
            "total_apostado": round(total_apostado, 2),
            "lucro_total": round(lucro_total, 2),
            "taxa_acerto": round(100 * ganhas / resolvidas_count, 1) if resolvidas_count else None,
            "odd_media": round(odd_media, 2) if odd_media else None,
            "roi_apostado": round(100 * lucro_total / total_apostado, 1) if total_apostado else None,
            "banca_inicial": saldo["depositos"] if saldo else None,  # total depositado
            "banca_atual": saldo["valor"] if saldo else 0.0,          # saldo atual na casa
            "roi_banca": None,
        })

    resultado.sort(key=lambda r: r["lucro_total"], reverse=True)
    return resultado


def obter_lucro_por_dia(db: Session, usuario_id: int) -> list[dict]:
    """Agrega direto no banco (GROUP BY data) em vez de trazer todas as
    apostas pra memória e somar em Python — o banco devolve uma linha por
    dia, não uma por aposta, o que é MUITO menos dado trafegado e menos
    objeto pra montar."""
    linhas = (
        db.query(
            models.Bet.data,
            func.sum(models.Bet.lucro),
            func.count(models.Bet.id),
        )
        .filter(
            models.Bet.usuario_id == usuario_id,
            models.Bet.resultado.in_([models.ResultadoAposta.green, models.ResultadoAposta.red]),
        )
        .group_by(models.Bet.data)
        .order_by(models.Bet.data.asc())
        .all()
    )

    return [
        {"data": dia, "lucro": round(lucro or 0.0, 2), "total_apostas": total}
        for dia, lucro, total in linhas
    ]


# ---------------- Vínculo com o bot do Telegram ----------------

def gerar_codigo_vinculo_telegram(db: Session, usuario_id: int) -> tuple[str, datetime]:

    usuario = db.query(models.Usuario).filter(models.Usuario.id == usuario_id).first()
    codigo = f"{secrets.randbelow(1_000_000):06d}"
    expira_em = datetime.utcnow() + timedelta(minutes=10)
    usuario.telegram_codigo_vinculo = codigo
    usuario.telegram_codigo_expira_em = expira_em
    db.commit()
    return codigo, expira_em


def status_telegram(db: Session, usuario_id: int) -> bool:
    usuario = db.query(models.Usuario).filter(models.Usuario.id == usuario_id).first()
    return usuario.telegram_chat_id is not None


def desconectar_telegram(db: Session, usuario_id: int) -> None:
    usuario = db.query(models.Usuario).filter(models.Usuario.id == usuario_id).first()
    usuario.telegram_chat_id = None
    usuario.telegram_codigo_vinculo = None
    usuario.telegram_codigo_expira_em = None
    db.commit()


def vincular_telegram_por_codigo(db: Session, codigo: str, chat_id: str) -> models.Usuario | None:

    usuario = db.query(models.Usuario).filter(models.Usuario.telegram_codigo_vinculo == codigo).first()
    if not usuario or not usuario.telegram_codigo_expira_em:
        return None
    if usuario.telegram_codigo_expira_em < datetime.utcnow():
        return None
    usuario.telegram_chat_id = str(chat_id)
    usuario.telegram_codigo_vinculo = None
    usuario.telegram_codigo_expira_em = None
    db.commit()
    return usuario


def obter_usuario_por_chat_id(db: Session, chat_id) -> models.Usuario | None:
    return db.query(models.Usuario).filter(models.Usuario.telegram_chat_id == str(chat_id)).first()


TIPOS_COM_CASA = {"deposito", "saque", "ajuste"}
TIPOS_DA_BANCA = {"aporte", "retirada", "ajuste"}  # ficam em MovimentacaoBanca


def criar_movimentacao(db: Session, usuario_id: int, movimentacao: schemas.MovimentacaoCreate):
    """Cria qualquer lançamento. Devolve None se a casa não existir, e
    levanta ValueError com a mensagem pro usuário se faltar algum dado."""
    tipo = movimentacao.tipo
    casa = None
    if tipo in TIPOS_COM_CASA:
        if movimentacao.casa_id is None:
            raise ValueError("Escolha a casa.")
        casa = db.query(models.Casa).filter(
            models.Casa.id == movimentacao.casa_id, models.Casa.usuario_id == usuario_id
        ).first()
        if not casa:
            return None

    if tipo == "ajuste":
        if movimentacao.saldo_informado is None:
            raise ValueError("Informe o saldo real da casa.")
        saldo_app = next(
            (c["valor"] for c in calcular_distribuicao_banca(db, usuario_id)["casas"] if c["casa_id"] == casa.id),
            0.0,
        )
        nova = models.MovimentacaoBanca(
            usuario_id=usuario_id, casa_id=casa.id, tipo="ajuste",
            valor=round(movimentacao.saldo_informado - saldo_app, 2),
            saldo_app=round(saldo_app, 2), saldo_informado=round(movimentacao.saldo_informado, 2),
            data=movimentacao.data,
        )
    else:
        if movimentacao.valor is None or movimentacao.valor <= 0:
            raise ValueError("Digite um valor maior que zero.")
        if tipo in ("aporte", "retirada"):
            nova = models.MovimentacaoBanca(
                usuario_id=usuario_id, casa_id=None, tipo=tipo,
                valor=round(movimentacao.valor, 2), data=movimentacao.data,
            )
        else:
            nova = models.MovimentacaoCasa(
                usuario_id=usuario_id, casa_id=casa.id, tipo=models.TipoMovimentacao(tipo),
                valor=round(movimentacao.valor, 2), data=movimentacao.data,
            )
    db.add(nova)
    db.commit()
    db.refresh(nova)
    return _movimentacao_para_dict(nova)


def _movimentacao_para_dict(m) -> dict:
    tipo = m.tipo.value if hasattr(m.tipo, "value") else m.tipo
    return {
        "id": m.id, "casa_id": m.casa_id, "tipo": tipo, "valor": m.valor, "data": m.data,
        "criado_em": m.criado_em,
        "saldo_app": getattr(m, "saldo_app", None), "saldo_informado": getattr(m, "saldo_informado", None),
    }


def listar_movimentacoes(
    db: Session,
    usuario_id: int,
    casa_id: int | None = None,
    data_inicio=None,
    data_fim=None,
) -> list[dict]:
    """Saques/depósitos e aportes/retiradas/ajustes juntos, mais recentes
    primeiro. Filtrando por casa, aportes/retiradas (sem casa) ficam de fora."""
    resultado = []
    for modelo in (models.MovimentacaoCasa, models.MovimentacaoBanca):
        query = db.query(modelo).filter(modelo.usuario_id == usuario_id)
        if casa_id is not None:
            query = query.filter(modelo.casa_id == casa_id)
        if data_inicio is not None:
            query = query.filter(modelo.data >= data_inicio)
        if data_fim is not None:
            query = query.filter(modelo.data <= data_fim)
        resultado += [_movimentacao_para_dict(m) for m in query.all()]
    resultado.sort(key=lambda m: (m["data"], m["criado_em"]), reverse=True)
    return resultado


def deletar_movimentacao(db: Session, usuario_id: int, movimentacao_id: int, tipo: str = "deposito"):
    """`tipo` diz em qual tabela está (os ids das duas tabelas podem repetir)."""
    modelo = models.MovimentacaoBanca if tipo in TIPOS_DA_BANCA else models.MovimentacaoCasa
    mov = db.query(modelo).filter(modelo.id == movimentacao_id, modelo.usuario_id == usuario_id).first()
    if not mov:
        return None
    db.delete(mov)
    db.commit()
    return mov


def _aportes_e_retiradas(db: Session, usuario_id: int) -> tuple[float, float]:
    somas = dict(
        db.query(models.MovimentacaoBanca.tipo, func.sum(models.MovimentacaoBanca.valor))
        .filter(models.MovimentacaoBanca.usuario_id == usuario_id,
                models.MovimentacaoBanca.tipo.in_(["aporte", "retirada"]))
        .group_by(models.MovimentacaoBanca.tipo)
        .all()
    )
    return somas.get("aporte") or 0.0, somas.get("retirada") or 0.0


def _banca_atual(db: Session, usuario_id: int, config: models.Configuracao | None = None) -> float:
    """banca inicial + lucro de todas as apostas + aportes − retiradas.
    É A banca do app: o resumo, a unidade e a distribuição por casa usam
    este mesmo número."""
    if config is None:
        config = obter_configuracao(db, usuario_id)
    lucro_total = (
        db.query(func.sum(models.Bet.lucro)).filter(models.Bet.usuario_id == usuario_id).scalar()
    ) or 0.0
    aportes, retiradas = _aportes_e_retiradas(db, usuario_id)
    return round(config.banca_inicial + lucro_total + aportes - retiradas, 2)


def calcular_distribuicao_banca(db: Session, usuario_id: int) -> dict:
    """ONDE ESTÁ A BANCA — a conta única que todas as telas usam:

        banca  = banca inicial + lucro das apostas + aportes − retiradas
        casa   = depósitos − saques + ajustes + lucro das apostas na casa
        banco  = banca − soma das casas

    Então banco + casas = banca, sempre (as porcentagens somam 100%).
    Saldo negativo numa casa (ou no banco) significa lançamento faltando —
    o "Ajustar saldo" da casa corrige.

    São 4 consultas agrupadas, não importa quantas casas existam."""
    config = obter_configuracao(db, usuario_id)
    casas = listar_casas(db, usuario_id)
    por_chave: dict[str, dict] = {}

    def item(nome: str, casa_id: int | None = None) -> dict:
        chave = _chave_normalizada(nome)
        if chave not in por_chave:
            por_chave[chave] = {"casa": nome, "casa_id": casa_id, "depositos": 0.0, "saques": 0.0,
                                "ajustes": 0.0, "lucro": 0.0}
        elif casa_id is not None and por_chave[chave]["casa_id"] is None:
            por_chave[chave].update(casa=nome, casa_id=casa_id)
        return por_chave[chave]

    nome_por_id = {}
    for c in casas:
        item(c.nome, c.id)
        nome_por_id[c.id] = c.nome

    for casa_id, tipo, soma in (
        db.query(models.MovimentacaoCasa.casa_id, models.MovimentacaoCasa.tipo, func.sum(models.MovimentacaoCasa.valor))
        .filter(models.MovimentacaoCasa.usuario_id == usuario_id)
        .group_by(models.MovimentacaoCasa.casa_id, models.MovimentacaoCasa.tipo)
    ):
        if casa_id in nome_por_id:
            chave = "depositos" if tipo == models.TipoMovimentacao.deposito else "saques"
            item(nome_por_id[casa_id], casa_id)[chave] += soma or 0.0

    for casa_id, soma in (
        db.query(models.MovimentacaoBanca.casa_id, func.sum(models.MovimentacaoBanca.valor))
        .filter(models.MovimentacaoBanca.usuario_id == usuario_id, models.MovimentacaoBanca.tipo == "ajuste")
        .group_by(models.MovimentacaoBanca.casa_id)
    ):
        if casa_id in nome_por_id:
            item(nome_por_id[casa_id], casa_id)["ajustes"] += soma or 0.0

    lucro_total = 0.0
    for nome, soma in (
        db.query(models.Bet.casa_de_apostas, func.sum(models.Bet.lucro))
        .filter(models.Bet.usuario_id == usuario_id)
        .group_by(models.Bet.casa_de_apostas)
    ):
        lucro_total += soma or 0.0
        if nome:
            item(nome)["lucro"] += soma or 0.0

    aportes, retiradas = _aportes_e_retiradas(db, usuario_id)
    banca = round(config.banca_inicial + lucro_total + aportes - retiradas, 2)

    lista = []
    for c in por_chave.values():
        c["valor"] = round(c["depositos"] - c["saques"] + c["ajustes"] + c["lucro"], 2)
        for k in ("depositos", "saques", "ajustes", "lucro"):
            c[k] = round(c[k], 2)
        if abs(c["valor"]) >= 0.01:  # casa zerada não ocupa espaço na tela
            lista.append(c)
    lista.sort(key=lambda c: c["valor"], reverse=True)

    return {
        "banco": round(banca - sum(c["valor"] for c in lista), 2),
        "casas": lista,
        "total": banca,
        "banca_inicial": config.banca_inicial,
        "lucro_total": round(lucro_total, 2),
        "aportes": round(aportes, 2),
        "retiradas": round(retiradas, 2),
    }


# os dois nomes antigos (das abas Depósito e Saque) agora são a mesma conta
calcular_banca_por_localizacao = calcular_distribuicao_banca
calcular_capital_por_casa = calcular_distribuicao_banca


# ---------------- Unidade ----------------

def _calcular_unidade(banca: float) -> float:
    return round(banca / 100, 2)


def obter_status_unidade(db: Session, usuario_id: int) -> dict:
    config = obter_configuracao(db, usuario_id)
    return _montar_status_unidade(config, _banca_atual(db, usuario_id, config))


def _montar_status_unidade(config: models.Configuracao, banca_atual: float) -> dict:
    proxima_data = None
    pendente = False
    if config.data_ultimo_recalculo_unidade is not None:
        proxima_data = config.data_ultimo_recalculo_unidade + timedelta(days=config.intervalo_recalculo_dias)
        pendente = date.today() >= proxima_data
    else:
        pendente = True  # nunca foi calculada ainda

    return {
        "unidade_atual": config.unidade_atual,
        "data_ultimo_recalculo": config.data_ultimo_recalculo_unidade,
        "intervalo_dias": config.intervalo_recalculo_dias,
        "proxima_data_recalculo": proxima_data,
        "recalculo_pendente": pendente,
        "unidade_se_recalcular_agora": _calcular_unidade(banca_atual),
    }


def recalcular_unidade(db: Session, usuario_id: int) -> dict:
    config = obter_configuracao(db, usuario_id)
    banca_atual = _banca_atual(db, usuario_id, config)
    config.unidade_atual = _calcular_unidade(banca_atual)
    config.data_ultimo_recalculo_unidade = date.today()
    db.commit()
    return _montar_status_unidade(config, banca_atual)


def definir_intervalo_unidade(db: Session, usuario_id: int, dias: int) -> dict:
    config = obter_configuracao(db, usuario_id)
    config.intervalo_recalculo_dias = dias
    db.commit()
    return obter_status_unidade(db, usuario_id)


# ---------------- Ciclos mensais ----------------

MESES_PT = {
    1: "Janeiro", 2: "Fevereiro", 3: "Março", 4: "Abril", 5: "Maio", 6: "Junho",
    7: "Julho", 8: "Agosto", 9: "Setembro", 10: "Outubro", 11: "Novembro", 12: "Dezembro",
}


def obter_modo_mensal(db: Session, usuario_id: int) -> bool:
    config = obter_configuracao(db, usuario_id)
    return config.modo_mensal_ativado


def definir_modo_mensal(db: Session, usuario_id: int, ativado: bool) -> bool:
    config = obter_configuracao(db, usuario_id)
    config.modo_mensal_ativado = ativado
    db.commit()
    return ativado


def obter_ciclo_atual(db: Session, usuario_id: int) -> models.CicloMensal | None:
    return (
        db.query(models.CicloMensal)
        .filter(models.CicloMensal.usuario_id == usuario_id, models.CicloMensal.data_fim.is_(None))
        .first()
    )


def listar_ciclos(db: Session, usuario_id: int) -> list[models.CicloMensal]:
    return (
        db.query(models.CicloMensal)
        .filter(models.CicloMensal.usuario_id == usuario_id)
        .order_by(models.CicloMensal.data_inicio.desc())
        .all()
    )


def iniciar_novo_ciclo(db: Session, usuario_id: int, nome: str | None = None) -> models.CicloMensal:
    """Fecha o ciclo atual (se existir) e abre um novo, capturando a
    banca REAL acumulada nesse exato momento como ponto de partida."""
    hoje = date.today()

    ciclo_atual = obter_ciclo_atual(db, usuario_id)
    if ciclo_atual:
        ciclo_atual.data_fim = hoje - timedelta(days=1) if hoje > ciclo_atual.data_inicio else hoje

    banca_agora = _banca_atual(db, usuario_id)

    nome_final = nome or f"{MESES_PT[hoje.month]} {hoje.year}"

    novo_ciclo = models.CicloMensal(
        usuario_id=usuario_id,
        nome=nome_final,
        data_inicio=hoje,
        data_fim=None,
        banca_inicial_ciclo=banca_agora,
    )
    db.add(novo_ciclo)
    db.commit()
    db.refresh(novo_ciclo)
    return novo_ciclo


def calcular_dashboard_ciclo(db: Session, usuario_id: int, ciclo_id: int) -> dict | None:
    ciclo = (
        db.query(models.CicloMensal)
        .filter(models.CicloMensal.id == ciclo_id, models.CicloMensal.usuario_id == usuario_id)
        .first()
    )
    if not ciclo:
        return None

    query = db.query(models.Bet).filter(
        models.Bet.usuario_id == usuario_id, models.Bet.data >= ciclo.data_inicio
    )
    if ciclo.data_fim is not None:
        query = query.filter(models.Bet.data <= ciclo.data_fim)
    apostas_ciclo = query.order_by(models.Bet.data).all()

    lucro_ciclo = sum(a.lucro or 0.0 for a in apostas_ciclo)
    banca_atual_ciclo = ciclo.banca_inicial_ciclo + lucro_ciclo

    por_dia: dict[date, float] = {}
    for a in apostas_ciclo:
        por_dia[a.data] = por_dia.get(a.data, 0.0) + (a.lucro or 0.0)

    evolucao = [{"data": ciclo.data_inicio, "banca": round(ciclo.banca_inicial_ciclo, 2)}]
    acumulado = ciclo.banca_inicial_ciclo
    for dia in sorted(por_dia):
        acumulado += por_dia[dia]
        evolucao.append({"data": dia, "banca": round(acumulado, 2)})

    por_casa: dict[str, dict] = {}
    for a in apostas_ciclo:
        c = por_casa.setdefault(a.casa_de_apostas, {"total_apostas": 0, "lucro_total": 0.0, "green": 0, "resolvidas": 0})
        c["total_apostas"] += 1
        c["lucro_total"] += a.lucro or 0.0
        if a.resultado in (models.ResultadoAposta.green, models.ResultadoAposta.red):
            c["resolvidas"] += 1
            if a.resultado == models.ResultadoAposta.green:
                c["green"] += 1

    resumo_por_casa = [
        {
            "casa": casa,
            "total_apostas": dados["total_apostas"],
            "lucro_total": round(dados["lucro_total"], 2),
            "taxa_acerto": round(100 * dados["green"] / dados["resolvidas"], 1) if dados["resolvidas"] else None,
        }
        for casa, dados in por_casa.items()
    ]
    resumo_por_casa.sort(key=lambda c: c["lucro_total"], reverse=True)

    return {
        "ciclo": ciclo,
        "banca_atual_ciclo": round(banca_atual_ciclo, 2),
        "lucro_ciclo": round(lucro_ciclo, 2),
        "total_apostas_ciclo": len(apostas_ciclo),
        "evolucao": evolucao,
        "resumo_por_casa": resumo_por_casa,
    }

