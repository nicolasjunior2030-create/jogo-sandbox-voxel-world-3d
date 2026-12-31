# Voxel World 3D

Sandbox 3D de blocos com sobrevivência, mineração, construção, crafting,
criaturas, vilas, clima, três dimensões e multiplayer em rede local, feito em
**Godot 4.8** (GDScript, renderizador Compatibility) para Android, Linux,
Windows e navegador. Em português (Brasil) e inglês. Código, texturas,
modelos e sons são originais.

O estado detalhado, a auditoria, os testes, o que falta e as limitações estão
em [DEVELOPMENT.md](DEVELOPMENT.md).

## Como abrir e rodar
1. Instale o Godot 4.8 (versão padrão, sem .NET).
2. Abra `project.godot` no editor e pressione F5. Pela linha de comando:
   `godot --path .`

As versões prontas (APK, Linux, Windows, navegador) são geradas com os
comandos de "Exportar", abaixo, e ficam em `build/`, que não vai para o git.

## Controles

**Toque (Android e navegador no celular)**
- Lado esquerdo: joystick. Empurrar até a borda faz correr.
- Lado direito: arraste para olhar. Toque rápido usa ou coloca um bloco
  (ou ataca, se houver uma criatura na mira). Segure para minerar.
- Botões: Pular (duplo toque voa no modo criativo), Agachar, Correr,
  Quebrar, Usar, Inventário, Soltar (segure para soltar a pilha), Chat e
  Pausa. Segurar "Usar" continua colocando blocos.
- Ao construir, uma cópia translúcida mostra onde o bloco vai ficar; ela fica
  vermelha quando o lugar não é permitido, e tocar ali explica o motivo.
- No inventário, arraste um item para outro espaço; segure e arraste para
  levar metade da pilha.
- O botão Voltar do Android fecha a tela aberta ou abre a pausa.
- Na pausa, em Configurações → Controles, dá para mudar tamanho, opacidade,
  modo canhoto, sensibilidade, inversão, a prévia do bloco e a posição dos
  botões. Se a câmera ainda girar demais ou de menos, mude "Sensibilidade do
  toque" (padrão 0,16).

**Teclado e mouse**

| Ação | Tecla |
|---|---|
| Mover | WASD ou setas |
| Pular / voar | Espaço |
| Agachar | Shift |
| Correr | Ctrl |
| Quebrar / atacar | Botão esquerdo |
| Usar / colocar | Botão direito (segure para colocar vários) |
| Barra rápida | 1–9 ou roda do mouse |
| Inventário | E (arraste itens com o mouse) |
| Soltar item | Q |
| Chat / comando | T / `/` |
| Jogadores online | Tab |
| Captura de tela | F2 |
| Depuração | F3 |
| Salvar | F5 |
| Esconder HUD | F1 |
| Pausa | Esc |

Comandos de chat (em português ou inglês): `/ajuda`, `/semente`, `/tempo`,
`/clima`, `/modo`, `/tp`, `/dar`, `/dificuldade`, `/regra`, `/salvar`,
`/spawn`, `/dimensao`.

**Placas:** fabrique (6 tábuas + 1 graveto) e coloque no chão ou numa
parede; o editor de texto abre na hora. Toque na placa para editar de novo.

## Configurações úteis
- **Idioma / Language** (Configurações → Jogo): Português (Brasil) ou
  English. A troca vale na hora.
- **Economia de bateria** (Configurações → Gráficos): limita a 30 FPS (20 com
  o jogo em segundo plano), a distância a 4 chunks e a resolução a 75 %, e
  reduz partículas e criaturas. Ao desligar, as suas escolhas voltam.
- **Chuva e neve** (Configurações → Gráficos) liga ou desliga o efeito na
  tela; o clima continua acontecendo.

## Multiplayer
1. O anfitrião vai em Multiplayer → "Hospedar um mundo", escolhe o mundo e a
   porta (padrão 24680) e toca em "Hospedar". Um mundo já aberto também pode
   ser liberado pela pausa: "Abrir para multiplayer".
2. Na mesma rede Wi-Fi, o jogo aparece sozinho na lista "Jogos na sua rede"
   dos amigos: basta tocar nele.
3. Também dá para entrar pelo **código da sala** (por exemplo
   `FW00-00B0-E8R`), mostrado na tela do anfitrião e no menu de pausa, ou
   pelo IP e porta, no campo "Ou digite o código da sala ou o endereço". Na
   pausa, "Copiar convite" copia um texto com o código.
4. Se a conexão cair, o jogo tenta reconectar sozinho e o jogador volta com o
   inventário e a posição de antes.

Limites:
- O código da sala e a lista de jogos funcionam **na mesma rede**. Pela
  internet, o anfitrião precisa abrir a porta UDP no roteador e passar o IP
  público. Não há servidor de retransmissão.
- Não há multiplayer na versão para navegador (navegadores não usam UDP).
- Até agora o multiplayer foi testado entre dois processos na mesma
  máquina. O teste entre dois aparelhos ainda não foi feito.

