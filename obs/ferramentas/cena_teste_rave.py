"""Põe numa coleção do OBS do central a cena TESTE RAVE, para testar o Raspberry Pi da Rave à mão.

A cena toca obs/sons/teste-rave.ogg (batida sintética de 128 BPM, com pausa e drop) e mostra a tela
de intervalo com o aviso de teste. Com ela no programa, sem transmitir, o script
obs/scripts/rave-raspberry.lua manda o som para o Pi.

Pode rodar de novo: troca a cena antiga pela nova. Uso:
    ~/.venv/bin/python cena_teste_rave.py COLECAO.json                  # modelos: __OBS_URL__ e __OBS_DIR__
    ~/.venv/bin/python cena_teste_rave.py COLECAO.json --pasta ~/obs    # coleção de verdade (pasta com overlays/ e sons/)
"""
import argparse, copy, json, uuid
from pathlib import Path
from urllib.parse import quote, quote_plus

CENA = "TESTE RAVE"
MUSICA = "Música teste Rave"
TELA = "Tela teste Rave"
TEXTOS = {
    "titulo": "TESTE DA RAVE",
    "sub": "FORA DO AR",
    "msgs": "Tocando a música de teste (128 BPM)|O Raspberry Pi deve pulsar com a batida|"
            "Não use esta cena transmitindo: a música iria para o ar",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("colecao")
    ap.add_argument("--pasta", help="pasta obs de verdade (sem isto, usa __OBS_URL__ e __OBS_DIR__)")
    a = ap.parse_args()
    if a.pasta:
        pasta = Path(a.pasta).expanduser().resolve()
        url, dir_ = "file://" + quote(str(pasta)), str(pasta)
    else:
        url, dir_ = "__OBS_URL__", "__OBS_DIR__"

    arq = Path(a.colecao)
    d = json.loads(arq.read_text(encoding="utf-8"))
    musica_anterior = next((s for s in d["sources"] if s["name"] == MUSICA), {})
    d["sources"] = [s for s in d["sources"] if s["name"] not in (CENA, MUSICA, TELA)]
    d["scene_order"] = [c for c in d["scene_order"] if c["name"] != CENA]
    n = {s["name"]: s for s in d["sources"]}

    # tela: a de intervalo, com os textos do teste
    tela = copy.deepcopy(n["Intervalo"])
    tela.update(name=TELA, uuid=str(uuid.uuid4()), hotkeys={}, filters=[])
    tela["settings"]["url"] = url + "/overlays/intervalo.html?" + "&".join(
        f"{k}={quote_plus(v)}" for k, v in TEXTOS.items())

    # Preserva o UUID porque outras cenas podem usar a mesma fonte.
    musica = copy.deepcopy(n["Música intervalo"])
    musica.update(name=MUSICA, uuid=musica_anterior.get("uuid") or str(uuid.uuid4()), hotkeys={}, filters=[], muted=False, volume=1.0,
                  monitoring_type=0)
    musica["settings"] = {"is_local_file": True, "local_file": dir_ + "/sons/teste-rave.ogg", "looping": True,
                          "restart_on_activate": True, "close_when_inactive": True, "hw_decode": False}

    # cena: copia a INTERVALO (mesmo tamanho e posição), sem a tecla F7 dela
    cena = copy.deepcopy(n["INTERVALO"])
    cena.update(name=CENA, uuid=str(uuid.uuid4()), hotkeys={}, filters=[])
    modelo = cena["settings"]["items"][0]
    itens = []
    for i, f in enumerate((musica, tela), 1):
        it = copy.deepcopy(modelo)
        it.update(name=f["name"], source_uuid=f["uuid"], id=i, visible=True)
        itens.append(it)
    cena["settings"].update(items=itens, id_counter=len(itens))

    d["sources"] += [musica, tela, cena]
    # na lista, depois de INTERVALO (antes da cena oculta ÁUDIO VOZES, se houver)
    pos = next((i + 1 for i, c in enumerate(d["scene_order"]) if c["name"] == "INTERVALO"), len(d["scene_order"]))
    d["scene_order"].insert(pos, {"name": CENA})
    arq.write_text(json.dumps(d, ensure_ascii=False, indent=4), encoding="utf-8")
    print(f"ok: cena {CENA} em {arq}")


if __name__ == "__main__":
    main()
