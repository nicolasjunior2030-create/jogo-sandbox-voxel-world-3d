# Voxel World 3D: registro de desenvolvimento

Jogo sandbox 3D de blocos (sobrevivência, exploração, mineração e construção)
feito em **Godot 4.8 / GDScript**, com **Android** como plataforma principal.
Todo o código, as texturas, os modelos e os sons são originais. Não há nenhum
arquivo do Minecraft nem asset de terceiros. Texturas e áudio são gerados por
scripts próprios em `tools/`.

Última atualização: 2026-12-29.

---

## 1. Estado por etapa

| Etapa | Conteúdo | Estado |
|---|---|---|
| 1 | Estrutura, mundo procedural, chunks, blocos | Concluída e testada |
| 2 | Jogador, câmera, controles mobile, mineração, construção | Concluída e testada |
| 3 | Inventário, hotbar, crafting, ferramentas, recursos | Concluída e testada |
| 4 | Sobrevivência, animais, inimigos, IA | Concluída e testada (os pontos não cobertos pelos testes estão na seção 4) |
| 5 | Biomas, cavernas, vilas, dimensões, dia/noite | Concluída e testada |
| 6 | Gráficos, sons, interface, salvamento | Concluída e testada |
| 7 | Multiplayer, otimização, testes, APK | Multiplayer testado entre dois processos na mesma máquina. **Não foi testado entre dois dispositivos físicos** (veja 5.1). APK de depuração gerado e assinado, ainda não instalado num aparelho |

---

## 2. Funcionalidades concluídas

### Mundo
- Mundo infinito em chunks de 16×128×16 (8 seções de 16³), gerado por seed
  de forma determinística. Seed numérica ou de texto; vazia = aleatória.
- Geração e malha em threads (`WorkerThreadPool`), com carregamento e
  descarregamento por distância e prioridade para o que está à frente da câmera.
- Malha com *face culling*, oclusão ambiente por vértice, luz do céu e luz
  de blocos (propagação BFS), e três superfícies por seção (opaca, recorte,
  translúcida). Atlas em `Texture2DArray`.
- 13 biomas: Oceano, Praia, Planície, Floresta, Deserto, Tundra Nevada,
  Montanhas, Pântano, Rio, Picos Nevados, Floresta Ancestral, Oceano Congelado
  e Ilha. Há também cavernas (túneis e câmaras), lagos, lava no fundo das cavernas
  e minérios em faixas de profundidade.
- Estruturas: vilas (casas, ferraria, biblioteca, fazendas, poço, caminhos e
  NPCs), ruínas, torres de vigia, templos do deserto, masmorras com
  *spawner* e baú, fortaleza vulcânica e torre mística.
- Tipo de mundo "Plano", tamanho de biomas configurável e opções para
  desligar estruturas e cavernas.
- Alterações do jogador persistem por chunk, com md5 e verificação.

### Blocos e itens
- 123 blocos, cada um com id fixo, texturas por face, dureza, ferramenta e
  nível exigidos, colisão (inclusive caixas parciais como degraus, lajes,
  portas, cercas, escadas de mão e camas), luz emitida, transparência e drops.
- 183 itens (blocos, ferramentas de 5 materiais, armaduras, comida etc.),
  101 receitas de fabricação e 17 de fundição.
- Comportamentos: líquidos que escorrem (água 7 níveis, lava 3), água + lava
  gera pedra/obsidiana, gravidade (areia, cascalho), plantações que crescem,
  farinha de osso, portas, camas (dormir pula a noite), baús, fornalhas,
  bancada, tochas, *spawners*, portais e altares de chefe.

### Jogador e controles
- Primeira pessoa: andar, correr, pular, agachar (não cai das bordas),
  nadar, voar no criativo, dano de queda, afogamento, lava e fogo,
  regeneração por saciedade e mãos e ferramenta animadas.
