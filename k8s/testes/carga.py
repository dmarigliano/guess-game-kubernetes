"""Exercita /api/health pela porta local do frontend durante três minutos."""
import argparse
import http.client
import time
from concurrent.futures import ThreadPoolExecutor


def consultar(porta, fim):
    sucessos = falhas = 0
    conexao = http.client.HTTPConnection("127.0.0.1", porta, timeout=5)
    try:
        while time.monotonic() < fim:
            inicio = time.monotonic()
            try:
                conexao.request("GET", "/api/health")
                resposta = conexao.getresponse()
                resposta.read()
                if resposta.status == 200:
                    sucessos += 1
                else:
                    falhas += 1
            except (OSError, http.client.HTTPException):
                falhas += 1
                conexao.close()
            time.sleep(max(0, 0.05 - (time.monotonic() - inicio)))
    finally:
        conexao.close()
    return sucessos, falhas


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--porta", type=int, default=18081)
    args = parser.parse_args()
    fim = time.monotonic() + 180
    print("Até 300 consultas por segundo por 180 s. Acompanhe o HPA no outro terminal.", flush=True)
    with ThreadPoolExecutor(max_workers=15) as pool:
        tarefas = [pool.submit(consultar, args.porta, fim) for _ in range(15)]
        resultados = [tarefa.result() for tarefa in tarefas]
    acertos, erros = map(sum, zip(*resultados))
    print(f"Consultas com HTTP 200: {acertos}. Falhas: {erros}.")
    raise SystemExit(0 if acertos and not erros else 1)