## Testes
```bash
godot --headless --import --path .     # depois de criar scripts ou assets novos
T="godot --headless --path . res://tests/runner.tscn -- --test=res://tests"
$T/test_compile.gd
$T/test_gameplay.gd
$T/test_settings.gd
$T/test_systems.gd
$T/test_touch.gd
$T/test_weather.gd
$T/test_building.gd
$T/test_jungle.gd
$T/test_signs.gd
$T/test_inventory_drag.gd
$T/test_lan.gd
$T/test_lang.gd
tests/run_mp_test.sh                   # anfitrião + cliente reais via ENet em 127.0.0.1
python3 tools/i18n.py check            # todo texto da interface tem tradução
# capturas (precisam de renderizador real; num servidor sem tela use xvfb-run);
# acrescente "--lang=en" depois do teste para tirá-las em inglês
xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_game.gd
# versão para navegador (Node com Playwright): cria um mundo, salva, recarrega a página e continua
node tests/web_test.js file://$PWD/build/VoxelWorld3D.html /tmp/web_shots
```
Cada teste termina com `RUNNER: ... finished with N failure(s)`.

## Exportar
Todos os comandos rodam na pasta do projeto e precisam dos templates de
exportação do Godot 4.8.
- **Android (APK de depuração):** configure em Editor → Configurações do
  Editor → Export → Android o caminho do SDK Android, o Java 17+ e a keystore
  de depuração. Depois:
  `godot --headless --path . --export-debug "Android" build/VoxelWorld3D-debug.apk`
- **Android (release):** crie uma keystore de release
  (`keytool -genkeypair -keystore release.keystore ...`) e informe-a no
  preset Android pelo editor. O Godot guarda as senhas em
  `.godot/export_credentials.cfg`, que fica fora do git. Depois rode
  `--export-release "Android" ...`. Nunca faça commit da keystore.
- **Linux / Windows:**
  `godot --headless --path . --export-release "Linux" build/linux/VoxelWorld3D.x86_64`
  ou `--export-release "Windows" build/windows/VoxelWorld3D.exe`.
- **Navegador:**
  ```bash
  godot --headless --path . --export-release "Web" build/web/index.html
  python3 tools/web_pack.py build/web        # dados do jogo em JSON (index.pck.json)
  python3 tools/web_single.py build/web build/VoxelWorld3D.html   # opcional: um único HTML
  ```
  A pasta `build/web` pode ser servida por qualquer servidor estático
  (`python3 -m http.server --directory build/web`). O arquivo
  `build/VoxelWorld3D.html` (cerca de 16 MB) abre direto do disco, sem
  servidor, no Chrome, Edge ou Firefox. Os mundos ficam guardados no
  navegador.
- `python3 tools/pck_audit.py build/web/index.pck` confere se cada script
  compilado do pacote tem o código-fonte no projeto.

## Traduções
Os textos são escritos em português no código, e
`resources/i18n/en.json` traz a versão em inglês de cada um.
- `python3 tools/i18n.py missing` lista os textos novos sem tradução;
  `check` falha se faltar alguma ou se um texto montado com valores não
  passar pela tradução; `unused` lista traduções que sobraram.
- Texto com valores deve usar `Lang.fmt("Dia %d", [n])`; uma mensagem que vai
  pela rede usa `Lang.pack(...)`, para cada jogador ler no próprio idioma.
- Hoje o jogo carrega só a tabela inglesa. Para um idioma novo é preciso
  criar `resources/i18n/<código>.json` com as mesmas chaves, acrescentar o
  idioma em `Lang.LANGUAGES`, fazer `Lang.apply()` (em `scripts/ui/lang.gd`)
  carregar a tabela do idioma escolhido e apontar `tools/i18n.py` para o
  arquivo novo.

## Regenerar os assets
Texturas, sons e dados são gerados por scripts Python (precisam de numpy,
Pillow e ffmpeg com libvorbis):
```bash
python3 tools/gen_data.py       # blocks.json, items.json, recipes.json
python3 tools/gen_textures.py   # atlas de blocos, itens, ícones e UI
python3 tools/gen_audio.py      # efeitos, ambiente e música (.ogg)
godot --headless --import --path .
```

## Estrutura
```
autoload/    singletons (Registry, Settings, Audio, Game, Net, Log, SaveManager)
scenes/      cenas (menu principal, jogo)
scripts/     world/ player/ creatures/ crafting/ inventory/ ui/ multiplayer/ saving/
shaders/     blocos, céu, nuvens, chuva, água, entidades, mão, prévia
assets/      texturas, áudio e materiais gerados
resources/   dados de blocos, itens, receitas e traduções (JSON)
web/         página inicial da versão para navegador
tests/       testes automatizados e capturas
tools/       geradores de assets, empacotamento web, auditoria e traduções
```

## Licença dos assets
Todo o conteúdo foi criado para este projeto: texturas e sons são gerados
proceduralmente pelos scripts em `tools/`, e os modelos das criaturas são
montados por código. Não há arquivos de outros jogos.