- Toque (Android): joystick flutuante, arrastar para olhar, toque rápido para
  usar/atacar, segurar para minerar, e botões de pular, agachar, correr,
  quebrar, usar, inventário, soltar, chat e pausa. Há auto-pulo e duplo toque
  em "pular" para voar.
- Editor de layout dos botões (arrastar e salvar). Tamanho, opacidade, modo
  canhoto, sensibilidade e inversão de câmera são configuráveis.
- Teclado e mouse, com suporte a controle (gamepad) no mapa de entradas.

### Inventário e crafting
- 27 espaços, hotbar de 9 e 4 de armadura. Empilhamento, divisão (segurar ou
  clique direito), movimento rápido (duplo toque ou Shift), descarte, coleta
  automática, durabilidade e "Organizar".
- Livro de receitas com categorias, filtro "só disponíveis", "Fabricar" e
  "Fabricar tudo". A bancada libera as receitas 3×3.
- Interfaces de baú (27), fornalha (entrada, combustível, resultado, XP) e
  troca com aldeões.
- Criativo: paleta com todos os itens, busca e lixeira.

### Sobrevivência
- Vida, fome com saciedade e exaustão, XP e níveis, armadura, absorção,
  efeitos (veneno, regeneração, velocidade, lentidão, fome, fogo), alimentos crus
  e cozidos, morte com tela de renascer e regra "manter inventário".

### Criaturas
- Animais: vaca, porco, ovelha (tosquia e lã), galinha (ovos), cavalo
  (montaria), lobo e gato (domesticáveis) e coelho. Comportamentos de fugir,
  seguir comida e reproduzir, com filhotes.
- Hostis originais: zumbi, esqueleto (arco), aranha (escala paredes),
  rastejador das cavernas, espectro noturno, diabrete de brasa, andarilho de
  cinzas, fogo-fátuo e espreitador do vazio.
- Chefes: Golem de Magma (dimensão vulcânica) e Guardião do Vazio (dimensão
  mística), invocados em altares e com barra de vida.
- Aldeões com profissão, casa, rotina dia/noite, portas e trocas.
- IA com detecção por distância e linha de visão, *pathfinding* A* em grade
  de voxels, perseguição, ataques corpo a corpo e à distância, dificuldade
  que escala o dano e geração natural limitada por luz e por máximo de
  criaturas.

### Dia e noite, dimensões
- Ciclo com amanhecer, dia, pôr do sol e noite: gradiente do céu, sol, lua,
  estrelas, nuvens, névoa e luz global, além de música e ambiente que mudam.
- Dimensão vulcânica: teto de basalto, mares de lava, brasas, minério
  exclusivo e criaturas próprias.
- Dimensão mística: ilhas flutuantes, céu estrelado, cristais, minério
  estelar e criaturas próprias.
- Portais construídos pelo jogador, com retorno ao mesmo ponto.

### Interface, áudio e salvamento
- Menu principal com panorama 3D animado e as opções Jogar, Criar mundo
  (nome, seed, modo, dificuldade, tipo, biomas, estruturas, cavernas,
  inventário), Selecionar mundo (com exclusão confirmada), Multiplayer,
  Configurações, Créditos e Sair.
- HUD com corações, fome, armadura, ar, XP, hotbar, nome do item, chefe,
  objetivos, chat, avisos, sobreposições de dano/água/lava/portal e F3
  depuração.
- 133 sons e músicas gerados proceduralmente (`tools/gen_audio.py`), com 5
  volumes independentes (geral, música, efeitos, ambiente, interface).
- Salvamento seguro: grava em `.tmp`, verifica, guarda `.bak` e só então
  renomeia. Os chunks têm assinatura e md5. Também são salvos posição,
  inventário, vida, fome, XP, efeitos, baús, fornalhas, criaturas
  persistentes, hora, dimensão e progresso. Há salvamento automático
  configurável e F5 para salvar.
