# Voxel World 3D: registro de desenvolvimento

Jogo sandbox 3D de blocos (sobrevivência, exploração, mineração e construção)
feito em **Godot 4.8 / GDScript**, com **Android** como plataforma principal.
Todo o código, as texturas, os modelos e os sons são originais. Não há nenhum
arquivo do Minecraft nem asset de terceiros. Texturas e áudio são gerados por
scripts próprios em `tools/`.

Última atualização: 2026-12-29.

---

## 1. Estado

### Fase 1: as sete etapas

| Etapa | Conteúdo | Estado |
|---|---|---|
| 1 | Estrutura, mundo procedural, chunks, blocos | Concluída e testada |
| 2 | Jogador, câmera, controles mobile, mineração, construção | Concluída e testada |
| 3 | Inventário, hotbar, crafting, ferramentas, recursos | Concluída e testada |
| 4 | Sobrevivência, animais, inimigos, IA | Concluída e testada (os pontos não cobertos pelos testes estão na seção 6) |
| 5 | Biomas, cavernas, vilas, dimensões, dia/noite | Concluída e testada |
| 6 | Gráficos, sons, interface, salvamento | Concluída e testada |
| 7 | Multiplayer, otimização, testes, APK | Multiplayer testado entre dois processos na mesma máquina. **Não foi testado entre dois dispositivos físicos** (veja 7.1). APK de depuração gerado e assinado, ainda não instalado num aparelho |

### Fase 2: expansão

| Item | Estado |
|---|---|
| Auditoria do projeto | Feita (seção 2) |
| Clima: chuva, neve e tempestades com raios | Concluído e testado |
| Construção: prévia do bloco, posição inválida e construção rápida | Concluído e testado |
| Bioma Selva, templo da selva e minas abandonadas | Concluído e testado |
| Placas com texto editável | Concluído e testado |
| Inventário: arrastar e soltar | Concluído e testado (eventos reais de toque e mouse) |
| Multiplayer: salas na rede local, código da sala, convite e reconexão | Testado entre dois processos na mesma máquina, com UDP real. **Não foi testado entre dois aparelhos** |
| Economia de bateria | Concluído e testado (FPS medido) |
| Idioma: português (Brasil) e inglês | Concluído e testado (todas as telas percorridas em inglês) |
| Versão para navegador (artefato do Claude e HTML único) | Testada no Chromium e no visualizador do Claude. Sem multiplayer |

---

## 2. Auditoria (início da expansão)

Antes de mudar qualquer coisa, o projeto foi conferido assim:

- **Pacote exportado × código-fonte.** `tools/pck_audit.py` lista o pacote
  (`index.pck`) e confere se cada script compilado (`.gdc`) tem o código-fonte
  no projeto. Na auditoria havia 46 scripts compilados, todos com fonte, e
  nenhum faltando: não houve nada a reconstruir. Hoje o pacote tem 438
  arquivos e 51 scripts compilados, todos com fonte.
- **HTML.** A página do navegador é gerada a partir de `web/shell.html`, que
  está no projeto. Não há página nem script de terceiros.
- **Compatibilidade.** Projeto nativo do Godot 4.8 (renderizador
  Compatibility), sem plugins nem dependências externas.
- **Testes existentes.** Rodados de novo (compilação, jogabilidade,
  configurações, sistemas, toque e multiplayer com dois processos), todos sem
  falhas.
- **Salvamento no navegador.** Verificado criando um mundo, salvando,
  recarregando a página e continuando.
- **Desempenho no navegador.** O motor roda sem threads no navegador; por
  isso a geração de chunks passou a fazer uma tarefa por quadro ali, e o
  celular começa na qualidade baixa.
