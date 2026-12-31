"""A conta da banca: banco + casas sempre fecham com a banca.

    banca = inicial + lucro das apostas + aportes − retiradas
    casa  = depósitos − saques + ajustes + lucro das apostas na casa
    banco = banca − soma das casas

Roda a API de verdade num sqlite temporário (nunca no banco de produção).
"""
import os
import tempfile

_db = os.path.join(tempfile.mkdtemp(), "teste_banca.db")
os.environ["DATABASE_URL"] = "sqlite:///" + _db.replace("\\", "/")

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402


@pytest.fixture(scope="module")
def api():
    c = TestClient(app)
    token = c.post("/auth/registrar", json={"nome_usuario": "teste_banca", "senha": "senha123"}).json()["token"]
    h = {"Authorization": "Bearer " + token}

    def ok(r):
        assert r.status_code < 400, (r.status_code, r.text)
        return r.json()

    class Api:
        def get(self, url):
            return ok(c.get(url, headers=h))

        def post(self, url, **json):
            return ok(c.post(url, json=json, headers=h))

        def post_cru(self, url, **json):
            return c.post(url, json=json, headers=h)

        def delete(self, url):
            return ok(c.delete(url, headers=h))

        def put(self, url, **json):
            return ok(c.put(url, json=json, headers=h))

    a = Api()
    a.put("/configuracao/", banca_inicial=1000)
    for casa, valor, res in [("CasaA", 100, "green"), ("CasaB", 50, "red"), ("CasaVelha", 40, "green")]:
        a.post("/apostas/", casa_de_apostas=casa, odd=2.0 if casa != "CasaVelha" else 1.5, valor_apostado=valor, resultado=res)
    a.casas = {x["nome"]: x["id"] for x in a.get("/casas/")}
    a.post("/movimentacoes/", tipo="deposito", casa_id=a.casas["CasaA"], valor=300)
    a.post("/movimentacoes/", tipo="deposito", casa_id=a.casas["CasaB"], valor=200)
    a.post("/movimentacoes/", tipo="saque", casa_id=a.casas["CasaA"], valor=150)
    return a


def _distribuicao(api):
    d = api.get("/movimentacoes/banca-por-localizacao")
    casas = {x["casa"]: x["valor"] for x in d["casas"]}
    assert round(d["banco"] + sum(casas.values()), 2) == round(d["total"], 2)  # sempre fecha
    return d, casas


def test_fluxo_completo(api):
    # lucro: A +100, B −50, Velha +20 → banca 1070
    d, casas = _distribuicao(api)
    assert d["total"] == pytest.approx(1070)
    assert casas == pytest.approx({"CasaA": 250, "CasaB": 150, "CasaVelha": 20})
    assert d["banco"] == pytest.approx(650)

    # aporte e retirada mexem na banca e no banco, não nas casas
    api.post("/movimentacoes/", tipo="aporte", valor=100)
    api.post("/movimentacoes/", tipo="retirada", valor=50)
    d, casas = _distribuicao(api)
    assert (d["total"], d["banco"]) == pytest.approx((1120, 700))
    assert casas["CasaB"] == pytest.approx(150)

    # ajuste: a casa passa a ter o saldo real; a diferença vai pro banco
    aj = api.post("/movimentacoes/", tipo="ajuste", casa_id=api.casas["CasaB"], saldo_informado=120)
    assert (aj["saldo_app"], aj["saldo_informado"], aj["valor"]) == pytest.approx((150, 120, -30))
    d, casas = _distribuicao(api)
    assert (d["total"], d["banco"], casas["CasaB"]) == pytest.approx((1120, 730, 120))

    # as outras telas usam os mesmos números
    assert api.get("/apostas/resumo")["banca_atual"] == pytest.approx(1120)
    por_casa = {x["casa"]: x["banca_atual"] for x in api.get("/apostas/resumo-por-casa")}
    assert por_casa["CasaB"] == pytest.approx(120)

    # o histórico junta os tipos e o ajuste sai com o tipo certo
    tipos = [m["tipo"] for m in api.get("/movimentacoes/")]
    assert sorted(set(tipos)) == ["ajuste", "aporte", "deposito", "retirada", "saque"]

    # apagar o ajuste volta ao estado anterior
    api.delete(f"/movimentacoes/{aj['id']}?tipo=ajuste")
    d, casas = _distribuicao(api)
    assert (d["banco"], casas["CasaB"]) == pytest.approx((700, 150))


def test_validacoes(api):
    assert api.post_cru("/movimentacoes/", tipo="aporte").status_code == 422  # sem valor
    assert api.post_cru("/movimentacoes/", tipo="deposito", valor=10).status_code == 422  # sem casa
    assert api.post_cru("/movimentacoes/", tipo="ajuste", casa_id=api.casas["CasaA"]).status_code == 422  # sem saldo
