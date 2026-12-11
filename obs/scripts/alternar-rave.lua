-- Mantido apenas para impedir que coleções antigas carreguem o alternador inseguro.
obs = obslua

function script_description()
    return "Este script foi desativado porque podia travar o OBS. Remova-o e instale o plugin " ..
        "nativo Robocode Rave (obs/plugins/alternar-rave)."
end

function script_load()
    obs.script_log(obs.LOG_WARNING,
        "alternar-rave.lua está desativado; instale o plugin nativo Robocode Rave.")
end