- **Comparação com a lista da expansão.** Já existiam e estavam testados:
  biomas, cavernas, vilas, ruínas, templos do deserto, masmorras, as três
  dimensões, chunks por seed, blocos com dureza, ferramenta e drops,
  rachaduras ao minerar, partículas, vida, fome, regeneração, dano de queda,
  afogamento, lava, fogo, morte e renascimento, XP, armaduras, efeitos,
  agricultura, cozinhar na fornalha, os animais e hostis, chefes, aldeões e
  trocas, baús, livro de receitas, bancada, portas, escadas, tochas,
  luz por bloco, oclusão ambiente, névoa, céu, nuvens, estrelas, água animada,
  o multiplayer por IP com servidor autoritativo, os controles de toque com
  editor de layout e quase todas as configurações.
  **Faltavam:** clima (chuva, neve, tempestades), prévia de construção e
  aviso de posição inválida, construção rápida, placas, arrastar e soltar,
  idioma, economia de bateria, salas na rede local, entrada por código,
  convites, reconexão, selva, templos da selva e minas abandonadas.
- **Prioridades**, na ordem em que foram feitas: clima; construção; selva,
  templo e minas; placas; arrastar e soltar; salas, código, convite e
  reconexão; economia de bateria e idioma; builds e documentação.

---

## 3. Funcionalidades concluídas

### Mundo
- Mundo infinito em chunks de 16×128×16 (8 seções de 16³), gerado por seed
  de forma determinística. Seed numérica ou de texto; vazia = aleatória.
- Geração e malha em threads (`WorkerThreadPool`), com carregamento e
  descarregamento por distância e prioridade para o que está à frente da
  câmera. No navegador, sem threads, uma tarefa por quadro.
- Malha com *face culling*, oclusão ambiente por vértice, luz do céu e luz
  de blocos (propagação BFS), e três superfícies por seção (opaca, recorte,
  translúcida). Atlas em `Texture2DArray`.
- 14 biomas: Oceano, Praia, Planície, Floresta, Deserto, Tundra Nevada,
  Montanhas, Pântano, Rio, Picos Nevados, Floresta Ancestral, Oceano Congelado,
  Ilha e **Selva** (quente e úmida: árvores da selva, árvores gigantes de
  tronco 2×2 com galhos, arbustos, cipós, melancias, galinhas, gatos, porcos e
  coelhos). Há também cavernas (túneis e câmaras), lagos, lava no fundo das
  cavernas e minérios em faixas de profundidade.
- Estruturas: vilas (casas, ferraria, biblioteca, fazendas, poço, caminhos e
  NPCs), ruínas, torres de vigia, templos do deserto, masmorras com
  *spawner* e baú, fortaleza vulcânica e torre mística, além de:
  - **Templo da selva:** dois andares e um porão escondido de pedra musgosa,
    três baús com tesouro, gerador de aranhas e teias no porão e cipós nas
    paredes.
  - **Minas abandonadas:** sala central e uma rede de corredores, cruzamentos
    e escadarias com escoras de cerca e tábuas, pontes sobre cavernas, teias,
    tochas, baús e, às vezes, um gerador de aranhas. O traçado de cada mina é
    calculado uma vez e sai igual em qualquer ordem de geração dos chunks.
- **Clima:** limpo, chuva e tempestade, num ciclo controlado pelo servidor,
  com transição suave. Neve nos biomas frios e picos, nada no deserto. A chuva
  é desenhada em colunas ao redor da câmera, cortadas no primeiro bloco que
  tapa o céu (não atravessa telhados nem árvores). O céu, o sol, as nuvens, a
  névoa e a luz escurecem com o tempo fechado; tempestades têm raios com
  clarão e trovão. A chuva apaga fogo, impede zumbis de queimar ao sol e
  acelera as plantações. O clima é salvo no mundo e tem comando (`/clima`),
  regra (`weather_cycle`) e opção nas configurações.
- Tipo de mundo "Plano", tamanho de biomas configurável e opções para
  desligar estruturas e cavernas.
- Alterações do jogador persistem por chunk, com md5 e verificação.

### Blocos e itens
- 142 blocos, cada um com id fixo, texturas por face, dureza, ferramenta e
  nível exigidos, colisão (inclusive caixas parciais como degraus, lajes,
  portas, cercas, escadas de mão, camas e placas), luz emitida, transparência,
  drops e grupo de som.
- 193 itens (blocos, ferramentas de 5 materiais, armaduras, comida etc.),
  106 receitas de fabricação e 18 de fundição.
