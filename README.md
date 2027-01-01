<img src="icone.png" width="128" alt="Ícone do Babá de Olho: um monitor com uma lua dormindo e duas estrelas">

# Babá de Olho: use o MacBook como babá eletrônica e veja o bebê no iPhone ou em outro Mac

**Babá de Olho** é um app para Mac que transforma o MacBook em **babá eletrônica com câmera e som**. O Mac fica no quarto com o bebê, e você acompanha a imagem e o som ao vivo no navegador do iPhone, do iPad ou de outro Mac, pelo mesmo Wi-Fi.

Não precisa instalar nada no aparelho de quem assiste, criar conta nem pagar assinatura. A imagem vai direto do Mac para ele, sem passar pela nuvem.

> **Importante:** é um apoio e não substitui a supervisão de um adulto. Não é um dispositivo médico nem de segurança. Teste tudo antes de usar com o bebê.

**[⬇️ Baixar para Mac](https://github.com/athossouza/baba-de-olho/releases/latest/download/Baba-de-Olho.dmg)** (grátis, macOS 14 ou mais novo) · [Como instalar](#instalar)

## A história: esqueci a babá eletrônica em casa

Se você tem filho pequeno, conhece a lista: fralda, roupa extra, mamadeira, brinquedo. Um dia eu saí de casa e só depois percebi o que tinha ficado para trás: **a babá eletrônica**.

Eu precisava monitorar meu filho e não tinha como. Mas tinha um MacBook, com câmera e microfone, e um iPhone no bolso. Por que um não podia cuidar da imagem e o outro me mostrar?

O que eu queria era simples: deixar o Mac perto dele, ver e ouvir pelo iPhone e **não correr o risco de o Mac dormir e a imagem parar sem eu perceber**. Foi daí que nasceu o Babá de Olho, e é por isso que ele toca uma sirene quando o sinal cai.

Deixei o código aberto para outros pais e mães que passem pelo mesmo aperto. Se você também esqueceu a babá eletrônica, espero que ajude.

## Para que serve

- Improvisar quando você **esqueceu a babá eletrônica** em casa ou está viajando.
- Usar um MacBook que você já tem como **monitor de bebê**, sem comprar uma câmera.
- Ver e ouvir o bebê pelo iPhone ou por outro Mac enquanto você está em outro cômodo.
- Ter uma **babá eletrônica por Wi-Fi local**, sem enviar vídeo do seu filho para a internet.
- Ser avisado se a transmissão parar, em vez de descobrir depois.

## Recursos

- **Vídeo e som ao vivo:** 720p, a cerca de 10 quadros por segundo, com som contínuo.
- **Alarme de queda:** se o sinal parar por cerca de 6 segundos, o aparelho de quem assiste mostra uma tela vermelha, toca uma sirene e tenta reconectar.
- **Mac acordado:** impede o repouso automático do Mac e da tela enquanto o app está aberto.
- **Mac em silêncio:** deixa o som do Mac mudo enquanto o app está aberto, para uma notificação não acordar o bebê, e devolve o som ao fechar.
- **Outro Mac como monitor:** tela cheia, janela flutuante por cima dos outros apps e tela sempre acesa.
- **Recuperação automática:** se a câmera ou o microfone pararem, o app tenta religá-los.
- **Aviso de bateria:** avisa quando o Mac sai da tomada e toca o alarme com 20% de bateria ou menos.
- **Indicador de barulho:** com sensibilidade ajustável.
- **Conexão fácil:** QR code, AirDrop ou Handoff.
- **Controle de acesso:** código exclusivo, que você pode trocar para desconectar todos os aparelhos.

## Instalar

Você precisa de um Mac com macOS 14 ou mais novo e de um iPhone, iPad ou outro Mac no mesmo Wi-Fi.

1. **[Baixe o instalador](https://github.com/athossouza/baba-de-olho/releases/latest/download/Baba-de-Olho.dmg)** e abra o arquivo `Baba-de-Olho.dmg`.
2. Arraste o **Babá de Olho** para a pasta **Aplicativos**.
3. Abra o app. O Mac vai avisar que não conseguiu verificá-lo: feche o aviso **sem** mover o app para o Lixo.
4. Vá em **Ajustes do Sistema › Privacidade e Segurança**, role até o fim e clique em **Abrir Mesmo Assim**. Confirme com a senha do Mac. No macOS 14, também dá para clicar no app com o botão direito e escolher **Abrir**.
5. Permita **câmera** e **microfone** e, se o Mac pedir, **rede local** e **conexões de entrada**.

Os passos 3 e 4 só são necessários na primeira abertura de cada versão.

### Por que o Mac mostra esse aviso?

Para o app abrir sem aviso, ele precisaria ser verificado pela Apple, o que exige uma conta paga de desenvolvedor. O Babá de Olho é gratuito e não tem essa verificação, então **a Apple não o analisou**. Baixe somente desta página. Se preferir, leia o código e compile você mesmo.

O app foi testado em um Mac com Apple Silicon e macOS 27. Ele também é compilado para Macs com Intel e para o macOS 14 em diante, mas ainda não foi testado nesses aparelhos. Se der problema, [abra uma issue](https://github.com/athossouza/baba-de-olho/issues).

### Compilar o código

Requer as ferramentas de linha de comando do Xcode (`xcode-select --install`).

```bash
git clone https://github.com/athossouza/baba-de-olho.git
```

```bash
./baba-de-olho/construir.sh
```

O `Babá de Olho.app` aparece ao lado da pasta `baba-de-olho`. Para gerar o instalador, use `empacotar.sh`.
Cada nova compilação muda a assinatura local do app, então o macOS pode pedir as permissões de novo.

## Como usar

1. Abra o app no Mac, na tomada e com a tampa aberta.
2. No aparelho que fica com você, no mesmo Wi-Fi, abra a página de um destes jeitos:
   - **QR code:** aponte a câmera do iPhone para a janela do app.
   - **AirDrop:** clique em **Enviar por AirDrop** e escolha o aparelho.
   - **Handoff:** com o app em uso no Mac, abra o seletor de apps do iPhone (ou olhe o Dock do outro Mac) e escolha a sugestão. Exige a mesma Conta Apple, Bluetooth e Handoff ligados nos dois.
3. Toque em **Começar a monitorar** e depois em **Testar alarme**.

No iPhone: Bloqueio Automático em **Nunca**, na tomada, volume alto e a página sempre aberta.

### Usar outro Mac como monitor

O app fica só no Mac do quarto; no seu, basta o navegador. Abra a página pelo AirDrop ou pelo Handoff e clique em **Começar a monitorar**.

- **Janela flutuante:** mostra o bebê em uma janelinha por cima dos outros apps. Se o sinal cair, ela também fica vermelha.
- **Tela cheia:** clique no botão ou dê dois cliques na imagem. Esc volta ao normal.
- **Tela acesa:** a página impede o Mac de apagar a tela enquanto a aba está à vista. O painel avisa se o navegador não permitir.
- **Deixe a tampa aberta**, o Mac na tomada e o volume alto. Com a tampa fechada, o som e o alarme param.

### Quem pode assistir

Quem tem o link e está no mesmo Wi-Fi pode assistir, em mais de um aparelho ao mesmo tempo. O Handoff só aparece em aparelhos da mesma Conta Apple.
Para tirar o acesso de todos, clique em **Trocar…** ao lado do código: os aparelhos são desconectados com um aviso sonoro e os links antigos deixam de funcionar.

## Limites e segurança

- Com o iPhone bloqueado ou em outro app, o som e o alarme podem parar.
- Fechar a tampa, desligar ou reiniciar o Mac interrompe o monitoramento. Desligue a instalação automática de atualizações do macOS.
- O app não abre sozinho depois de reiniciar.
- A câmera do Mac não tem visão noturna; deixe uma luz fraca acesa.
- A transmissão exige o código do QR, mas não é criptografada. Use só em um Wi-Fi de confiança e não exponha as portas 8420 e 8421 na internet.

## Perguntas frequentes

**Dá para usar o MacBook como babá eletrônica?**
Sim. O app usa a câmera e o microfone do Mac e transmite para o seu iPhone, iPad ou outro Mac pelo Wi-Fi. O Mac precisa ficar com a tampa aberta e, de preferência, na tomada.

**Preciso instalar um aplicativo no iPhone?**
Não. O monitor abre no Safari, e você pode salvá-lo na Tela de Início.

**O vídeo do bebê vai para a internet?**
Não. A transmissão fica na rede local, e o app não usa servidores externos nem grava vídeo.

**Esqueci a babá eletrônica e estou viajando. Funciona no Wi-Fi do hotel?**
Depende. Muitas redes de hotel impedem que os aparelhos conversem entre si, e a transmissão não é criptografada. Prefira uma rede de confiança, como a da casa de parentes.

**Funciona pelo 4G ou 5G, longe do bebê?**
Não. O aparelho que assiste precisa estar no mesmo Wi-Fi que o Mac do quarto.

**Posso assistir em outro MacBook?**
Sim. Abra a página no navegador dele; não precisa instalar o app. Veja [Usar outro Mac como monitor](#usar-outro-mac-como-monitor).

**Funciona em Android?**
A página usa recursos comuns dos navegadores, mas só foi testada no iPhone e no Mac.

**Mais de uma pessoa pode assistir?**
Sim, desde que tenha o link e esteja no mesmo Wi-Fi.

**As notificações do Mac podem acordar o bebê?**
O som, não: o app silencia o Mac enquanto está aberto, e você pode desligar isso na janela. Os avisos ainda podem aparecer na tela; para escondê-los, ligue o **Não Perturbe** na Central de Controle do Mac.

**Posso bloquear a tela do iPhone?**
Não é recomendado: com a tela bloqueada ou em outro app, o som e o alarme podem parar.

## Testar sem a câmera

```bash
"../Babá de Olho.app/Contents/MacOS/BabaDeOlho" --teste
```

Usa imagem e som simulados, com "TESTE" escrito na tela, nas portas 8430 e 8431 e com um código separado. Pode rodar junto com o monitor de verdade.

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `main.swift` | App do Mac: captura, servidor, energia e janela |
| `pagina.html` | Página de quem assiste, com o alarme |
| `icone.swift` | Desenha o ícone do Mac e do iPhone |
| `construir.sh` | Compila e assina o app localmente |
| `empacotar.sh` | Cria o instalador `.dmg` |

## Licença

Código aberto sob a [licença MIT](LICENSE): você pode usar, modificar e compartilhar, mantendo o aviso de licença. O app é fornecido sem garantia.

## In English

**Babá de Olho** ("keeping an eye out") is a baby monitor app for Mac. It turns a MacBook into a local Wi-Fi baby monitor: the Mac's camera and microphone stream live to the browser on an iPhone, iPad or another Mac, with no cloud, account or extra app. The viewing device sounds an alarm if the signal drops. The interface is in Brazilian Portuguese. Open source under the MIT License.
