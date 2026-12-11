#include "alternador.hpp"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QThread>
#include <QTimer>

#include <cstdlib>
#include <iostream>

static void verificar(bool condicao, const char *mensagem)
{
    if (!condicao) {
        std::cerr << mensagem << '\n';
        std::exit(1);
    }
}

static void esperar(int milissegundos)
{
    QEventLoop loop;
    QTimer::singleShot(milissegundos, &loop, &QEventLoop::quit);
    loop.exec();
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QString atual = "RAVE";
    int trocas = 0;
    bool destino_existe = true;
    QElapsedTimer desde_inicio;
    Alternador *referencia = nullptr;
    Alternador alternador(
        [&] { return atual; },
        [&](const QString &destino) {
            verificar(QThread::currentThread() == app.thread(), "Troca fora da thread da interface");
            ++trocas;
            if (trocas == 1)
                verificar(desde_inicio.elapsed() >= 80, "Troca antes do intervalo mínimo");
            if (!destino_existe)
                return false;
            atual = destino;
            referencia->cena_alterada();
            return true;
        });
    referencia = &alternador;

    Configuracao config;
    config.ativo = true;
    config.camera = "CAMERA";
    config.minimo_ms = 80;
    config.maximo_ms = 80;
    alternador.configurar(config);
    desde_inicio.start();
    alternador.iniciar();
    esperar(110);
    verificar(trocas == 1 && atual == "CAMERA", "Não alternou da Rave para a câmera");
    esperar(100);
    verificar(trocas == 2 && atual == "RAVE", "Não alternou da câmera para a Rave");

    atual = "INTERVALO";
    alternador.cena_alterada();
    esperar(110);
    verificar(trocas == 2, "Alternou durante uma cena não selecionada");

    atual = "RAVE";
    alternador.cena_alterada();
    esperar(40);
    atual = "INTERVALO";
    alternador.cena_alterada();
    esperar(100);
    verificar(trocas == 2, "Não cancelou a troca ao sair da cena");

    atual = "RAVE";
    destino_existe = false;
    alternador.cena_alterada();
    esperar(110);
    verificar(trocas == 3 && atual == "RAVE", "Não tentou trocar para a cena ausente");
    esperar(110);
    verificar(trocas == 3, "Continuou tentando com a cena ausente");
    destino_existe = true;
    alternador.cena_alterada();
    esperar(110);
    verificar(trocas == 4 && atual == "CAMERA", "Não retomou após a cena ser criada");

    config.ativo = false;
    alternador.configurar(config);
    esperar(110);
    verificar(trocas == 4, "Alternou após desativação");

    config.ativo = true;
    alternador.configurar(config);
    alternador.parar();
    esperar(110);
    verificar(trocas == 4, "Alternou após parar");
    return 0;
}
