---
name: gnome-bluetti-monitor
description: Mostra a bateria, a entrada e a saída de uma estação de energia Bluetti (EB3A, AC200, AC180...) na barra do GNOME via Bluetooth LE, com a extensão Bluetti Monitor e, nos modelos com BLE criptografado, o daemon dela. Use quando o usuário quer "monitorar a bateria da Bluetti", "ver a estação de energia no Ubuntu" ou ao preparar uma máquina nova que fica perto da estação.
license: MIT
---

# Bateria da Bluetti na barra do GNOME

A extensão [Bluetti Monitor](https://github.com/boglab33/bluetti-gnome) (não oficial) lê a
estação direto por Bluetooth LE (BlueZ), sem nuvem nem conta: ícone de bateria e
`90%  +13 −158 W` na barra, diagrama de fluxo de energia, gráfico de histórico e, nos modelos sem
criptografia, os botões das saídas AC e DC/USB.

| Modelo | BLE | Como lê |
|--------|-----|---------|
| AC200PL, AC200M, AC300, AC500, EP500... | aberto | a própria extensão, direto pelo BlueZ |
| EB3A, AC180, AC70 e outros V2 | criptografado | daemon Python (`bluetti-bt-lib`) que publica no D-Bus `io.github.BluettiMonitor`; **só leitura** |

O script descobre sozinho pelo scan qual é o caso.

## Passos
```bash
bash scripts/bluetti.sh --dry-run
bash scripts/bluetti.sh                                    # scan, instala e configura
bash scripts/bluetti.sh --address AA:BB:CC:DD:EE:FF --model EB3A --encrypted
```
`scripts/` é relativo à pasta desta skill. Não usa `sudo`, então pode rodar pelo Bash tool.
O script:
1. clona (ou atualiza) a extensão em `~/.local/src/bluetti-gnome`. Ela ainda está em revisão no
   extensions.gnome.org, então não dá para usar o `InstallRemoteExtension`;
2. se a versão do GNOME não estiver no `shell-version` do `metadata.json`, acrescenta a versão
   atual (o autor testou só no GNOME 51; no 50 funcionou);
3. faz o scan BLE (`gjs -m tools/read-station.js scan`) e pega a primeira Bluetti. Sem estação
   ao alcance, **pula sem erro**: dá para rodar o setup inteiro numa máquina longe dela;
4. modelo criptografado: grava `~/.config/bluetti-monitor/config.toml` (endereço, modelo,
   `encryption = true`) e roda `install.sh --with-daemon`, que cria o venv em
   `~/.local/lib/bluetti-monitor` e o serviço de usuário `bluetti-monitor.service`. Modelo
   aberto: `install.sh` só com a extensão;
5. confere se o daemon conectou e mostra o percentual.

Depois: **logout/login**. Então confira o ícone de bateria na barra do topo.

Antes de rodar, feche o app BLUETTI no celular: a estação aceita uma conexão BLE por vez.

## Conferir
```bash
gnome-extensions info bluetti-monitor@boglab33.github.io | grep State     # ACTIVE após o login
systemctl --user status bluetti-monitor.service                           # só modelo criptografado
busctl --user call io.github.BluettiMonitor /io/github/BluettiMonitor io.github.BluettiMonitor GetState
```
O `GetState` devolve um JSON com `connected`, `soc` (%), `ac_in`, `dc_in`, `ac_out`, `dc_out` e
`eta_minutes`.

## Gotchas
- **`State: OUT OF DATE`**: a versão do GNOME não está no `shell-version` do metadata. O script
  corrige, mas só vale no próximo login.
- **Não dá para carregar sem logout no Wayland.** `gnome-extensions disable`/`enable` não relê o
  `metadata.json` (a extensão continua OUT OF DATE), e o `ReloadExtension` do D-Bus responde
  `NotSupported: ReloadExtension is deprecated`. `Alt+F2 r` só existia no X11. O daemon, por ser
  um serviço separado, já fica lendo antes do login.
- **Botões AC/DC não funcionam** nos modelos criptografados: o daemon ainda não suporta escrita.
- **App BLUETTI não conecta** enquanto a extensão ou o daemon estiver conectado. Para usar o app:
  `systemctl --user stop bluetti-monitor.service` (modelo criptografado) ou desligue *Stay
  connected* nas configurações da extensão.
- **Scan não acha a estação**: confira `bluetoothctl show` (`Powered: yes`) e se o celular não
  está conectado nela.
- **Histórico vazio depois do login**: o gráfico só grava enquanto a extensão está carregada
  (`~/.cache/bluetti-monitor/history.json`).
- **Repo público**: não versione o `config.toml`. O endereço BLE é da sua estação; o script
  descobre pelo scan.

## Reverter
```bash
bash ~/.local/src/bluetti-gnome/install.sh --uninstall   # mantém ~/.config/bluetti-monitor
```

## Relacionado
Parte do [[setup-gnome-workstation]].
