# Voxel World 3D

Sandbox 3D de blocos com sobrevivência, mineração, construção, crafting,
criaturas, vilas, três dimensões e multiplayer em rede local, feito em
**Godot 4.8** (GDScript, renderizador Compatibility) para Android, Linux e
Windows. Código, texturas, modelos e sons são originais.

O estado detalhado, os testes e as limitações estão em
[DEVELOPMENT.md](DEVELOPMENT.md).

## Como abrir e rodar
1. Instale o Godot 4.8 (versão padrão, sem .NET).
2. Abra `project.godot` no editor e pressione F5. Pela linha de comando:
   `godot --path .`

## Controles

**Toque (Android)**
- Lado esquerdo: joystick. Empurrar até a borda faz correr.
- Lado direito: arraste para olhar. Toque rápido usa ou coloca um bloco
  (ou ataca, se houver uma criatura na mira). Segure para minerar.
- Botões: Pular (duplo toque voa no modo criativo), Agachar, Correr,
  Quebrar, Usar, Inventário, Soltar (segure para soltar a pilha), Chat e
  Pausa.
- O botão Voltar do Android fecha a tela aberta ou abre a pausa.
- Na pausa, em Configurações → Controles, dá para mudar tamanho, opacidade,
  modo canhoto, sensibilidade, inversão e a posição dos botões.

**Teclado e mouse**

| Ação | Tecla |
|---|---|
| Mover | WASD ou setas |
| Pular / voar | Espaço |
| Agachar | Shift |
| Correr | Ctrl |
| Quebrar / atacar | Botão esquerdo |
| Usar / colocar | Botão direito |
| Barra rápida | 1–9 ou roda do mouse |
| Inventário | E |
| Soltar item | Q |
| Chat / comando | T / `/` |
| Jogadores online | Tab |
| Captura de tela | F2 |
| Depuração | F3 |
| Salvar | F5 |
| Esconder HUD | F1 |
| Pausa | Esc |

Comandos de chat (em português ou inglês): `/ajuda`, `/semente`, `/tempo`,
`/modo`, `/tp`, `/dar`, `/dificuldade`, `/regra`, `/salvar`, `/spawn`,
`/dimensao`.

## Multiplayer
1. O anfitrião vai em Multiplayer → Hospedar, escolhe o mundo e a porta
   (padrão 24680) e informa aos amigos o IP mostrado na tela. Um mundo já
   aberto também pode ser liberado pela pausa: "Abrir para multiplayer".
2. Os amigos vão em Multiplayer → Entrar, digitam o IP e a porta e tocam em
   Conectar.
3. Todos precisam estar na mesma rede Wi-Fi ou LAN. Pela internet, o
   anfitrião precisa liberar a porta UDP no roteador.

Até agora o multiplayer foi testado entre dois processos na mesma máquina.
O teste entre dois aparelhos ainda não foi feito (veja DEVELOPMENT.md).

## Testes
```bash
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_compile.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_gameplay.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_settings.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_systems.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_touch.gd
tests/run_mp_test.sh            # anfitrião + cliente reais via ENet em 127.0.0.1
```

## Exportar
- **Android (APK de depuração):** configure em Editor → Configurações do
  Editor → Export → Android o caminho do SDK Android, o Java 17+ e a keystore
  de depuração. Depois:
  `godot --headless --path . --export-debug "Android" build/VoxelWorld3D-debug.apk`
- **Android (release):** crie uma keystore de release
  (`keytool -genkeypair -keystore release.keystore ...`) e informe-a no
  preset Android pelo editor. O Godot guarda as senhas em
  `.godot/export_credentials.cfg`, que fica fora do git. Depois rode
  `--export-release "Android" ...`. Nunca faça commit da keystore.
- **Linux / Windows:** `--export-release "Linux" build/linux/VoxelWorld3D.x86_64`
  ou `"Windows" build/windows/VoxelWorld3D.exe`.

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
shaders/     blocos, céu, nuvens, água, entidades, mão
assets/      texturas, áudio e materiais gerados
resources/   dados de blocos, itens e receitas (JSON)
tests/       testes automatizados e capturas
tools/       geradores de assets
```

## Licença dos assets
Todo o conteúdo foi criado para este projeto: texturas e sons são gerados
proceduralmente pelos scripts em `tools/`, e os modelos das criaturas são
montados por código. Não há arquivos de outros jogos.
