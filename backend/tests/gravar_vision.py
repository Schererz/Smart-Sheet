"""
Grava o que a Google Vision lê de cada imagem de teste, pra os testes
rodarem depois sem internet e sem gastar cota (tests/test_ocr_casas.py).
Veja tests/fixtures/LEIAME.md pra montar a pasta de treino de uma casa.

Precisa da chave em GOOGLE_VISION_API_KEY — no ambiente, ou numa linha
GOOGLE_VISION_API_KEY=... em backend/.env (que fica fora do git).

Rodar (de dentro de backend/):  python tests/gravar_vision.py [casa] [--refazer]
Sem casa, grava de todas as pastas em tests/fixtures/. Por padrão pula
imagens que já têm leitura gravada.
"""
import base64
import json
import os
import sys
from pathlib import Path

import httpx
from PIL import Image

FIXTURES = Path(__file__).parent / "fixtures"
EXTENSOES = {".png", ".jpg", ".jpeg", ".webp"}
URL = "https://vision.googleapis.com/v1/images:annotate"


def _chave() -> str:
    chave = os.getenv("GOOGLE_VISION_API_KEY")
    arquivo_env = Path(__file__).parent.parent / ".env"
    if not chave and arquivo_env.exists():
        for linha in arquivo_env.read_text(encoding="utf-8").splitlines():
            if linha.strip().startswith("GOOGLE_VISION_API_KEY="):
                chave = linha.split("=", 1)[1].strip().strip('"').strip("'")
    if not chave:
        sys.exit("Sem GOOGLE_VISION_API_KEY (nem no ambiente, nem em backend/.env).")
    return chave


def _imagens(pasta_casa: Path) -> list[Path]:
    return sorted(
        f for sub in ("prints", "uma_aposta") if (pasta_casa / sub).is_dir()
        for f in (pasta_casa / sub).iterdir() if f.suffix.lower() in EXTENSOES
    )


def main():
    refazer = "--refazer" in sys.argv
    casas = [a for a in sys.argv[1:] if not a.startswith("--")]
    pastas = [FIXTURES / c for c in casas] if casas else sorted(p for p in FIXTURES.iterdir() if p.is_dir())
    chave = _chave()
    with httpx.Client(timeout=60) as client:
        for imagem in (i for pasta in pastas for i in _imagens(pasta)):
            pasta_casa = imagem.parent.parent
            (pasta_casa / "vision").mkdir(exist_ok=True)
            destino = pasta_casa / "vision" / f"{imagem.parent.name}__{imagem.stem}.json"
            if destino.exists() and not refazer:
                print("já gravada:", destino.name)
                continue
            corpo = {"requests": [{
                "image": {"content": base64.b64encode(imagem.read_bytes()).decode()},
                "features": [{"type": "TEXT_DETECTION"}],
            }]}
            resposta = client.post(f"{URL}?key={chave}", json=corpo)
            if resposta.status_code >= 400:
                sys.exit(f"Erro da Vision em {imagem.name}: HTTP {resposta.status_code}\n{resposta.text[:500]}")
            anotacoes = resposta.json().get("responses", [{}])[0].get("textAnnotations", [])
            largura, altura = Image.open(imagem).size
            destino.write_text(
                json.dumps({"largura": largura, "altura": altura, "anotacoes": anotacoes}, ensure_ascii=False, indent=1),
                encoding="utf-8",
            )
            print("gravada:", destino.name, f"({len(anotacoes)} anotações)")


if __name__ == "__main__":
    main()
