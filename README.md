# 3DEnVar puro cíclico global com MPAS-A e MPAS-JEDI

Este pacote roda, do começo ao fim, uma assimilação de dados global em que a matriz B vem **só de um ensemble**.
Ele também é uma aula: siga as partes em ordem e, no fim, você terá feito e entendido o seu primeiro ciclo.

- **Malha:** global de 60 km (`x1.163842`), 55 níveis
- **Ensemble:** 40 membros do GEFS, levados 6 h à frente com o MPAS-A
- **Método:** 3DEnVar com FGAT, de 6 em 6 h
- **Período do exemplo:** 02/01/2026 00Z a 08/01/2026 00Z
- **Máquina:** JACI (CPTEC/INPE), com MPAS-JEDI 3.0.2 já compilado

> **Estado dos testes.** Os scripts do ciclo são os que já rodaram no JACI para janeiro de 2026, com caminhos configuráveis.
> O encadeamento completo deste pacote foi testado só em simulação, com jobs e modelos fictícios. Comece pelos 2 ciclos da Parte 4.

**Sumário**

1. [A ideia em cinco minutos](#parte-1--a-ideia-em-cinco-minutos)
2. [O caminho dos dados](#parte-2--o-caminho-dos-dados)
3. [Preparar a sua área: caminhos de entrada e saída, passo a passo](#parte-3--preparar-a-sua-área)
4. [Primeiro experimento: 2 ciclos](#parte-4--primeiro-experimento-2-ciclos)
5. [Passo a passo, com o que conferir](#parte-5--passo-a-passo-com-o-que-conferir)
6. [Ler o resultado](#parte-6--ler-o-resultado)
7. [O YAML da análise, bloco a bloco](#parte-7--o-yaml-da-análise-bloco-a-bloco)
8. [Exercícios](#parte-8--exercícios)
9. [Consulta: caminhos, espaço, IODA e erros](#parte-9--consulta)

---

## Parte 1 — A ideia em cinco minutos

### O problema

Temos uma previsão curta do modelo, o *background* $x_b$, e observações $y$. As duas têm erro. A análise $x_a$ é o estado
que melhor concilia as duas, e é obtida minimizando:

$$
J(x) = \frac{1}{2}(x-x_b)^T B^{-1} (x-x_b) + \frac{1}{2}\,(y-H(x))^T R^{-1} (y-H(x))
$$

- $B$: covariância dos erros do background.
- $R$: covariância dos erros das observações.
- $H$: operador de observação; transforma o estado do modelo no que o instrumento mediria.

**A matriz B é quem espalha a informação.** Uma radiossonda mede em um ponto. É a B que diz quanto, até onde e em quais
outras variáveis essa medida corrige o modelo.

### De onde vem a B

| Método | Origem da B | Consequência |
|---|---|---|
| 3DVar | climatologia (B estática) | é a mesma todos os dias |
| **3DEnVar puro (este pacote)** | **ensemble do próprio dia** | **muda com a situação: frente, ciclone, jato** |
| 3DEnVar híbrido | mistura das duas | meio-termo |

No 3DEnVar puro, com $N$ membros:

$$
B = L \circ \frac{1}{N-1}\sum_{i=1}^{N} (x_i-\bar{x})(x_i-\bar{x})^T
$$

Onde os membros discordam entre si, a B é grande e a observação pesa mais. Onde concordam, pesa menos.

### Por que existe o $L$ (localização)

Com só 40 membros, pontos muito distantes aparecem correlacionados por acaso. A localização $L$ corta essas correlações
falsas, reduzindo-as com a distância. Aqui ela usa os comprimentos de Jung et al. (2024): **1200 km** na horizontal e
**6 km** na vertical.

### O que é FGAT

*First Guess at Appropriate Time*. As observações chegam ao longo de 6 h, não todas na hora da análise. Com FGAT, cada uma é
comparada com o background **do seu horário**, interpolado entre −3 h, 0 e +3 h.

A B, porém, usa os membros só na hora central. Por isso o método é 3DEnVar, e não 4DEnVar.

---

## Parte 2 — O caminho dos dados

```mermaid
flowchart TD
    GFS[GFS 0,25°] --> LIVRE[Rodada livre do MPAS-A, 48 h]
    GEFS[GEFS 0,5°, 40 membros] --> INI[Condição inicial de cada membro]
    INI --> MEM[Previsão de 6 h de cada membro]
    BUFR[BUFR do GDAS] --> IODA[Observações em IODA]
    GDAS[Viés do GDAS] --> VARBC[Viés inicial do AMSU-A]
    LIVRE -->|background do 1º ciclo| DA[3DEnVar-FGAT]
    MEM -->|matriz B| DA
    LOC[Localização NICAS] --> DA
    IODA --> DA
    VARBC --> DA
    DA --> FC[Previsão de 9 h]
    FC -->|background do ciclo seguinte| DA
```

### Como os horários se encaixam

Para a análise de **02/01 às 00Z**:

| Peça | Origem |
|---|---|
| Background em −3, 0 e +3 h | previsão de 9 h do ciclo anterior; no 1º ciclo, a rodada livre de 01/01 00Z (+21, +24 e +27 h) |
| 40 membros válidos às 00Z | GEFS de 01/01 18Z + 6 h de MPAS-A |
| Observações | de 21Z de 01/01 a 03Z de 02/01 |

> **Por que a previsão tem 9 h, se o ciclo é de 6 h?** Porque o ciclo seguinte precisa do background em +3, +6 e +9 h.

### De onde saem 40 membros, se o GEFS tem 30

Os que faltam vêm de rodadas anteriores do GEFS, válidas na mesma hora:

| Membros | Rodada do GEFS | Horário usado |
|---|---|---|
| 01 a 30 | a da hora | f000 |
| 31 a 60 | 6 h antes | f006 |
| 61 a 80 | 12 h antes | f012 |

Os membros **não** são corrigidos pela análise: a cada ciclo, partem de novo do GEFS.

---

## Parte 3 — Preparar a sua área

Esta parte não supõe que você já tenha mexido em scripts. Siga os passos na ordem, sem pular.

### Antes de começar

Você precisa de:

- Conta no JACI e uma área de projeto, em `/lustre/projetos/PROJETO`.
- Leitura em `/lustre/projetos/satdas/diego_workdir`, onde estão os programas compilados.
- Leitura em `/oper/dados/dboper`, de onde vêm as observações do GDAS.
- Acesso às filas `pesqextra` e `aux`.
- `python3` com `numpy` e `h5py`, para o viés do AMSU-A. Teste: `python3 -c "import numpy, h5py"` não pode mostrar erro.
- Espaço em disco: cerca de 350 GB para o teste de 2 ciclos; cerca de 4 TB para o período todo.

Nos exemplos, a pasta do aluno é **`/lustre/projetos/satdas/maria`**. Onde ela aparecer, escreva a **sua**: troque `satdas`
pelo seu projeto e `maria` pelo nome da sua pasta.

### Passo 1 — Entrar na sua pasta e baixar o pacote

No terminal, já conectado ao JACI, rode uma linha por vez:

```bash
mkdir -p /lustre/projetos/satdas/maria        # cria a sua pasta, se ainda não existir
cd /lustre/projetos/satdas/maria              # entra nela
git clone https://github.com/Science-DFix/3DEnVar_Puro_Ciclo.git
cd 3DEnVar_Puro_Ciclo                         # entra no pacote
pwd                                           # mostra onde você está
```

O último comando tem de mostrar `/lustre/projetos/satdas/maria/3DEnVar_Puro_Ciclo`.
**Todos os próximos comandos são dados dentro dessa pasta.**

### Passo 2 — Entender o que é uma variável de caminho

Os scripts precisam saber **onde ler** (entrada) e **onde gravar** (saída). Cada lugar desses fica guardado em uma *variável*,
uma linha assim:

```bash
DIR_GEFS="${DIR_SOURCE}/datainput/GEFS"       # AAAA/MM/DD/HH; ~115 GB no período padrão
```

| Pedaço | O que é | Posso mudar? |
|---|---|---|
| `DIR_GEFS` | nome da variável | **não**: os scripts procuram por esse nome |
| `=` | liga o nome ao valor | não, e **sem espaço** antes ou depois |
| `"..."` | o valor: o caminho da pasta, entre aspas | **sim, é só isto que se muda** |
| `# ...` | comentário, ignorado pelo computador | não é preciso |

`${DIR_SOURCE}` quer dizer "coloque aqui o valor de `DIR_SOURCE`", que é a sua pasta mais `/SOURCE`. Para a Maria:

```
${DIR_SOURCE}/datainput/GEFS   →   /lustre/projetos/satdas/maria/SOURCE/datainput/GEFS
```

Por isso, **você não precisa escrever a sua pasta em cada variável**. Ela é informada uma vez só, no Passo 6.

### Passo 3 — Decidir se você precisa mudar algum caminho

Ache a sua situação:

| Sua situação | O que mudar |
|---|---|
| É a minha primeira vez, quero seguir a aula | **nenhum caminho**; vá para o Passo 4 e mude só a data |
| Minha área tem pouco espaço, quero gravar em outro disco | `DIR_GEFS`, `DIR_ENS_INIT`, `DIR_ENS_PREV` e `DIR_CICLO` |
| Já tenho GEFS, membros ou observações prontos | a variável daquele dado (exemplo B, no Passo 5) |
| Compilei o meu próprio `obs2ioda` | `OBS2IODA` |
| Vou fazer outro experimento sem apagar o anterior | `DIR_CICLO` |

Esta é a lista completa, na ordem em que aparece no arquivo.

**Programas**

| Variável | O que é | Mudar? |
|---|---|---|
| `DIR_BUILD_MPAS` | MPAS-A e MPAS-JEDI compilados | só se tiver a sua compilação |
| `OBS2IODA` | programa que converte BUFR em IODA (é um arquivo, não uma pasta) | só se compilou o seu |
| `OBS_ERRTABLE` | tabela de erros de observação (é um arquivo) | não |

**Entrada: o que já existe no JACI.** O pacote só lê daqui.

| Variável | O que é | Mudar? |
|---|---|---|
| `DIR_GFS_JACI` | GFS | não |
| `DIR_OBS_JACI` | observações do GDAS, em BUFR | não |

**Entrada: o que o pacote baixa ou converte para você.** As pastas são criadas sozinhas.

| Variável | O que é | Mudar? |
|---|---|---|
| `DIR_GFS` | horários do GFS que faltarem no JACI | não |
| `DIR_GEFS` | GEFS dos membros | se faltar espaço (~115 GB) ou se já tiver |
| `DIR_PREPBUFR48` | PrepBUFR de 48 h, com as aeronaves | não |
| `DIR_IODA` | observações convertidas | se já tiver |
| `DIR_IODA_AVIAO` | aeronaves convertidas | se já tiver |
| `DIR_SATBIAS_BASE` | viés inicial do AMSU-A | não |
| `FILE_BASE` | malha e modelos de namelist | não |

**Saída: os resultados**

| Variável | O que é | Mudar? |
|---|---|---|
| `DIR_INIT_GLOBAL` | condição inicial da rodada livre | não |
| `DIR_PREV_GLOBAL` | previsão da rodada livre | não |
| `DIR_ENS_INIT` | trabalho dos membros | se faltar espaço (até ~1,5 TB) |
| `DIR_ENS_PREV` | previsões dos membros | se faltar espaço (~3,7 TB) ou se já tiver |
| `DIR_LOC_BASE` | localização | não |
| `DIR_CICLO` | **análises e previsões do ciclo: o resultado final** | a cada novo experimento |

### Passo 4 — Abrir o `config.bash` e mudar a data

Esta primeira mudança é para treinar: encurtar o período para 2 ciclos.

1. Abra o arquivo no editor `nano`:

   ```bash
   nano config.bash
   ```

2. Procure a linha: aperte `Ctrl`+`W`, digite `CICLO_FIM=` e aperte `Enter`.
3. Com as **setas do teclado** (o mouse não move o cursor), vá até o número e troque só ele:

   ```bash
   CICLO_FIM="2026010800"      # antes
   CICLO_FIM="2026010206"      # depois
   ```

   A data é ano, mês, dia e hora, tudo junto: `2026` `01` `02` `06` é 02/01/2026 às 06Z.

4. Salve: `Ctrl`+`O` e depois `Enter`.
5. Saia: `Ctrl`+`X`.
6. Confira se gravou:

   ```bash
   grep "^CICLO_" config.bash
   ```

   ```
   CICLO_INICIO="2026010200"   # 1ª análise; tem de ser 00Z
   CICLO_FIM="2026010206"      # última análise (teste rápido de 2 ciclos: 2026010206)
   ```

> **Não tem `nano`?** Use o `vi`: `vi config.bash`, digite `/CICLO_FIM=` e `Enter` para achar a linha, aperte `i` para
> poder escrever, faça a troca, aperte `Esc`, digite `:wq` e `Enter` para salvar e sair. Para sair sem salvar: `Esc`, `:q!`
> e `Enter`.

### Passo 5 — Mudar um caminho (só se o Passo 3 indicou)

O modo de editar é o mesmo do Passo 4. Antes de escrever um caminho, veja se a pasta existe, com `ls`:

```bash
ls -d /lustre/projetos/satdas/disco_grande
```

Se aparecer `No such file or directory`, o caminho está errado. Copie e cole o caminho certo, em vez de digitar.

**Exemplo A — gravar as previsões dos membros em outro lugar**

```bash
DIR_ENS_PREV="${DIR_SOURCE}/dataout/PRV_Ensemble"                        # antes
DIR_ENS_PREV="/lustre/projetos/satdas/disco_grande/maria/PRV_Ensemble"   # depois
```

A última pasta não precisa existir: ela é criada no Passo 6. Você só precisa ter permissão de escrita no lugar.

**Exemplo B — usar dados que já estão prontos**

```bash
DIR_IODA="${DIR_SOURCE}/ioda_obs"                        # antes
DIR_IODA="/lustre/projetos/satdas/colega/ioda_obs"       # depois
```

Aponte para a pasta que **contém as datas**, e não para dentro de uma data. Os nomes têm de ser estes:

| Variável | Como os arquivos devem estar dentro dela |
|---|---|
| `DIR_IODA` | `2026010200/sfc_obs_2026010200.h5` |
| `DIR_IODA_AVIAO` | `2026010200/aircraft_obs_2026010200.h5` |
| `DIR_GEFS` | `2026/01/01/18/gep01.t18z.pgrb2a.0p50.f000` |
| `DIR_ENS_PREV` | `2026010118/e01/bg.2026-01-02_00.00.00.nc` |

> Se faltar alguma data, o pacote tenta criá-la **nessa mesma pasta**. Se a pasta é de um colega, combine antes.

**Exemplo C — começar um experimento novo sem apagar o anterior**

```bash
DIR_CICLO="${DIR_SOURCE}/dataout/JEDI_CYCL_3DENVAR_FGAT"     # antes
DIR_CICLO="${DIR_SOURCE}/dataout/JEDI_CYCL_TESTE_20MEMBROS"  # depois
```

**As cinco regras**

| | Certo | Errado |
|---|---|---|
| Sem espaço em volta do `=` | `DIR_GEFS="/lustre/x/GEFS"` | `DIR_GEFS = "/lustre/x/GEFS"` |
| Aspas retas, abrindo e fechando | `"/lustre/x/GEFS"` | `"/lustre/x/GEFS` ou `“/lustre/x/GEFS”` |
| Caminho completo, começando com `/` | `"/lustre/x/GEFS"` | `"x/GEFS"` ou `"../GEFS"` |
| Sem espaço nem acento nos nomes | `"/lustre/x/previsao_1"` | `"/lustre/x/previsão 1"` |
| Nome da variável intacto | `DIR_GEFS=` | `DIR_gefs=` ou `GEFS=` |

### Passo 6 — Informar a sua pasta e criar a área

É aqui que você diz qual é a sua pasta. Escreva o caminho dela, **sem** `/SOURCE` e **sem** o nome do pacote:

```bash
bash prepara_ambiente.bash /lustre/projetos/satdas/maria
```

O comando confere os programas, cria as pastas e mostra cada variável com o valor final:

```
OK: área pronta
PROGRAMAS
  ...
ENTRADA (já existe no JACI)
  DIR_GFS_JACI       /p/projetos/ioper/data/external/gfs_0p25
  DIR_OBS_JACI       /oper/dados/dboper/raw/arch/mod/ncep/gdas
ENTRADA (baixada ou convertida pelo pacote)
  DIR_GEFS           /lustre/projetos/satdas/maria/SOURCE/datainput/GEFS
  ...
SAÍDA
  DIR_ENS_PREV       /lustre/projetos/satdas/maria/SOURCE/dataout/PRV_Ensemble
  DIR_CICLO          /lustre/projetos/satdas/maria/SOURCE/dataout/JEDI_CYCL_3DENVAR_FGAT
  ...
```

Confira três coisas:

- [ ] Apareceu `OK: área pronta`.
- [ ] Os caminhos de **SAÍDA** estão na **sua** pasta, ou onde você escolheu no Passo 5.
- [ ] O `Espaço livre`, no fim, é suficiente.

**Se mudar um caminho depois, rode este mesmo comando de novo.** Ele não apaga nem sobrescreve nada.

A sua pasta fica anotada no arquivo `area.conf`. Se você errou a pasta, apague a anotação e repita o comando com a certa:

```bash
rm area.conf
bash prepara_ambiente.bash /lustre/projetos/satdas/maria
```

### Algo deu errado na configuração?

| O que apareceu | Causa | Como resolver |
|---|---|---|
| `DIR_GEFS: command not found` | espaço em volta do `=` | tirar o espaço |
| `ERRO: DIR_GEFS está com valor inválido` | caminho vazio, sem `/` no começo ou com espaço | corrigir a linha dessa variável |
| `ERRO: config.bash tem erro de escrita` | em geral, falta fechar uma aspa | `git diff config.bash` mostra as linhas que você mudou |
| `ERRO: config.bash foi salvo no formato do Windows` | arquivo editado no Windows | `sed -i 's/\r$//' config.bash` |
| `ERRO: a área do projeto não existe` | nome do projeto errado | conferir com `ls /lustre/projetos` |
| `ERRO: sem permissão de escrita` | a pasta é de outra pessoa | usar uma pasta sua |
| `ERRO: area.conf já aponta para outra área` | você já tinha informado outra pasta | `rm area.conf` e repetir |
| `FALTA ou sem leitura: ...` | sem acesso aos programas | pedir leitura ao dono da pasta que aparece na mensagem |
| `ERRO: rode antes: bash prepara_ambiente.bash` | o Passo 6 não foi feito | fazer o Passo 6 |

Para ver o que você mudou, ou para desfazer **todas** as suas mudanças no arquivo e recomeçar:

```bash
git diff config.bash          # mostra o antes (-) e o depois (+); aperte q para sair
git checkout config.bash      # volta ao original
```

---

## Parte 4 — Primeiro experimento: 2 ciclos

Veja o que falta:

```bash
bash roda_tudo.bash confere
```

Na primeira vez, quase tudo aparece como `FALTA`:

```
[gfs] FALTA
[obs] FALTA
[satbias] FALTA
...
[ciclo] FALTA
```

Agora escolha um dos dois jeitos.

**Para aprender: um passo por vez**, lendo a Parte 5 enquanto roda.

```bash
bash roda_tudo.bash gfs
bash roda_tudo.bash obs
# ... e assim por diante
```

**Para produzir: tudo de uma vez**, no nó de login. Ele submete cada job e espera terminar.

```bash
nohup bash roda_tudo.bash > roda_tudo.log 2>&1 &
tail -f roda_tudo.log
```

> **Parou com erro?** Corrija a causa e repita **o mesmo comando**. O que está pronto é pulado, até o nível de cada membro.

---

## Parte 5 — Passo a passo, com o que conferir

Os caminhos abaixo são os padrões, dentro de `SEU_DIRETORIO/SOURCE`.

### 1. `gfs` — condição inicial da rodada livre

Procura o GFS de 24 h antes do 1º ciclo no JACI. O horário que existe lá é aproveitado; **só o que falta é baixado**.

Confira: `bash roda_tudo.bash confere` mostra `[gfs] pronto`.

### 2. `obs` — observações em IODA

O JEDI não lê BUFR: ele lê IODA. Este passo converte os arquivos do GDAS e baixa as aeronaves à parte, do PrepBUFR
liberado após 48 h, porque o arquivo operacional vem sem a maior parte delas.

Confira:

```bash
ls SOURCE/ioda_obs/2026010200/
ls SOURCE/ioda_48h_aircraft_errtab_producao/2026010200/
```

Têm de existir `sfc`, `sondes`, `satwnd`, `gnssro`, `amsua_metop-b` e `amsua_metop-c` no primeiro, e `aircraft` no segundo.

### 3. `satbias` — correção de viés do AMSU-A

Baixa do GDAS os coeficientes de viés e os converte para o JEDI.

- **Por que é preciso:** a radiância medida difere da simulada de forma sistemática, por calibração, ângulo de visada e
  erros do modelo de radiação. A análise supõe observação sem viés; sem correção, esse erro vira temperatura falsa.
- **Por que baixar:** o VarBC ajusta os coeficientes a cada ciclo, mas precisa de um ponto de partida e da incerteza dele.
  Começar de zero levaria dias ou semanas até o ajuste. O GDAS já os tem, por sensor e canal.
- **Qual data:** a de 6 h antes do 1º ciclo. Para `2026010200`, o GDAS de 01/01/2026 18Z.
- **Depois do 1º ciclo:** entra o `satbias` que saiu da análise anterior; o do GDAS segue como referência (*prior*).

Confira em `SOURCE/FILE_BASE/satbias_gdas/2026010200/`: para cada sensor, um `satbias_*.nc4` e um `*_tlapmean.txt`.

### 4. `global` — rodada livre

MPAS-A global por 48 h, sem assimilação. Dela saem os três backgrounds do 1º ciclo.

Confira: `Forecast OK` em `SOURCE/dataout/PREV_MPAS/2026010100/tempo.log`.

### 5. `gefs` — dados dos membros

Baixa os arquivos `pgrb2a` e `pgrb2b` de cada membro, cerca de 4,5 GB por data.

Confira na tela: `2026010118: 40/40 membros`.

### 6. `prepara` — condição inicial dos membros

Para cada membro: GRIB → `ungrib` → `mpas_init_atmosphere`.

Confira: `0 falha(s)` em `2_gefs/ENS_PREP.1.out`. O número é a posição da data: 1 é a de 6 h antes da 1ª análise.

### 7. `preve` — previsão dos membros

6 h de MPAS-A para cada membro. Rodam 8 por nó, em lotes de cerca de 33 min; uma data com 40 membros leva cerca de 2 h 45.

Confira:

```bash
ls SOURCE/dataout/PRV_Ensemble/2026010118/*/bg.*.nc | wc -l      # tem de dar 40
```

> **Por que não usar o GEFS direto?** Os membros precisam estar na malha e na física do MPAS. As 6 h de previsão dão tempo
> para o modelo se ajustar, e as diferenças entre os membros passam a representar o erro de uma previsão de 6 h do MPAS.

### 8. `localizacao` — o $L$ da Parte 1

Calcula o NICAS de 1200 km e 6 km. Leva poucos minutos, roda **uma vez** e serve para todos os ciclos.
É gravado por processo MPI; por isso tem de usar o mesmo número de processos da análise (`NP_DA`).

Confira: `OK: 129 arquivos` em `3_localizacao/BUMPLOC.out`.

### 9. `ciclo` — análise e previsão

Para cada horário: monta o diretório, escreve o YAML, roda o 3DEnVar (cerca de 15 min) e a previsão de 9 h (cerca de 3 min).
O último horário tem só a análise.

Acompanhe:

```bash
tail -f 4_ciclo_3denvar/master_3dens_fgat.log
```

```
[DA] Rodando 3DEnVar Puro + FGAT (64 procs)...
[DA] SUCESSO em 14m 42s
[FC] Rodando mpas_atmosphere (64 procs)...
[FC] SUCESSO em 3m 3s
```

---

## Parte 6 — Ler o resultado

"Terminou sem erro" não quer dizer "a análise é boa". Faça estas quatro conferências.

```bash
cd SOURCE/dataout/JEDI_CYCL_3DENVAR_FGAT/CyclingDA_3DEnS_FGAT/2026010206
LOG=mpasjedi_3dens_fgat_2026010206.log
```

### 1. Terminou?

```bash
grep "status = 0" $LOG
```

### 2. A análise se aproximou das observações?

```bash
grep "Nonlinear Jo" $LOG
```

O $J_o$ aparece três vezes: no background, após o 1º *outer loop* e após o 2º. Ele tem de **cair**.
Valores reais de uma rodada deste ciclo (02/01/2026 06Z):

| Observação | Usadas no início | Jo/n no background | Jo/n na análise |
|---|---:|---:|---:|
| Superfície | 58.262 | 0,45 | 0,25 |
| Aeronaves | 212.150 | 0,54 | 0,40 |
| Radiossondas | 18.487 | 0,60 | 0,38 |
| Vento por satélite (satwind) | 9.955 | 0,61 | 0,40 |
| Vento por satélite (satwnd) | 25.368 | 0,66 | 0,50 |
| GNSS-RO | 424.974 | 1,12 | 0,64 |
| AMSU-A MetOp-B | 14.766 | 1,26 | 0,48 |
| AMSU-A MetOp-C | 44.029 | 1,10 | 0,57 |
| **Jo total** | | **717.913** | **406.346** |

**Como ler o Jo/n:** é **metade** da média dos quadrados de (observação − modelo) / erro da observação. A metade vem do ½ da
função custo; por isso a referência é **0,5**, e não 1.

- No background, espera-se um pouco **acima** de 0,5, porque ali se somam o erro da observação e o do modelo.
- Na análise, espera-se **abaixo** de 0,5, porque ela já usou essas observações.
- Muito acima sugere erro de observação subestimado, viés ou background ruim. Muito abaixo sugere erro superestimado.

Na tabela, a superfície já começa em 0,45 e o GNSS-RO termina em 0,64: são os dois primeiros erros de observação a revisar.

O número de observações usadas muda entre os *outer loops* porque o controle de qualidade é refeito.

### 3. A minimização convergiu?

```bash
grep "Norm reduction" $LOG | tail -1
```

A meta é `1e-3`, com no máximo 80 iterações por *outer loop*. No exemplo, o 2º parou no limite de iterações, com `0.0042`:
o gradiente caiu cerca de 240 vezes, sem chegar à meta. É um bom ponto para investigar (exercício 4).

### 4. O incremento faz sentido?

O incremento é análise menos background, e é nele que se vê a B agindo:

```python
import numpy as np, xarray as xr

an = xr.open_dataset("an_fgat.2026-01-02_06.00.00.nc")
bg = xr.open_dataset("bg_mid.nc")
d = an["theta"] - bg["theta"]
print(float(np.sqrt((d**2).mean())), float(abs(d).max()))
```

Faça o mapa de um nível e procure estruturas alongadas, que acompanham o escoamento. Ruído espalhado por regiões sem
observação é sinal de localização fraca ou de poucos membros.

### Onde estão os arquivos

| Arquivo | Conteúdo |
|---|---|
| `CyclingDA_3DEnS_FGAT/DATA/an_fgat.*.nc` | análise |
| `CyclingDA_3DEnS_FGAT/DATA/obsout/*.h5` | O−B, O−A e controle de qualidade de cada observação |
| `CyclingDA_3DEnS_FGAT/DATA/3dens_fgat_DATA.yaml` | configuração usada |
| `CyclingFC_3DEnS_FGAT/DATA/mpasout.*.nc` | previsão de 9 h |

---

## Parte 7 — O YAML da análise, bloco a bloco

O `4_ciclo_3denvar/setup_cycle_3dens_fgat.bash` escreve um YAML por ciclo. Abra um pronto e localize cada bloco.

**A função custo e a janela**

```yaml
cost function:
  cost type: 3D-FGAT
  time window:
    begin: '2026-01-02T03:00:00Z'
    length: PT6H
```

**O background nos três horários** — o `PseudoModel` não integra nada: só lê os arquivos.

```yaml
  model:
    name: PseudoModel
    tstep: PT3H
```

**A matriz B** — este é o coração do 3DEnVar puro. Veja que não existe bloco de B estática.

```yaml
  background error:
    covariance model: ensemble        # covariância das perturbações dos membros
    localization:
      localization method: SABER
      saber central block:
        saber block name: BUMP_NICAS  # o L da Parte 1
    members:
      - filename: .../PRV_Ensemble/2026010200/e01/bg.2026-01-02_06.00.00.nc
      - ...                           # um por membro
```

**O que é analisado** — umidade específica, pressão à superfície, temperatura e vento zonal e meridional.

```yaml
  analysis variables: [spechum, surface_pressure, temperature, uReconstructMeridional, uReconstructZonal]
```

**As observações** — cada tipo tem o seu operador $H$, o seu erro e os seus filtros. Os mais importantes:

| Filtro | O que faz |
|---|---|
| `PreQC` | respeita a marca de qualidade que veio no arquivo |
| `Background Check` | rejeita o que está a mais de 3 erros de observação do background |
| `Gaussian Thinning` | rareia dados densos (malha de 145 km), porque $R$ supõe erros independentes |

**A minimização** — dois *outer loops*. No segundo, $H$ é linearizado de novo em torno do estado já corrigido.

```yaml
variational:
  minimizer:
    algorithm: DRPCG
  iterations:
  - ninner: 80
  - ninner: 80
```

---

## Parte 8 — Exercícios

Faça uma mudança por vez. Antes de cada um, aponte `DIR_CICLO` para uma pasta nova (exemplo C do [Passo 5](#passo-5--mudar-um-caminho-só-se-o-passo-3-indicou)); assim, o experimento de
controle não é sobrescrito. GEFS, membros e observações são reaproveitados.

1. **Menos membros.** Use `MEMBROS=20` e rode o passo `ciclo`. O $J_o$ final muda? O incremento fica mais ruidoso?
2. **Localização mais curta.** Use `LOC_H="600.0e3"` e rode `localizacao` e `ciclo`. Compare o alcance do incremento em volta
   de uma observação isolada.
3. **Sem AMSU-A.** Em `4_ciclo_3denvar/master_3dens_fgat.bash`, ponha `USE_AMSUA_METOP_B=false` e `USE_AMSUA_METOP_C=false`.
   Onde a temperatura mais muda? Dica: oceanos do Hemisfério Sul.
4. **Convergência.** No mesmo arquivo, mude `NINNER` para 40 e para 120. Quanto o $J_o$ final muda, e quanto custa em tempo?
5. **Dispersão.** Calcule o desvio-padrão dos 40 membros em um nível e compare com o mapa do incremento. O incremento é maior
   onde há mais dispersão?

<details>
<summary>O que esperar</summary>

1. Com menos membros há mais correlações falsas, e a localização de 1200 km pode ficar longa demais.
2. O incremento fica mais concentrado perto das observações. Longe delas, a análise volta ao background.
3. O efeito costuma ser maior onde há poucas observações convencionais.
4. O $J_o$ cai com mais iterações, com ganho cada vez menor. Ajustar mais às observações não garante previsão melhor.
5. Em geral sim, desde que haja observações na região: dispersão sem observação não gera incremento.

Para saber se um experimento é de fato melhor, um ciclo não basta. Rode o período todo e verifique as previsões contra uma
referência independente.

</details>

---

## Parte 9 — Consulta

### Passos e logs

| Passo | Onde roda | Log |
|---|---|---|
| `gfs`, `obs`, `satbias`, `gefs` | nó de login | tela |
| `global` | job `MPAS_Sequence` | `1_mpas_global/MPAS_Sequence.out` |
| `prepara` | job `ENS_PREP` | `2_gefs/ENS_PREP.N.out` |
| `preve` | job `ENS_PREV` | `2_gefs/ENS_PREV.N.out` |
| `localizacao` | job `BUMPLOC` | `3_localizacao/BUMPLOC.out` |
| `ciclo` | job `JEDI_3DENS_FGAT` | `4_ciclo_3denvar/master_3dens_fgat.log` |

Os logs de cada membro ficam em `SOURCE/rodadas/MPAS-Ensemble/DATA/eNN`.

### Organização do repositório

```
config.bash              única configuração: caminhos, período, ensemble, filas
prepara_ambiente.bash    cria a área de trabalho
roda_tudo.bash           roda os passos, na ordem, e retoma de onde parou
0_dados/                 GFS, GEFS, observações e viés do AMSU-A
1_mpas_global/           rodada livre
2_gefs/                  condição inicial e previsão dos membros
3_localizacao/           NICAS
4_ciclo_3denvar/         análise e previsão cíclicas
file_base/               modelos de namelist e streams
```

### Caminhos

A lista completa das variáveis, com o que cada uma guarda e quando mudar, está no
[Passo 3 da Parte 3](#passo-3--decidir-se-você-precisa-mudar-algum-caminho).

### Espaço, tempo e memória

Para o período padrão, com 25 ciclos e 40 membros:

| Item | Espaço | Tempo |
|---|---|---|
| GEFS baixado | ~115 GB | depende da rede |
| Condições iniciais dos membros | até ~1,5 TB, apagadas após a previsão | — |
| Previsões dos membros | **~3,7 TB** | ~19 h com `NOS_ENS=4` |
| Ciclo | — | ~7 h 30 |

A análise usa cerca de **2,4 TB de memória**, em 2 nós da fila `aux`. Com mais de 40 membros, esse uso cresce e não foi testado.

### Compilar o seu `obs2ioda`

O passo `obs` usa o conversor já compilado no JACI. Para usar o seu, compile-o e aponte `OBS2IODA` em `config.bash`:

```bash
source /lustre/projetos/satdas/diego_workdir/env_wrf_wps.bash      # compiladores, NetCDF e BUFR (BUFR_LIB)
git clone https://github.com/NCAR/obs2ioda.git
mkdir obs2ioda/build && cd obs2ioda/build
cmake .. -DNCEP_BUFR_LIB=${BUFR_LIB} -DCMAKE_BUILD_TYPE=RelWithDebInfo
make                                                               # gera bin/obs2ioda_v3
```

A versão do JACI é a `11b9e60` com uma mudança: grava também o índice de qualidade dos ventos de satélite
(`qiWithoutForecast`), que este ciclo não usa. Os erros de observação vêm de `0_dados/obs_errtable`; com outra tabela, os
pesos das observações mudam.

### Mudar o período

Ajuste `CICLO_INICIO` (tem de ser 00Z) e `CICLO_FIM` e rode de novo. GFS, observações, viés e membros das novas datas são
obtidos pelos próprios passos. A localização é reaproveitada.

### Se der erro

| Mensagem | O que fazer |
|---|---|
| `FALTA ou sem leitura` no `prepara_ambiente.bash` | pedir leitura ao dono da instalação |
| `sem leitura em /oper/dados/...` | pedir acesso ao suporte do JACI |
| `os jobs acima ainda estão na fila` | esperar ou cancelar com `qdel` |
| `obs2ioda_v3 não encontrado` | compilar o `obs2ioda` e apontar `OBS2IODA` em `config.bash` |
| `FALTAM observações em ...` | ver se o BUFR daquele horário existe em `DIR_OBS_JACI` |
| `N falha(s)` em `ENS_PREP` ou `ENS_PREV` | rodar de novo: só os membros que faltam são refeitos |
| `ensemble insuficiente` | rodar o passo `preve` |
| `DA falhou` | ler o fim de `mpasjedi_3dens_fgat_DATA.log`, no diretório da análise |

### Para estudar mais

- [Tutorial do MPAS-JEDI, NCAR, agosto de 2026](https://www2.mmm.ucar.edu/projects/mpas-jedi/tutorial/202608NCAR/)
- [Guia do MPAS-A](https://www2.mmm.ucar.edu/projects/mpas/site/documentation/users_guide.html)
- Liu et al. (2022), 3DEnVar no MPAS-JEDI: <https://doi.org/10.5194/gmd-15-7859-2022>
- Jung et al. (2024), B estática multivariada: <https://doi.org/10.5194/gmd-17-3879-2024>
- [GEFS na nuvem da NOAA](https://registry.opendata.aws/noaa-gefs/)
