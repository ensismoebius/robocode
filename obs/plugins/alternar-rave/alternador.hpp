#pragma once

#include <QTimer>
#include <QString>

#include <functional>
#include <random>

struct Configuracao {
    bool ativo = false;
    QString rave = QString::fromUtf8("RAVE");
    QString camera = QString::fromUtf8("CÂMERA GERAL");
    int minimo_ms = 8000;
    int maximo_ms = 25000;
};

class Alternador {
public:
    using CenaAtual = std::function<QString()>;
    using TrocarCena = std::function<bool(const QString &)>;

    Alternador(CenaAtual atual, TrocarCena trocar);
    void configurar(const Configuracao &config);
    void iniciar();
    void parar();
    void cena_alterada();

private:
    void agendar();
    void disparar();

    QTimer timer;
    Configuracao config;
    CenaAtual cena_atual;
    TrocarCena trocar_cena;
    std::mt19937 aleatorio{std::random_device{}()};
    bool iniciado = false;
};