- Configurações: presets Baixa/Média/Alta/Personalizada, distância de
  renderização, escala de resolução, FOV, partículas, máximo de criaturas,
  brilho, limite de FPS, nuvens, sombras (sombra sob criaturas), névoa,
  folhas detalhadas, vsync, balanço da câmera e mostrar FPS. **Cada opção
  foi verificada por teste automatizado** (`tests/test_settings.gd`).

### Multiplayer (ENet/UDP)
- Hospedar mundo, abrir mundo em andamento para a rede e entrar por IP e
  porta (padrão 24680, até 8 clientes).
- Servidor autoritativo para mundo, criaturas, itens no chão, fornalhas,
  baús, hora e viagem entre dimensões. Os clientes geram o terreno pela seed
  e pedem apenas os chunks alterados.
- O servidor valida alcance (quebrar, usar, atacar), limita a taxa de ações,
  valida pilhas descartadas e projéteis, controla teleporte e limita o chat.
  Previsões inválidas do cliente são corrigidas.
- Sincronização de jogadores (posição, rotação, item na mão, estados), blocos
  em lotes, entidades por deltas, sons, chat e lista de jogadores (Tab).
- Entrada e saída com aviso, timeout de queda de conexão e retorno ao menu.
  Os dados de cada jogador ficam salvos no mundo do anfitrião.

### Exportação
- `export_presets.cfg` com Android (arm64-v8a e armeabi-v7a, OpenGL
  Compatibility, tela cheia imersiva, permissões de rede e vibração), Linux e
  Windows.
- APK de depuração gerado e assinado (v2+v3) com `apksigner verify` OK. A
  versão Linux exportada inicia, carrega o registro e o áudio e roda o menu.

---

## 3. Testes executados (todos por linha de comando)

Os comandos ficam em `tests/`. O runner é `tests/runner.tscn -- --test=<script>`.

| Teste | O que cobre | Último resultado |
|---|---|---|
| `test_compile.gd` | Carrega e compila todos os scripts e shaders | 0 falhas |
| `test_gameplay.gd` | Cria mundo e carrega a cena real. Cobre andar, pular, correr, minerar e coletar, colocar, crafting com e sem bancada, inventário, paleta criativa, pausa, configurações, comer, dano, vaca, zumbi que detecta, persegue e morre, aldeão com trocas, salvar e recarregar (inventário, posição, bloco alterado) e ida e volta às duas dimensões | 0 falhas |
| `test_settings.gd` | Muda cada configuração e confere o efeito: malha de folhas rápidas (−34 % de vértices), sombras, FOV, distância, resolução, brilho medido em pixels, FPS, nuvens, névoa, FPS na tela, objetivos, presets, volume, botões de toque e duração do dia. Também testa os atalhos F3, F5, E, Esc e T e o botão Voltar do Android | 0 falhas |
| `test_systems.gd` | Cama (dormir pula a noite, ponto de renascimento, recusa de dia), enxada e terra arada, sementes, farinha de osso até o trigo maduro e colheita, fornalha (acende, funde 2 minérios, XP), baú (27 espaços, conteúdo cai ao quebrar), água que escorre, água + lava virando pedra, *spawner*, criaturas hostis à noite, reprodução (filhote nasce), domesticação de lobo, cavalo (domar, montar, andar, desmontar), arco (gasta flecha, acerta zumbi), altar (exige 8 fragmentos), Golem de Magma (barra de vida, derrota, objetivo), portal de brasa e morte/renascimento na cama | 45/45 |
| `test_touch.gd` | Eventos reais `InputEventScreenTouch` e `ScreenDrag`: joystick anda, arrastar gira a câmera, toque rápido coloca, segurar minera, botões Pular, Agachar, Correr (modo persistente), Soltar (1 ou pilha), Inventário, Pausa, Chat e hotbar. Editor de layout (arrastar, salvar, padrão) e modo canhoto | 0 falhas |
| `run_mp_test.sh` (`mp_host.gd` + `mp_client.gd`) | **Dois processos Godot** conectados por ENet em 127.0.0.1. Cobre conexão e identificação, mundo do cliente carregado, quebrar e colocar pelo cliente aplicados no servidor, consumo do item confirmado, blocos e entidades (vaca) do anfitrião replicados, chat nos dois sentidos, dano do servidor aplicado, movimento sincronizado, inventário do cliente recebido, item solto, pedido fora de alcance rejeitado e corrigido, desconexão detectada e dados do jogador salvos | 15/15 no anfitrião, 17/17 no cliente |
| `visual_game.gd` | Capturas de HUD, criaturas, inventário, bancada, fornalha, pausa, configurações, noite e as duas dimensões | 10 capturas, revisadas |
| `visual_menu.gd` | Capturas das telas do menu principal | 6 capturas, revisadas |
| `bench_world.gd` | Desempenho de geração e malha | cerca de 6,5 ms por chunk na geração e 15 ms por chunk na malha (CPU do contêiner, sem GPU) |

