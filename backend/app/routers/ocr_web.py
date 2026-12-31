"""
OCR via Google Cloud Vision — usado SÓ pela versão web do app.

No celular, o OCR roda local no aparelho (ML Kit), de graça e offline —
isso não muda. No navegador não existe equivalente ao ML Kit (é uma
biblioteca nativa Android/iOS), então a versão web manda a imagem pra cá,
a gente chama a Cloud Vision, e devolve os blocos de texto no MESMO
formato que o app já usa (schemas.BlocoOCR). Assim o resto do pipeline
(parsing.py e os leitores de app/casas_ocr/) não precisa saber de onde veio o texto.

Precisa da variável de ambiente GOOGLE_VISION_API_KEY configurada, e a
Cloud Vision API ATIVADA (com faturamento) no projeto do Google Cloud
dessa chave — senão o Google responde 403 PERMISSION_DENIED.
"""
import base64
import io
import os

import httpx
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from PIL import Image

from .. import models
from ..deps import obter_usuario_atual
from ..schemas import BlocoOCR

router = APIRouter(prefix="/ocr", tags=["ocr"])

GOOGLE_VISION_URL = "https://vision.googleapis.com/v1/images:annotate"

# Dois trechos da mesma linha viram blocos SEPARADOS quando o espaço entre
# eles é maior que isso (em múltiplos da altura do texto). Um espaço comum
# entre palavras fica bem abaixo de 1x a altura; já colunas diferentes da
# tela (ex: seleção à esquerda e odd à direita, "Aposta" e "Retorno") ficam
# muito mais longe. Separar assim deixa a saída parecida com a do ML Kit do
# celular, e os parsers conseguem usar a posição (esquerda/direita).
FOLGA_ENTRE_COLUNAS = 1.5
# palavra com menos que isso da altura da vizinha = letra de escudo/logo
PROPORCAO_LETRA_DE_LOGO = 0.55
# distância entre palavras (em múltiplos da altura da letra) abaixo da qual não há espaço
ESPACO_MINIMO = 0.2


@router.post("/ler-imagem", response_model=list[BlocoOCR])
async def ler_imagem(
    arquivo: UploadFile = File(...),
    _usuario: models.Usuario = Depends(obter_usuario_atual),  # só quem está logado gasta a cota da Vision
):
    api_key = os.getenv("GOOGLE_VISION_API_KEY")
    if not api_key:
        raise HTTPException(
            status_code=500,
            detail="OCR do servidor não configurado (falta GOOGLE_VISION_API_KEY no backend).",
        )

    conteudo = await arquivo.read()
    anotacoes = await _chamar_vision(conteudo, api_key)
    if not anotacoes:
        return []

    largura_img, altura_img = Image.open(io.BytesIO(conteudo)).size
    return blocos_a_partir_de_anotacoes(anotacoes, largura_img, altura_img)


async def _chamar_vision(conteudo: bytes, api_key: str) -> list:
    corpo_requisicao = {
        "requests": [
            {
                "image": {"content": base64.b64encode(conteudo).decode("utf-8")},
                "features": [{"type": "TEXT_DETECTION"}],
            }
        ]
    }
    async with httpx.AsyncClient(timeout=30) as client:
        resposta = await client.post(f"{GOOGLE_VISION_URL}?key={api_key}", json=corpo_requisicao)

    if resposta.status_code >= 400:
        raise HTTPException(status_code=502, detail=f"Erro chamando a Google Vision: {resposta.text}")
    return resposta.json().get("responses", [{}])[0].get("textAnnotations", [])


def blocos_a_partir_de_anotacoes(anotacoes: list, largura_img: int, altura_img: int) -> list[BlocoOCR]:
    """Converte a resposta da Vision (uma anotação por PALAVRA, com a
    posição em pixels) em blocos normalizados (0 a 1). Separado da chamada
    HTTP pra poder ser testado com respostas gravadas."""
    if not largura_img or not altura_img:
        return []
    # O primeiro item é o texto inteiro concatenado (não interessa aqui);
    # os seguintes são cada PALAVRA individual, com posição.
    trechos = _agrupar_palavras_em_trechos(anotacoes[1:])
    return [
        BlocoOCR(
            texto=t["texto"],
            x=t["x_min"] / largura_img,
            y=t["y_min"] / altura_img,
            largura=(t["x_max"] - t["x_min"]) / largura_img,
            altura=(t["y_max"] - t["y_min"]) / altura_img,
        )
        for t in trechos
    ]


