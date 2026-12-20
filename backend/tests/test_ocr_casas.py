"""
Testes com prints REAIS, pra qualquer casa que tenha pasta de treino em
tests/fixtures/<casa>/ (veja tests/fixtures/LEIAME.md).

Pra cada imagem, usa o que a Google Vision leu dela (gravado em
fixtures/<casa>/vision/ por tests/gravar_vision.py) e roda o caminho
completo do servidor: agrupamento das palavras em blocos + leitor da casa.
O resultado tem que bater com o gabarito fixtures/<casa>/esperado.json.

Essas imagens são pessoais e ficam fora do git; sem elas os testes são
simplesmente pulados.
"""
import json
from pathlib import Path

import pytest

from app import casas_ocr
from app.routers.ocr_web import blocos_a_partir_de_anotacoes
from test_ocr_99play import HOJE, conferir

FIXTURES = Path(__file__).parent / "fixtures"


def _casos():
    casos = []
    for esperado_json in sorted(FIXTURES.glob("*/esperado.json")):
        pasta = esperado_json.parent
        gabarito = json.loads(esperado_json.read_text(encoding="utf-8"))["prints"]
        for nome, esperadas in gabarito.items():
            base = Path(nome).stem
            casos.append((pasta.name, f"prints/{nome}", esperadas))
            # recortes com uma aposta: uma_aposta/<print>_aposta<N>.<ext>
            for n, esperada in enumerate(esperadas, 1):
                for recorte in pasta.glob(f"uma_aposta/{base}_aposta{n}.*"):
                    casos.append((pasta.name, f"uma_aposta/{recorte.name}", [esperada]))
    return casos or [pytest.param(None, None, None, marks=pytest.mark.skip(reason="sem prints de treino em tests/fixtures"))]


@pytest.mark.parametrize("casa,imagem,esperadas", _casos(),
                         ids=lambda v: v if isinstance(v, str) else "")
def test_leitura_real(casa, imagem, esperadas):
    leitor = casas_ocr.leitor_de_varias(casa)
    if leitor is None:
        pytest.skip(f"a casa '{casa}' ainda não tem leitor em app/casas_ocr/")
    gravado = FIXTURES / casa / "vision" / (imagem.replace("/", "__").rsplit(".", 1)[0] + ".json")
    if not gravado.exists():
        pytest.skip("leitura da Vision ainda não gravada (rode tests/gravar_vision.py)")
    dados = json.loads(gravado.read_text(encoding="utf-8"))
    blocos = blocos_a_partir_de_anotacoes(dados["anotacoes"], dados["largura"], dados["altura"])
    conferir(leitor(blocos, HOJE), esperadas)
