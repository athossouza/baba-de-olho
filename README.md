<img src="icone.png" width="128" alt="Ícone do Babá de Olho: um olho com a lua na íris">

# Babá de Olho

Monitor de bebê local: o Mac fica com o bebê e o iPhone mostra imagem e som pelo Safari, no mesmo Wi-Fi. Sem nuvem e sem conta.

> É um apoio e não substitui a supervisão de um adulto. Teste tudo antes de usar com o bebê.

## O que faz

- Vídeo 720p a cerca de 10 quadros por segundo e som contínuo.
- Impede o repouso automático do Mac e da tela enquanto está aberto.
- Se a câmera ou o microfone pararem, tenta religar sozinho.
- Se o sinal parar por cerca de 6 segundos, o iPhone mostra tela vermelha, toca uma sirene e tenta reconectar.
- Avisa quando o Mac sai da tomada e toca o alarme com 20% de bateria ou menos.
- Indicador de barulho com sensibilidade ajustável.

## Compilar

Requer Mac com Apple Silicon, macOS 26 ou mais novo e as ferramentas de linha de comando do Xcode.

```bash
./construir.sh
```

O `Babá de Olho.app` é criado na pasta acima desta. Arraste-o para Aplicativos. Na primeira abertura, permita câmera e microfone.
Cada nova compilação muda a assinatura local do app, então o macOS pode pedir as permissões de novo.

## Usar

1. Abra o app no Mac, na tomada e com a tampa aberta.
2. No iPhone, no mesmo Wi-Fi, abra a página de um destes jeitos:
   - **QR code:** aponte a câmera para a janela do app.
   - **AirDrop:** clique em **Enviar para o iPhone** e escolha o aparelho.
   - **Handoff:** com o app em uso no Mac, abra o seletor de apps do iPhone e toque na sugestão. Exige a mesma Conta Apple, Bluetooth e Handoff ligados nos dois.
3. Toque em **Começar a monitorar** e depois em **Testar alarme**.

No iPhone: Bloqueio Automático em **Nunca**, na tomada, volume alto e a página sempre aberta.

### Quem pode assistir

Quem tem o link e está no mesmo Wi-Fi pode assistir, em mais de um aparelho ao mesmo tempo. O Handoff só aparece em aparelhos da mesma Conta Apple.
Para tirar o acesso de todos, clique em **Trocar…** ao lado do código: os aparelhos são desconectados com um aviso sonoro e os links antigos deixam de funcionar.

## Limites

- Com o iPhone bloqueado ou em outro app, o som e o alarme podem parar.
- Fechar a tampa, desligar ou reiniciar o Mac interrompe o monitoramento. Desligue a instalação automática de atualizações do macOS.
- O app não abre sozinho depois de reiniciar.
- A câmera do Mac não tem visão noturna; deixe uma luz fraca acesa.
- A transmissão exige o código do QR, mas não é criptografada. Use só em um Wi-Fi de confiança e não exponha as portas 8420 e 8421 na internet.

## Testar sem a câmera

```bash
"../Babá de Olho.app/Contents/MacOS/BabaDeOlho" --teste
```

Usa imagem e som simulados, com "TESTE" escrito na tela, nas portas 8430 e 8431 e com um código separado. Pode rodar junto com o monitor de verdade.

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `main.swift` | App do Mac: captura, servidor, energia e janela |
| `pagina.html` | Página do iPhone, com o alarme |
| `icone.swift` | Desenha o ícone do Mac e do iPhone |
| `construir.sh` | Compila e assina o app localmente |
