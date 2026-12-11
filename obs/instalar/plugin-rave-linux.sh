#!/usr/bin/env bash
# Chamado pelo instalador do central, depois de conferir que o OBS está fechado.

instalar_plugin_rave() {
	local fonte="$DESTINO/plugins/alternar-rave"
	local build="$fonte/build"
	local prefixo="${XDG_DATA_HOME:-$HOME/.local/share}/obs-studio/plugins/robocode-rave"
	local antigo="$CFG/plugins/robocode-rave/bin/64bit/robocode-rave.so"
	local versao
	local faltam=0

	[ "$(getconf LONG_BIT)" = 64 ] || erro "O plugin da Rave requer um OBS de 64 bits."
	[ -f "$fonte/CMakeLists.txt" ] || erro "Código do plugin da Rave não encontrado em $fonte."
	versao=$(obs --version 2>/dev/null) || erro "Não foi possível verificar a versão do OBS."
	[[ "$versao" =~ OBS[[:space:]]Studio[[:space:]]-[[:space:]]([0-9]+)\. ]] ||
		erro "Não foi possível identificar a versão do OBS: $versao"
	[ "${BASH_REMATCH[1]}" -ge 33 ] ||
		erro "O plugin da Rave requer OBS Studio 33 ou mais recente para usar o novo formato de plugins."

	mkdir -p "$build"
	if ! command -v cmake >/dev/null 2>&1; then
		faltam=1
	elif ! cmake -S "$fonte" -B "$build" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF 2>&1 | tee "$build/robocode-configure.log"; then
		if grep -Eqi 'Could NOT find|Could not find a package configuration file|No CMAKE_CXX_COMPILER|CMAKE_CXX_COMPILER not set' "$build/robocode-configure.log"; then
			faltam=1
		else
			erro "Falha ao configurar o plugin da Rave; consulte $build/robocode-configure.log."
		fi
	fi
	if [ "$faltam" = 1 ]; then
		if [ "$SEM_SISTEMA" = 1 ]; then
			erro "Faltam ferramentas ou bibliotecas para compilar o plugin da Rave. Instale CMake, compilador C++, SDK do OBS, Qt 6 e SIMDe; rode novamente."
		fi
		aviso "Faltam dependências para compilar o plugin da Rave; vou instalá-las."
		if command -v pacman >/dev/null 2>&1; then
			sudo -A pacman -S --needed --noconfirm cmake gcc obs-studio qt6-base simde
		elif command -v apt-get >/dev/null 2>&1; then
			sudo -A apt-get update
			sudo -A apt-get install -y cmake build-essential libobs-dev qt6-base-dev libsimde-dev
		elif command -v dnf >/dev/null 2>&1; then
			sudo -A dnf install -y cmake gcc-c++ obs-studio-devel qt6-qtbase-devel simde-devel
		else
			erro "Instale CMake, compilador C++, SDK do OBS, Qt 6 e SIMDe e rode novamente."
		fi
		cmake -S "$fonte" -B "$build" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF ||
			erro "Não foi possível configurar o plugin da Rave; confira se o SDK e o Qt correspondem ao OBS instalado."
	fi

	cmake --build "$build" --config Release --target robocode-rave ||
		erro "Falha ao compilar o plugin da Rave."
	cmake --install "$build" --config Release --prefix "$prefixo" ||
		erro "Falha ao instalar o plugin da Rave em $prefixo."
	[ -f "$prefixo/robocode-rave.so" ] ||
		erro "O arquivo do plugin da Rave não foi instalado em $prefixo."
	if [ -f "$antigo" ]; then
		rm -f -- "$antigo" || erro "Não foi possível remover o plugin antigo em $antigo."
	fi
	ok "plugin da Rave compilado e instalado em $prefixo"
}