- Quatro madeiras (carvalho, bétula, pinheiro e selva). Novos nesta fase:
  tronco, folhas, tábuas e muda da selva, cipó (4 lados, escalável, só sai com
  tesoura), melancia e fatia de melancia, tijolos de pedra musgosos e
  rachados, e as placas (8 blocos: em pé e de parede, 4 direções).
- Mineração com rachaduras sobre o bloco, partículas ao quebrar e sons de
  quebrar, minerar, colocar e pisar para 10 materiais (pedra, madeira, terra,
  grama, areia, cascalho, neve, vidro, metal e tecido).
- Comportamentos: líquidos que escorrem (água 7 níveis, lava 3), água + lava
  gera pedra/obsidiana, gravidade (areia, cascalho), plantações que crescem,
  farinha de osso, portas, camas (dormir pula a noite), baús, fornalhas,
  bancada, tochas, *spawners*, portais e altares de chefe.
- Atualização de vizinhança: cipós, escadas de mão e placas caem quando o
  apoio some; um cipó também se segura no de cima, e usar um cipó em outro o
  estende. A muda da selva cresce numa árvore da selva.

### Construção
- **Prévia do bloco:** uma cópia translúcida mostra onde e como o bloco vai
  ficar (virado como ficará: escadas, fornalha, porta com as duas metades,
  plantas em cruz).
- **Posição inválida:** a prévia fica vermelha, e tocar ali explica o motivo
  (alguém no caminho, falta de suporte, sementes fora da terra arada, porta
  sem espaço...).
- A prévia, a colocação e a validação do anfitrião usam o mesmo plano
  (`GameSession.plan_place`), então o que a prévia mostra é o que o servidor
  aceita.
- **Construção rápida:** segurar o botão continua colocando, mais rápido no
  modo criativo (no teste: 6 blocos em 1,4 s na sobrevivência e 8 no
  criativo). A prévia pode ser desligada em Configurações → Controles.
- **Placas:** receita de 6 tábuas de qualquer madeira + 1 graveto = 3. Vão no
  chão ou na parede, com o texto virado para quem colocou. Ao colocar, abre um
  editor de 4 linhas de até 15 caracteres, preso no alto da tela para o
  teclado do celular não cobrir; tocar na placa reabre o editor. O texto é
  salvo com o chunk e enviado aos outros jogadores; o servidor confere
  distância, modo de jogo, tamanho e caracteres.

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
- A câmera e o joystick medem o dedo pelo lado menor da tela, então o mesmo
  gesto dá o mesmo resultado com o celular deitado ou em pé e em qualquer
  resolução. Arrastar 1/6 do lado menor gira cerca de 19°. O joystick tem
  cerca de 1,1 cm de raio e ignora tremidas de até 12 % do raio.
- Teclado e mouse, com suporte a controle (gamepad) no mapa de entradas.

### Inventário e crafting
- 27 espaços, hotbar de 9 e 4 de armadura. Empilhamento, divisão (segurar ou
  clique direito), movimento rápido (duplo toque ou Shift), descarte, coleta
  automática, durabilidade e "Organizar".
- **Arrastar e soltar** com o dedo ou o mouse: junta com o mesmo item (o que
  sobra volta), troca com um item diferente, volta ao lugar se for solto fora
  dos espaços e vai para o chão em "Descartar". Funciona na mochila, barra
  rápida, armadura (só no espaço certo), baú, fornalha e lixeira. Segurar e
  depois arrastar leva metade da pilha; o espaço sob o dedo fica destacado.
- No celular, arrastar para cima ou para baixo rola a paleta do criativo e a
  lista de receitas; na paleta, arrastar para o lado pega o item.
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
  Configurações, Créditos e Sair (no navegador não há "Sair").
- HUD com corações, fome, armadura, ar, XP, hotbar, nome do item, chefe,
  objetivos, chat, avisos, sobreposições de dano/água/lava/portal e F3
  depuração (com bioma e clima).
- 137 sons e músicas gerados proceduralmente (`tools/gen_audio.py`), com 5
  volumes independentes (geral, música, efeitos, ambiente, interface).
