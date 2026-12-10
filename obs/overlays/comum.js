const PARAMS = new URLSearchParams(location.search);

function param(nome, padrao = "") {
	const v = PARAMS.get(nome);
	return v === null ? padrao : v;
}

const CORES = ["accent", "info", "success", "danger", "warning", "p1", "p2", "text"];

function aplicarCor(el, nome) {
	const cor = CORES.includes(nome) ? nome : "accent";
	el.style.setProperty("--cor", `var(--${cor})`);
}

function preencher(id, texto) {
	const el = document.getElementById(id);
	el.textContent = texto;
	if (!texto) el.style.display = "none";
}