Como rodar:
```bash
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_gameplay.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_settings.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_systems.gd
godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_touch.gd
tests/run_mp_test.sh
# capturas (precisam de renderizador real; num servidor sem tela use xvfb-run):
xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_game.gd
```

---

## 4. Pendências e pontos não verificados

Não estão quebrados, mas ainda **não foram exercitados por teste automatizado**:
- Guardião do Vazio (o teste de chefe cobre o Golem de Magma), aldeões
  abrindo portas no caminho, tosquia e ordenha, IA dos ataques especiais dos
  chefes (o teste congela a IA e aplica dano).
- Toque com vários dedos num aparelho real (o teste injeta os eventos no
  viewport, sem tela física).
- Desempenho em celular real (as medições foram feitas na CPU do contêiner,
  sem GPU).

Ainda não implementado:
- iOS (preset e assinatura exigem macOS e Xcode).
- Build Android via Gradle e AAB para a Play Store (o APK atual usa o
  template pré-compilado).
- Ícones adaptativos do Android, tradução para outros idiomas e mods.

---

## 5. Limitações conhecidas (honestas)

### 5.1 Multiplayer
- **Testado apenas entre dois processos na mesma máquina (localhost).** A
  pilha de rede é real (ENet/UDP), mas não houve teste entre dois aparelhos
  numa rede Wi-Fi nem pela internet. Antes de considerar o multiplayer
  pronto, é preciso testar dois celulares na mesma rede.
- Modelo de confiança: inventário, vida e fome são do cliente e reportados
  ao servidor a cada 5 s. O servidor valida ações sobre o mundo, mas um
  cliente modificado poderia alterar o próprio inventário. É adequado para
  jogar com amigos, não para servidores públicos.
- O grupo inteiro viaja junto entre dimensões, e montaria de cavalo só
  funciona para o anfitrião.
- Não há descoberta automática na LAN: o anfitrião informa o IP, que aparece
  na tela de multiplayer. Para jogar pela internet é preciso abrir a porta
  UDP no roteador.

### 5.2 Android
- O APK de depuração foi gerado e verificado (`apksigner verify`), mas
  **ainda não foi instalado num aparelho**: o contêiner não tem dispositivo
  nem emulador.
- O SDK oficial (dl.google.com) está bloqueado no ambiente. A exportação usa
  um SDK mínimo com `apksigner`, `zipalign` e `adb` do Ubuntu e o template
  pré-compilado do Godot (sem Gradle). Para publicar na loja, use o SDK
  oficial e a keystore de release (veja o README).

### 5.3 Gráficos
- Os blocos usam luz pré-calculada nos vértices (sem sombras dinâmicas
  projetadas), o que é mais leve no celular. "Sombras" ativa sombras
  arredondadas sob criaturas e itens.
- O *occlusion culling* é feito pelo descarte de faces internas e pelo
  frustum da engine. Não há LOD de chunks distantes: a distância é
  controlada pela configuração e pelos presets.