- Salvamento seguro: grava em `.tmp`, verifica, guarda `.bak` e só então
  renomeia. Os chunks têm assinatura e md5. Também são salvos posição,
  inventário, vida, fome, XP, efeitos, baús, fornalhas, placas, criaturas
  persistentes, hora, clima, dimensão e progresso. Há salvamento automático
  configurável e F5 para salvar.
- Configurações: presets Baixa/Média/Alta/Personalizada, distância de
  renderização, escala de resolução, FOV, partículas, máximo de criaturas,
  brilho, limite de FPS, nuvens, sombras (sombra sob criaturas), névoa,
  folhas detalhadas, chuva e neve, vsync, balanço da câmera e mostrar FPS.
  **Cada opção foi verificada por teste automatizado** (`tests/test_settings.gd`).
- **Economia de bateria** (Configurações → Gráficos): limita o jogo a 30 FPS
  (20 com o jogo em segundo plano), a distância a 4 chunks, a resolução 3D a
  75 %, e reduz partículas e criaturas. Ela só põe limites: as escolhas do
  jogador ficam guardadas e voltam quando ela é desligada. Medido no teste:
  60 → 30 FPS ligada e 20 FPS em segundo plano.
- **Idioma** (Configurações → Jogo): Português (Brasil) e English. Os 666
  textos do jogo têm versão em inglês (menus, mensagens, conquistas, falas
  dos aldeões, nomes de blocos, itens, criaturas, biomas e dimensões). O menu
  se refaz na hora no novo idioma. Mensagens do servidor viajam como modelo e
  valores, então cada jogador lê no próprio idioma (um anfitrião em
  português e um convidado em inglês jogam juntos).

### Multiplayer (ENet/UDP)
- Hospedar mundo, abrir mundo em andamento para a rede e entrar por IP e
  porta (padrão 24680, até 8 clientes).
- **Salas na rede local:** os jogos abertos na mesma rede aparecem sozinhos
  na tela de multiplayer (descoberta por UDP: pergunta e resposta, mais
  anúncios a cada 2 s).
- **Código da sala:** o endereço e a porta do anfitrião em base 32 (por
  exemplo `FW00-00B0-E8R`), com um dígito de verificação que pega qualquer
  erro de digitação de um caractere. "Copiar convite" no menu de pausa do
  anfitrião.
- **Reconexão automática:** se a conexão cair, o menu tenta voltar até 10
  vezes. Um token secreto por jogador impede que outra pessoa entre com o
  mesmo nome, e o jogador volta com o inventário e a posição de antes.
- Protocolo versionado (2): versões diferentes são recusadas com mensagem
  clara.
- Servidor autoritativo para mundo, criaturas, itens no chão, fornalhas,
  baús, placas, hora, clima e viagem entre dimensões. Os clientes geram o
  terreno pela seed e pedem apenas os chunks alterados.
- O servidor valida alcance (quebrar, usar, atacar), regras de colocação,
  limita a taxa de ações, valida pilhas descartadas, projéteis e textos de
  placas, controla teleporte e limita o chat. Previsões inválidas do cliente
  são corrigidas. A morte de um convidado é anunciada pelo anfitrião a partir
  da causa, não de um texto enviado pelo convidado.
- Sincronização de jogadores (posição, rotação, item na mão, estados), blocos
  em lotes, entidades por deltas, sons, raios, chat e lista de jogadores (Tab).
- Entrada e saída com aviso, timeout de queda de conexão e retorno ao menu.
  Os dados de cada jogador ficam salvos no mundo do anfitrião.

### Exportação
- `export_presets.cfg` com Android (arm64-v8a e armeabi-v7a, OpenGL
  Compatibility, tela cheia imersiva, permissões de rede, de multicast Wi-Fi
  para a descoberta de salas e de vibração), Linux, Windows e Web.
- APK de depuração gerado e assinado (v2+v3) com `apksigner verify` OK.
- A versão Linux exportada inicia e carrega o registro (142 blocos, 193
  itens) sem erros. A versão Windows foi exportada, mas não executada (não há
  Windows no ambiente).
