#include "alternador.hpp"

#include <obs-frontend-api.h>
#include <obs-module.h>

#include <QAction>
#include <QCheckBox>
#include <QComboBox>
#include <QDialog>
#include <QDialogButtonBox>
#include <QFormLayout>
#include <QMessageBox>
#include <QPointer>
#include <QSpinBox>
#include <QVBoxLayout>
#include <QWidget>

#include <algorithm>
#include <memory>

OBS_DECLARE_MODULE()
MODULE_EXPORT const char *obs_module_description(void)
{
    return "Alternância automática de cenas da Rave";
}

namespace {
constexpr const char *chave = "robocode-alternar-rave";
Configuracao config;
std::unique_ptr<Alternador> alternador;
QPointer<QAction> acao;

QString cena_atual()
{
    obs_source_t *cena = obs_frontend_get_current_scene();
    if (!cena)
        return {};
    const QString nome = QString::fromUtf8(obs_source_get_name(cena));
    obs_source_release(cena);
    return nome;
}

bool trocar_cena(const QString &nome)
{
    obs_frontend_source_list cenas = {};
    obs_frontend_get_scenes(&cenas);
    bool encontrada = false;
    for (size_t i = 0; i < cenas.sources.num; ++i) {
        obs_source_t *cena = cenas.sources.array[i];
        if (QString::fromUtf8(obs_source_get_name(cena)) == nome) {
            obs_frontend_set_current_scene(cena);
            encontrada = true;
            break;
        }
    }
    obs_frontend_source_list_free(&cenas);
    if (!encontrada)
        blog(LOG_WARNING, "[robocode-rave] Cena não encontrada: %s", nome.toUtf8().constData());
    return encontrada;
}

void ao_evento(obs_frontend_event evento, void *)
{
    switch (evento) {
    case OBS_FRONTEND_EVENT_FINISHED_LOADING:
    case OBS_FRONTEND_EVENT_SCENE_COLLECTION_CHANGED:
        alternador->iniciar();
        break;
    case OBS_FRONTEND_EVENT_SCENE_CHANGED:
    case OBS_FRONTEND_EVENT_SCENE_LIST_CHANGED:
        alternador->cena_alterada();
        break;
    case OBS_FRONTEND_EVENT_SCENE_COLLECTION_CHANGING:
    case OBS_FRONTEND_EVENT_EXIT:
        alternador->parar();
        break;
    case OBS_FRONTEND_EVENT_SCENE_COLLECTION_CLEANUP:
        alternador->parar();
        config = Configuracao{};
        alternador->configurar(config);
        break;
    default:
        break;
    }
}

void ao_salvar(obs_data_t *dados, bool salvar, void *)
{
    if (salvar) {
        obs_data_t *valores = obs_data_create();
        obs_data_set_bool(valores, "ativo", config.ativo);
        obs_data_set_string(valores, "cena_rave", config.rave.toUtf8().constData());
        obs_data_set_string(valores, "cena_camera", config.camera.toUtf8().constData());
        obs_data_set_int(valores, "min_seg", config.minimo_ms / 1000);
        obs_data_set_int(valores, "max_seg", config.maximo_ms / 1000);
        obs_data_set_obj(dados, chave, valores);
        obs_data_release(valores);
    } else {
        config = Configuracao{};
        obs_data_t *valores = obs_data_get_obj(dados, chave);
        if (valores) {
            obs_data_set_default_bool(valores, "ativo", false);
            obs_data_set_default_string(valores, "cena_rave", "RAVE");
            obs_data_set_default_string(valores, "cena_camera", "CÂMERA GERAL");
            obs_data_set_default_int(valores, "min_seg", 8);
            obs_data_set_default_int(valores, "max_seg", 25);
            config.ativo = obs_data_get_bool(valores, "ativo");
            config.rave = QString::fromUtf8(obs_data_get_string(valores, "cena_rave"));
            config.camera = QString::fromUtf8(obs_data_get_string(valores, "cena_camera"));
            config.minimo_ms = static_cast<int>(std::clamp<int64_t>(
                obs_data_get_int(valores, "min_seg"), 1, 600)) * 1000;
            config.maximo_ms = static_cast<int>(std::clamp<int64_t>(
                obs_data_get_int(valores, "max_seg"), 1, 600)) * 1000;
            obs_data_release(valores);
        }
        alternador->configurar(config);
    }
}

void configurar()
{
    QDialog dialog(static_cast<QWidget *>(obs_frontend_get_main_window()));
    dialog.setWindowTitle(QString::fromUtf8("Alternar cenas da Rave"));
    QVBoxLayout layout(&dialog);
    QFormLayout formulario;
    QCheckBox ativo(QString::fromUtf8("Ativar alternância automática"));
    ativo.setChecked(config.ativo);
    QComboBox rave;
    QComboBox camera;
    rave.setEditable(true);
    camera.setEditable(true);

    obs_frontend_source_list cenas = {};
    obs_frontend_get_scenes(&cenas);
    for (size_t i = 0; i < cenas.sources.num; ++i) {
        const QString nome = QString::fromUtf8(obs_source_get_name(cenas.sources.array[i]));
        rave.addItem(nome);
        camera.addItem(nome);
    }
    obs_frontend_source_list_free(&cenas);
    rave.setCurrentText(config.rave);
    camera.setCurrentText(config.camera);

    QSpinBox minimo;
    QSpinBox maximo;
    minimo.setRange(1, 600);
    maximo.setRange(1, 600);
    minimo.setValue(config.minimo_ms / 1000);
    maximo.setValue(config.maximo_ms / 1000);
    formulario.addRow(&ativo);
    formulario.addRow(QString::fromUtf8("Cena da Rave"), &rave);
    formulario.addRow(QString::fromUtf8("Cena da câmera geral"), &camera);
    formulario.addRow(QString::fromUtf8("Intervalo mínimo (segundos)"), &minimo);
    formulario.addRow(QString::fromUtf8("Intervalo máximo (segundos)"), &maximo);
    layout.addLayout(&formulario);
    QDialogButtonBox botoes(QDialogButtonBox::Ok | QDialogButtonBox::Cancel);
    layout.addWidget(&botoes);
    QObject::connect(&botoes, &QDialogButtonBox::rejected, &dialog, &QDialog::reject);
    QObject::connect(&botoes, &QDialogButtonBox::accepted, &dialog, [&] {
        if (rave.currentText().isEmpty() || camera.currentText().isEmpty() ||
            rave.currentText() == camera.currentText() || minimo.value() > maximo.value()) {
            QMessageBox::warning(&dialog, QString::fromUtf8("Configuração inválida"),
                                 QString::fromUtf8("Escolha duas cenas diferentes e um intervalo mínimo "
                                                   "menor ou igual ao máximo."));
            return;
        }
        dialog.accept();
    });

    char *colecao = obs_frontend_get_current_scene_collection();
    const QString colecao_inicial = QString::fromUtf8(colecao ? colecao : "");
    bfree(colecao);
    if (dialog.exec() != QDialog::Accepted)
        return;
    colecao = obs_frontend_get_current_scene_collection();
    const QString colecao_atual = QString::fromUtf8(colecao ? colecao : "");
    bfree(colecao);
    if (colecao_atual != colecao_inicial) {
        blog(LOG_WARNING, "[robocode-rave] A coleção mudou; configurações não foram aplicadas.");
        return;
    }

    config.ativo = ativo.isChecked();
    config.rave = rave.currentText();
    config.camera = camera.currentText();
    config.minimo_ms = minimo.value() * 1000;
    config.maximo_ms = maximo.value() * 1000;
    alternador->configurar(config);
    obs_frontend_save();
}
} // namespace

bool obs_module_load(void)
{
    alternador = std::make_unique<Alternador>(cena_atual, trocar_cena);
    obs_frontend_add_save_callback(ao_salvar, nullptr);
    obs_frontend_add_event_callback(ao_evento, nullptr);
    acao = static_cast<QAction *>(obs_frontend_add_tools_menu_qaction("Alternar cenas da Rave"));
    if (!acao) {
        blog(LOG_ERROR, "[robocode-rave] Não foi possível criar o menu de configuração.");
        obs_frontend_remove_event_callback(ao_evento, nullptr);
        obs_frontend_remove_save_callback(ao_salvar, nullptr);
        alternador.reset();
        return false;
    }
    QObject::connect(acao, &QAction::triggered, acao, [] { configurar(); });
    blog(LOG_INFO, "[robocode-rave] Plugin carregado.");
    return true;
}

void obs_module_unload(void)
{
    obs_frontend_remove_event_callback(ao_evento, nullptr);
    obs_frontend_remove_save_callback(ao_salvar, nullptr);
    delete acao.data();
    alternador.reset();
}