---

## 6. Problemas encontrados e correções (principais)

| Problema | Causa | Correção |
|---|---|---|
| Interfaces amontoadas no canto superior esquerdo | `set_anchors_preset` fora da árvore deixava as raízes com tamanho zero | `set_anchors_and_offsets_preset` e o helper `UITheme.anchor` |
| Drops de blocos quebravam `spawn_drop` | `block_drops` devolvia `[[nome, n]]` | Passou a devolver `{id, n}` em todos os ramos |
| Dimensão vulcânica quase preta | Sem luz do céu sob o teto e com texturas de basalto muito escuras | Piso de luz ambiente por dimensão (`ambient_floor`) e texturas mais claras |
| Noite escura demais em tela de celular | Luz noturna de 0,30 | Elevada para 0,42–0,44, ainda escura o bastante para gerar criaturas (≤ 7) |
| Esc não fechava o chat | O LineEdit consumia o evento | Tratado no `gui_input` do campo e botão "Fechar" adicionado |
| Botão Voltar do Android fecharia o app | `quit_on_go_back` é verdadeiro por padrão | Desligado. Voltar fecha telas e abre a pausa; no menu, pede confirmação |
| "Folhas detalhadas" e "Sombras" sem efeito | Opções sem consumidor | Implementado o modo rápido de folhas no mesher e as sombras de entidades |
| Atalho de salvar (F5) sem ação no mapa | A ação `quicksave` não existia | Adicionada (F5) |
| Altar invocava o chefe com menos itens que o exigido (achado pelo `test_systems`) | Só conferia o item na mão | Confere a quantidade no servidor (no cliente remoto, pelo último inventário reportado) e no cliente antes de enviar |
| Botão "Correr" era desligado na hora se tocado com o jogador parado (achado pelo `test_touch`) | O jogador cancela `input.sprint` quando não anda | "Correr" virou um modo que persiste e é aplicado enquanto o joystick empurra para frente |
| Runner reportava 0 falhas em testes abortados | Não havia sinal de término | Flag `finished` |
| Inferência de tipo em `Variant` gerava erros | Uso de `:=` com valores dinâmicos | Tipos explícitos |

---

## 7. Decisões técnicas

1. **GDScript puro e renderizador Compatibility (OpenGL ES 3)**, pela maior
   compatibilidade com aparelhos Android baratos. Os shaders dos blocos são
   *unshaded*, com a luz no vértice (r = céu, g = bloco, b = sombra de face × AO,
   a = tinta de bioma), o que dá custo de luz zero por pixel.
2. **IDs de bloco estáveis e apenas acrescentados**, para que mundos salvos
   continuem válidos depois das atualizações.
3. **Dados em JSON** (`resources/`): blocos, itens, receitas, fundição e
   trocas. Novos conteúdos não exigem mudar código.
4. **Assets gerados por script** (`tools/gen_textures.py`, `gen_audio.py`,
   `gen_data.py`), o que deixa a licença limpa e permite regenerar tudo.
5. **Rede com RPCs num único nó `/root/Net`** e servidor autoritativo para o
   mundo. Os clientes geram o terreno pela seed e só os chunks alterados
   trafegam, o que economiza banda no celular.
6. **Salvamento por chunk modificado**: só chunks alterados vão para o disco,
   com escrita atômica e cópia de segurança.
7. **Testes executáveis sem GPU**: durante a espera o laço de renderização
   fica desligado e só é ligado para as capturas.

---

## 8. Próximos passos sugeridos
1. Instalar o APK num celular Android e medir FPS por preset.
2. Testar multiplayer entre dois aparelhos na mesma rede Wi-Fi.
3. Testes automatizados para o Guardião do Vazio e para os aldeões
   abrindo portas.
4. Descoberta de servidores na LAN (broadcast UDP).
5. Build Gradle com SDK oficial e AAB de release.