- **Navegador:** preset Web sem threads com tela inicial própria
  (`web/shell.html`: progresso do download, aviso para girar o celular, tela
  cheia na horizontal, erros em português). Os dados do jogo vão em JSON
  (`tools/web_pack.py`), porque alguns servidores só entregam `.pck` como
  download. `tools/web_single.py` gera um único HTML (cerca de 16 MB) com o
  motor, os sons e os dados compactados, que abre direto do disco.

---

## 4. Testes executados (todos por linha de comando)

Os testes ficam em `tests/`. O runner é `tests/runner.tscn -- --test=<script>`.
Resultados da última rodada completa, depois de todas as mudanças desta fase:

| Teste | O que cobre | Último resultado |
|---|---|---|
| `test_compile.gd` | Carrega e compila todos os scripts e shaders | 86 arquivos, 0 falhas |
| `test_gameplay.gd` | Cria mundo e carrega a cena real. Cobre andar, pular, correr, minerar e coletar, colocar, crafting com e sem bancada, inventário, paleta criativa, pausa, configurações, comer, dano, vaca, zumbi que detecta, persegue e morre, aldeão com trocas, salvar e recarregar (inventário, posição, bloco alterado) e ida e volta às duas dimensões | 46/46 |
| `test_settings.gd` | Muda cada configuração e confere o efeito (malha de folhas, sombras, FOV, distância, resolução, brilho medido em pixels, FPS, nuvens, névoa, presets, volume, botões de toque, duração do dia), os atalhos F3, F5, E, Esc e T, o botão Voltar do Android, a economia de bateria com FPS medido e a sensibilidade do toque de arquivos antigos | 50/50 |
| `test_systems.gd` | Cama, enxada, sementes, farinha de osso, colheita, fornalha, baú, água, água + lava, *spawner*, hostis à noite, reprodução, domesticação, cavalo, arco, altar (exige 8 fragmentos), Golem de Magma, portal e morte/renascimento | 45/45 |
| `test_touch.gd` | Eventos reais de toque: joystick (com zona morta), câmera (quanto gira por distância do dedo, deitado e em pé), toque rápido, segurar para minerar, todos os botões, hotbar, editor de layout e modo canhoto | 33/33 |
| `test_weather.gd` | Chuva, neve, tempestade e raios; efeito na luz, no fogo, nas plantações e no som; opção, comando `/clima`, ciclo, salvar e carregar | 60/60 |
| `test_building.gd` | Prévia, posições inválidas (em vermelho e com motivo), suporte, portas, escadas de mão, degraus e frentes viradas para o jogador, construção rápida | 34/34 |
| `test_jungle.gd` | Bioma, árvores, cipós e melancias, templo e mina em chunks gerados; cipós e escadas que caem sem apoio, cipós que crescem, muda, melancia e receitas | 51/51 |
| `test_signs.gd` | Placas no chão e na parede, editor, texto no mundo, validações do anfitrião, placa que cai com o apoio, receita, salvar e reabrir o mundo | 37/37 |
| `test_inventory_drag.gd` | Arrastar e soltar com eventos reais de dedo e de mouse: mover, juntar, trocar, meia pilha, armadura, baú, fornalha, descarte e rolagem da paleta | 37/37 |
| `test_lan.gd` | Códigos de sala em ida e volta, erros de digitação recusados, pacotes estranhos ignorados, descoberta por UDP real nesta máquina, desistência da reconexão | 26/26 |
| `test_lang.gd` | Troca para inglês e volta; abre todas as telas do menu e do jogo em inglês e procura texto em português (537 textos); palavras dos botões de toque; mensagens entre jogadores de idiomas diferentes | 48/48 |
| `run_mp_test.sh` (`mp_host.gd` + `mp_client.gd`) | **Dois processos Godot** por ENet em 127.0.0.1. O cliente (em inglês) acha o anfitrião (em português) pela rede, entra pelo código da sala, quebra e coloca blocos, coloca e escreve uma placa, recebe blocos, a vaca, o chat, o dano, a tempestade e o raio do anfitrião, tem uma previsão fora de alcance corrigida, perde a conexão, reconecta com inventário e posição, e morre na lava: cada um lê o aviso no próprio idioma | 30/30 no anfitrião, 33/33 no cliente |
| `web_test.js` (Node + Playwright) | Abre a versão para navegador, cria um mundo, anda, salva e sai, recarrega a página e continua: volta na mesma posição. Rodado no HTML único aberto do disco; a versão em arquivos separados foi aberta por um servidor local até o mundo | Passou, sem erros na página |
| `visual_*.gd` | Capturas: jogo (HUD, criaturas, inventário, arrasto, bancada, fornalha, pausa, configurações, noite, dimensões), menu (inclusive salas na rede e reconexão), clima, construção, selva e mundo. `-- --lang=en` tira as capturas em inglês | Revisadas, em português e em inglês |
| `bench_world.gd` | Desempenho de geração e malha | 6,6 ms por chunk na geração e 15,7 ms na malha (CPU do contêiner, sem GPU) |

