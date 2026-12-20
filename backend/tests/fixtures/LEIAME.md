# Prints de treino do OCR

Cada casa tem uma pasta aqui com prints reais pra calibrar o leitor dela
(`app/casas_ocr/`). As imagens e os gabaritos são pessoais (valores e IDs de
apostas), então **ficam fora do git**: só as pastas vazias (`.gitkeep`) são
versionadas. Quem quiser treinar coloca as próprias prints.

```
tests/fixtures/<casa>/          # mesmo nome usado no registro de app/casas_ocr/__init__.py
    prints/print1.png           # print inteira, com várias apostas
    uma_aposta/print1_aposta1.png  # (opcional) recorte com só a 1ª aposta da print1
    vision/                     # gerado pelo gravar_vision.py, não mexer
    esperado.json               # gabarito
```

`esperado.json` — pra cada print, as apostas na ordem em que aparecem
(de cima pra baixo). Os recortes `uma_aposta/<print>_aposta<N>` usam a
N-ésima aposta da lista da sua print.

```json
{
  "prints": {
    "print1.png": [
      {"descricao": "Fulham (+1,5) - Handicap - Fulham vs. Brentford",
       "odd": 1.50, "valor": 50.00, "retorno": 75.00,
       "resultado": "red", "data": "2026-12-12"},
      {"ignorada": true}
    ]
  }
}
```

- `retorno`: numa green, o que a casa pagou; senão, valor × odd.
- `resultado`: `green`, `red` ou `aberto`.
- `{"ignorada": true}`: aposta devolvida/anulada, que o leitor deve pular.
- `data`: as prints não mostram o ano; os testes usam 2026 (`HOJE` em
  `test_ocr_99play.py`).

## Treinar

De dentro de `backend/`, com `GOOGLE_VISION_API_KEY` no `backend/.env`:

```
python tests/gravar_vision.py <casa>      # lê as imagens na Vision uma vez só (gasta cota)
python -m pytest tests -q                 # compara o leitor com o gabarito
```

Ajuste as regras em `app/casas_ocr/casa_<casa>.py` até os testes passarem.
Imagem nova ou trocada: `python tests/gravar_vision.py <casa> --refazer`.
