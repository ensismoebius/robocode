# Alternar cenas da Rave para OBS

Plugin nativo que alterna entre duas cenas do programa em intervalos aleatórios.
Ao mudar para outra cena, ele pausa; ao voltar, reinicia o intervalo. Também
funciona no modo estúdio. Os ajustes são guardados por coleção de cenas.

Os instaladores do central compilam e instalam o plugin e o deixam ativado na
coleção Robocode. Nas demais coleções ele começa **desativado**.

Os modelos do central ainda não contêm a cena de transmissão `RAVE` (a cena
`TESTE RAVE` é apenas para testes e não deve ir ao ar). Crie a cena `RAVE`
com as fontes desejadas; a alternância só funciona depois disso.

O envio de áudio ao Raspberry Pi é feito pelo script `rave-raspberry.lua`, não
pelo plugin de alternância. Em **Ferramentas > Scripts**, configure o IP e os
nomes das cenas usados pelo plugin; sem transmissão, o script envia o áudio
nessas cenas e em `TESTE RAVE`.

O Linux instala as dependências de compilação pelo gerenciador de pacotes quando
faltam, exceto com `--sem-sistema`. No Windows, é necessário preparar antes
CMake, Visual Studio C++ Build Tools, SDK de desenvolvimento do OBS e Qt 6
compatíveis, com os caminhos dos SDKs em `CMAKE_PREFIX_PATH`. O instalador
interrompe com uma mensagem se não conseguir compilar; ele não baixa esses
SDKs. `-SemInstalar` também não instala dependências.
No Windows, a instalação do plugin em `C:\ProgramData` requer permissão de
administrador, inclusive com `-SemInstalar`.

## Linux (OBS instalado no sistema)

São necessários OBS Studio 33 ou mais recente, CMake, um compilador C++17, os arquivos de desenvolvimento do
OBS Studio e do frontend, Qt 6 Widgets e SIMDe. Use o SDK e a versão do Qt
correspondentes à instalação do OBS; o plugin deve ter a mesma arquitetura.

Com o OBS fechado, na raiz deste repositório:

```sh
cmake -S obs/plugins/alternar-rave -B obs/plugins/alternar-rave/build -DCMAKE_BUILD_TYPE=Release
cmake --build obs/plugins/alternar-rave/build
ctest --test-dir obs/plugins/alternar-rave/build --output-on-failure
cmake --install obs/plugins/alternar-rave/build --prefix "${XDG_DATA_HOME:-$HOME/.local/share}/obs-studio/plugins/robocode-rave"
```

O instalador remove a cópia antiga de
`${XDG_CONFIG_HOME:-$HOME/.config}/obs-studio/plugins/robocode-rave/bin/64bit/robocode-rave.so`
após instalar o novo arquivo. Esse caminho é para o OBS instalado no sistema,
não para o Flatpak. Não copie um
binário compilado para outra versão do OBS ou de Qt sem verificar compatibilidade.
No Windows, o código também pode ser compilado com o SDK e Qt da versão do OBS.
Instale o DLL em `%ProgramData%\obs-studio\plugins\robocode-rave\robocode-rave.dll`
([estrutura atual do OBS](https://obsproject.com/kb/legacy-plugin-developer-info)).
Em uma instalação portátil, use `plugins\robocode-rave\robocode-rave.dll` na
raiz do OBS portátil; o instalador do central só configura o OBS instalado em
Program Files. A compilação no Windows não foi validada aqui. O OBS deve suportar
o novo layout de plugins.

## Ativação e migração

1. Remova `alternar-rave.lua` em **Ferramentas → Scripts**. Cópias antigas
   continuam inseguras: atualizar apenas o repositório não as remove do OBS.
2. Reinicie o OBS, escolha a coleção e abra **Ferramentas → Alternar cenas da
   Rave**.
3. Confira **Ativar alternância automática**, as cenas e os intervalos, e
   confirme. Nas demais coleções, marque a opção para ativá-la.

Os padrões são `RAVE`, `CÂMERA GERAL` e 8–25 segundos. Configurações antigas do
script Lua não são importadas automaticamente. O arquivo Lua incluído no
repositório é apenas um aviso inativo, para evitar o travamento se uma coleção
antiga apontar para ele.