Além disso:
- O artefato do Claude foi aberto no visualizador: a tela inicial mostra
  "Pronto para jogar." e "Jogar" leva ao menu 3D.
- `tools/pck_audit.py`: 438 arquivos no pacote, 51 scripts compilados, todos
  com fonte.
- `python3 tools/i18n.py check`: 666 textos, 666 com inglês, 0 problemas.

Como rodar: veja a seção "Testes" do README.

---

## 5. O que foi pedido na expansão e não foi feito

Estes pontos dependem de infraestrutura que não existe ou ficaram de fora
por decisão técnica. Nada aqui é simulado no jogo:

- **Salas pela internet sem abrir porta no roteador.** Exigiria um servidor
  de retransmissão ou de *matchmaking* na internet, que o projeto não tem.
  Hoje o código da sala e a descoberta só funcionam na mesma rede; pela
  internet, o anfitrião precisa abrir a porta UDP e passar o IP público.
- **Multiplayer no navegador.** Navegadores não abrem conexões UDP; seria
  preciso WebRTC ou WebSocket e um servidor de sinalização. Na versão para
  navegador o botão de multiplayer explica isso.
- **Sombras projetadas dinâmicas e reflexos na água.** Não implementados,
  para não pesar no celular. A luz é calculada por vértice, com oclusão
  ambiente e luz de blocos, e a água tem ondas e textura animada.
- **Inventário com autoridade do servidor** (veja 7.1).
- **iOS**, build Android com Gradle/AAB para a Play Store, ícones adaptativos,
  mods e idiomas além de português e inglês.

---

## 6. Pontos ainda não verificados

Não estão quebrados, mas ainda **não foram exercitados por teste**:
- Multiplayer entre dois aparelhos numa rede Wi-Fi de verdade (descoberta,
  código, reconexão).
- O APK num celular de verdade: FPS por preset, com e sem economia de
  bateria, toque com vários dedos e teclado do celular no editor de placas.
- A versão para navegador num celular de verdade.
- A versão Windows (exportada, não executada).
- Guardião do Vazio (o teste de chefe cobre o Golem de Magma), aldeões
  abrindo portas no caminho, tosquia e ordenha, ataques especiais dos chefes.
- O inglês foi conferido em capturas das telas principais em 1280×720; telas
  muito estreitas podem cortar algum texto mais longo.

---

## 7. Limitações conhecidas

### 7.1 Multiplayer
- **Testado apenas entre dois processos na mesma máquina.** A pilha de rede é
  real (ENet/UDP e descoberta por UDP), mas não houve teste entre dois
  aparelhos nem pela internet.
- Modelo de confiança: inventário, vida e fome são do cliente e reportados
  ao servidor a cada 5 s. O servidor valida ações sobre o mundo, mas um
  cliente modificado poderia alterar o próprio inventário. É adequado para
  jogar com amigos, não para servidores públicos.
- O grupo inteiro viaja junto entre dimensões, e montaria de cavalo só
  funciona para o anfitrião.
- Algumas redes Wi-Fi (de empresas, escolas, hotéis) bloqueiam a
  comunicação entre aparelhos; nesse caso nem a descoberta nem a conexão
  funcionam.