def _agrupar_palavras_em_trechos(anotacoes_palavras: list) -> list[dict]:
    """Agrupa as palavras em linhas (pela proximidade vertical) e, dentro de
    cada linha, em trechos contínuos — quebrando onde houver um espaço
    grande entre uma palavra e a próxima (colunas diferentes da tela)."""
    palavras = []
    for item in anotacoes_palavras:
        vertices = item.get("boundingPoly", {}).get("vertices", [])
        if len(vertices) < 4:
            continue
        xs = [v.get("x", 0) for v in vertices]
        ys = [v.get("y", 0) for v in vertices]
        palavras.append({
            "texto": item.get("description", ""),
            "x_min": min(xs), "x_max": max(xs),
            "y_min": min(ys), "y_max": max(ys),
            "y_centro": (min(ys) + max(ys)) / 2,
        })
    palavras.sort(key=lambda p: (p["y_centro"], p["x_min"]))

    linhas: list[list[dict]] = []
    for palavra in palavras:
        colocada = False
        for linha in linhas:
            altura_media = sum(p["y_max"] - p["y_min"] for p in linha) / len(linha)
            y_centro_linha = sum(p["y_centro"] for p in linha) / len(linha)
            if abs(palavra["y_centro"] - y_centro_linha) < max(altura_media * 0.6, 1):
                linha.append(palavra)
                colocada = True
                break
        if not colocada:
            linhas.append([palavra])

    linhas.sort(key=lambda linha: sum(p["y_centro"] for p in linha) / len(linha))

    trechos = []
    for linha in linhas:
        linha.sort(key=lambda p: p["x_min"])
        altura_media = sum(p["y_max"] - p["y_min"] for p in linha) / len(linha)
        atual = [linha[0]]
        for anterior, palavra in zip(linha, linha[1:]):
            if (palavra["x_min"] - anterior["x_max"] > altura_media * FOLGA_ENTRE_COLUNAS
                    or _tamanhos_destoam(anterior, palavra)):
                trechos.append(_fechar_trecho(atual))
                atual = []
            atual.append(palavra)
        trechos.append(_fechar_trecho(atual))
    return trechos


def _tamanhos_destoam(a: dict, b: dict) -> bool:
    """Letrinha de escudo/logo colada no texto (ex: "WOLLEN" ou "trentino
    volley" no escudo ao lado do nome do time): palavra bem menor que a
    vizinha. Vira um trecho separado, pra o leitor da casa poder descartar
    pela posição. Pontuação solta ("...", ",") não conta."""
    altura_a, altura_b = a["y_max"] - a["y_min"], b["y_max"] - b["y_min"]
    menor = a if altura_a < altura_b else b
    if not any(c.isalnum() for c in menor["texto"]):
        return False
    return min(altura_a, altura_b) < max(altura_a, altura_b) * PROPORCAO_LETRA_DE_LOGO


def _juntar_palavras(palavras: list[dict]) -> str:
    """Junta as palavras do trecho, com espaço só onde a imagem tem espaço.

    A Vision devolve "(", ")", "-", "/", "...", "," etc. como palavras
    separadas; juntar tudo com espaço daria "Fulham ( +1,5 )" e "Pts - Ast"
    em vez de "Fulham (+1,5)" e "Pts-Ast". Então, quando um dos lados é um
    símbolo solto, fica sem espaço se a distância entre as caixas for menor
    que ESPACO_MINIMO x a altura da letra (um espaço de verdade fica acima
    disso). Entre duas palavras normais sempre vai espaço: em negrito as
    caixas são largas e um espaço pode medir pouco. Pontuação que encosta
    na palavra ("(", ")", ",", "...") também fica colada.
    """
    texto = ""
    anterior = None
    for palavra in palavras:
        if anterior is not None:
            altura = max(anterior["y_max"] - anterior["y_min"], palavra["y_max"] - palavra["y_min"], 1)
            simbolo = not any(c.isalnum() for c in anterior["texto"]) or not any(c.isalnum() for c in palavra["texto"])
            colado = simbolo and palavra["x_min"] - anterior["x_max"] < altura * ESPACO_MINIMO
            pontuacao = texto.endswith(("(", "[")) or palavra["texto"].startswith((")", "]", ",", ".", ":", ";", "!", "?", "%"))
            if not (colado or pontuacao):
                texto += " "
        texto += palavra["texto"]
        anterior = palavra
    return texto


def _fechar_trecho(palavras: list[dict]) -> dict:
    return {
        "texto": _juntar_palavras(palavras),
        "x_min": min(p["x_min"] for p in palavras),
        "x_max": max(p["x_max"] for p in palavras),
        "y_min": min(p["y_min"] for p in palavras),
        "y_max": max(p["y_max"] for p in palavras),
    }
