import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

OBS = Path(__file__).resolve().parents[3]
MODELOS = OBS / "instalar" / "modelos"
FERRAMENTA = OBS / "ferramentas" / "cena_teste_rave.py"


def conferir_musica(colecao):
    fontes = {fonte["name"]: fonte for fonte in colecao["sources"]}
    musica = fontes["Música teste Rave"]
    camera = fontes["CÂMERA GERAL"]["settings"]
    teste = fontes["TESTE RAVE"]["settings"]
    itens_camera = [item for item in camera["items"] if item["name"] == musica["name"]]
    itens_teste = [item for item in teste["items"] if item["name"] == musica["name"]]
    assert len(itens_camera) == len(itens_teste) == 1
    assert itens_camera[0]["source_uuid"] == itens_teste[0]["source_uuid"] == musica["uuid"]
    assert itens_camera[0]["visible"] and itens_teste[0]["visible"]
    assert not musica["muted"] and musica["mixers"] & 1
    ids = [item["id"] for item in camera["items"]]
    assert len(ids) == len(set(ids)) and camera["id_counter"] >= max(ids)


class CenasInstalacaoTests(unittest.TestCase):
    def test_modelos_incluem_musica_na_camera_geral(self):
        for nome in ("central.json", "central-linux.json"):
            with self.subTest(modelo=nome), (MODELOS / nome).open(encoding="utf-8") as arquivo:
                conferir_musica(json.load(arquivo))

    def test_recriar_cena_de_teste_preserva_referencia_da_camera(self):
        for nome in ("central.json", "central-linux.json"):
            with self.subTest(modelo=nome), tempfile.TemporaryDirectory() as pasta:
                colecao = Path(pasta) / nome
                shutil.copyfile(MODELOS / nome, colecao)
                for _ in range(2):
                    subprocess.run([sys.executable, str(FERRAMENTA), str(colecao)], check=True, capture_output=True)
                    with colecao.open(encoding="utf-8") as arquivo:
                        conferir_musica(json.load(arquivo))


if __name__ == "__main__":
    unittest.main()
