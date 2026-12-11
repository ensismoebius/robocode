#include "alternador.hpp"

#include <algorithm>
#include <utility>

Alternador::Alternador(CenaAtual atual, TrocarCena trocar)
    : cena_atual(std::move(atual)), trocar_cena(std::move(trocar))
{
    timer.setSingleShot(true);
    timer.setTimerType(Qt::PreciseTimer);
    QObject::connect(&timer, &QTimer::timeout, &timer, [this] { disparar(); });
}

void Alternador::configurar(const Configuracao &nova_config)
{
    config = nova_config;
    agendar();
}

void Alternador::iniciar()
{
    iniciado = true;
    agendar();
}

void Alternador::parar()
{
    iniciado = false;
    timer.stop();
}

void Alternador::cena_alterada()
{
    agendar();
}

void Alternador::agendar()
{
    timer.stop();
    if (!iniciado || !config.ativo || config.rave.isEmpty() || config.camera.isEmpty() ||
        config.rave == config.camera)
        return;

    const QString atual = cena_atual();
    if (atual != config.rave && atual != config.camera)
        return;

    const int minimo = std::max(1, std::min(config.minimo_ms, config.maximo_ms));
    const int maximo = std::max(minimo, config.maximo_ms);
    std::uniform_int_distribution<int> intervalo(minimo, maximo);
    timer.start(intervalo(aleatorio));
}

void Alternador::disparar()
{
    if (!iniciado || !config.ativo)
        return;

    const QString atual = cena_atual();
    QString destino;
    if (atual == config.rave)
        destino = config.camera;
    else if (atual == config.camera)
        destino = config.rave;
    else
        return;

    if (trocar_cena(destino))
        agendar();
}