### 7.2 Android
- O APK de depuração foi gerado e verificado (`apksigner verify`), mas
  **ainda não foi instalado num aparelho**: o contêiner não tem dispositivo
  nem emulador.
- O SDK oficial (dl.google.com) está bloqueado no ambiente. A exportação usa
  um SDK mínimo com `apksigner`, `zipalign` e `adb` do Ubuntu e o template
  pré-compilado do Godot (sem Gradle). Para publicar na loja, use o SDK
  oficial e a keystore de release (veja o README).

### 7.3 Gráficos
- Os blocos usam luz pré-calculada nos vértices (sem sombras dinâmicas
  projetadas), o que é mais leve no celular. "Sombras" ativa sombras
  arredondadas sob criaturas e itens.
- O *occlusion culling* é feito pelo descarte de faces internas e pelo
  frustum da engine. Não há LOD de chunks distantes: a distância é
  controlada pela configuração e pelos presets.

### 7.4 Navegador
- Sem multiplayer. O mundo carrega mais devagar que no APK, porque o motor
  roda sem threads.
- Os mundos ficam guardados no navegador (IndexedDB): limpar os dados do site
  apaga os mundos. Cada navegador, e cada endereço da página, tem os seus.
- No contêiner o WebGL roda em software (4 a 5 FPS); o desempenho real
  depende da GPU de quem joga e não foi medido.

### 7.5 Mundos criados em versões anteriores
- Abrem normalmente. Os chunks que o jogador alterou ficam como estavam; os
  outros são gerados de novo pela versão atual e podem ganhar o bioma Selva,
  templos da selva e minas. Na divisa entre um chunk salvo e um chunk novo
  pode aparecer uma emenda no terreno.

### 7.6 Idioma
- Nomes de jogadores e de mundos, textos de placas e o chat não são
  traduzidos (são o que os jogadores escreveram).
- Um texto montado com valores numa tela já aberta muda de idioma quando a
  tela é aberta de novo; o menu principal se refaz na hora.

---

## 8. Problemas encontrados e correções (principais)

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
| Altar invocava o chefe com menos itens que o exigido (achado pelo `test_systems`) | Só conferia o item na mão | Confere a quantidade no servidor e no cliente |
| Botão "Correr" era desligado na hora se tocado com o jogador parado (achado pelo `test_touch`) | O jogador cancela `input.sprint` quando não anda | "Correr" virou um modo que persiste enquanto o joystick empurra para frente |
| Chuva cerca de 10 dB mais alta que o resto do ambiente | Mixagem da camada de clima | Nível da camada reduzido para soar como o ambiente |
| No celular, a paleta do criativo e a lista de receitas não rolavam | Cada item bloqueava o toque | Arrastar na vertical rola; na paleta, arrastar para o lado pega o item |
| "Segurar" disparava depois num espaço que já tinha sumido | Se a tela fechava com o dedo em cima, o toque continuava contando | O espaço zera o toque quando sai da tela |
| Barra de vida do chefe demorava a aparecer (achado pelo `test_systems`) | Era atualizada só de tempos em tempos | Atualizada a cada quadro |
| *Spawner* às vezes não gerava zumbis | Procurava o chão numa única altura | Procura em várias alturas |
| Palavras sob os botões de toque ficavam em português no modo inglês | Texto desenhado direto na tela não passa pela tradução automática | `button_label` traduz antes de desenhar, e o `test_lang` confere |
| Mensagem de rede malformada gerava erro do motor no registro | Uso de `JSON.parse_string` | Leitura com uma instância de `JSON`, que só devolve vazio |
| No HTML aberto do disco, o som não iniciava | O navegador recusa *worklets* de áudio em `blob:` numa página `file://` | Nesse caso a página usa URLs `data:` |
| Teste de reprodução às vezes falhava | Itens deixados no chão por etapas anteriores do teste eram coletados e mudavam a contagem de trigo | O teste remove os itens soltos antes |
| No celular, a câmera girava demais com um gesto pequeno (relatado ao jogar) | 0,35° por unidade de tela, cerca de 37° por centímetro de dedo, e quase o dobro com o celular em pé, porque a distância era medida pela largura da tela | Sensibilidade padrão 0,16 medida pelo lado menor da tela (cerca de 17° por centímetro); quem nunca mexeu no ajuste recebe o valor novo |
| Joystick muito sensível | Raio de menos de 1 cm e nenhuma zona morta | Raio de cerca de 1,1 cm, zona morta de 12 % e o mesmo tamanho deitado ou em pé |
| Runner reportava 0 falhas em testes abortados | Não havia sinal de término | Flag `finished` |
| Inferência de tipo em `Variant` gerava erros | Uso de `:=` com valores dinâmicos | Tipos explícitos |

---

## 9. Decisões técnicas

1. **GDScript puro e renderizador Compatibility (OpenGL ES 3)**, pela maior
   compatibilidade com aparelhos Android baratos. Os shaders dos blocos são
   *unshaded*, com a luz no vértice (r = céu, g = bloco, b = sombra de face × AO,
   a = tinta de bioma), o que dá custo de luz zero por pixel.
2. **IDs de bloco estáveis e apenas acrescentados**, para que mundos salvos
   continuem válidos depois das atualizações (o último id é 141).
3. **Dados em JSON** (`resources/`): blocos, itens, receitas, fundição,
   trocas e traduções. Novos conteúdos não exigem mudar código.
4. **Assets gerados por script** (`tools/gen_textures.py`, `gen_audio.py`,
   `gen_data.py`), o que deixa a licença limpa e permite regenerar tudo. Os
   blocos e sons novos usam sementes próprias, então os antigos saem
   idênticos byte a byte.
5. **Rede com RPCs num único nó `/root/Net`** e servidor autoritativo para o
   mundo. Os clientes geram o terreno pela seed e só os chunks alterados
   trafegam, o que economiza banda no celular.
6. **Salvamento por chunk modificado**: só chunks alterados vão para o disco,
   com escrita atômica e cópia de segurança.
7. **Testes executáveis sem GPU**: durante a espera o laço de renderização
   fica desligado e só é ligado para as capturas.
8. **Um plano de colocação para tudo**: a prévia, a colocação e a validação
   do anfitrião chamam `plan_place`, então nunca discordam.
9. **Estruturas grandes planejadas por célula**: templos e minas são
   decididos por célula da grade e seed, e cada chunk desenha só a sua parte,
   então o resultado não depende da ordem de carregamento.
10. **Código da sala sem servidor**: é só o endereço e a porta codificados,
    com dígito verificador. Por isso funciona sem infraestrutura, mas só onde
    o endereço é alcançável (a mesma rede ou uma porta aberta).
11. **Idioma**: os textos-fonte estão em português; `resources/i18n/en.json`
    vira uma tabela de tradução do motor, carregada só com o inglês escolhido
    (o motor usaria a tabela "en" como reserva para qualquer idioma). Textos
    com valores usam
    `Lang.fmt`, e mensagens de rede levam o modelo e os valores
    (`Lang.pack`), traduzidos em quem recebe. `tools/i18n.py check` falha se
    algum texto ficar sem tradução ou se um texto montado com valores escapar
    da tradução.
12. **Economia de bateria como teto**: `Settings.eff()` devolve o valor
    limitado sem alterar as escolhas guardadas.
13. **Navegador sem threads**: a versão com threads exige isolamento de
    origem (COOP/COEP), que um arquivo aberto do disco não tem. Os dados vão
    em JSON e, no HTML único, compactados com gzip e abertos pelo próprio
    navegador (`DecompressionStream`).

---

## 10. Próximos passos sugeridos
1. Instalar o APK num celular Android e medir FPS por preset, com e sem
   economia de bateria.
2. Testar o multiplayer entre dois aparelhos na mesma rede Wi-Fi:
   descoberta, código da sala e reconexão.
3. Servidor de retransmissão para jogar pela internet sem abrir porta.
4. Inventário com autoridade do servidor, para servidores públicos.
5. Build Gradle com SDK oficial e AAB de release.
6. Mais idiomas, usando `tools/i18n.py` (veja o README).
7. Testes automatizados para o Guardião do Vazio e para os aldeões abrindo
   portas.
