#!/bin/zsh
# Compila o app e cria o instalador "Baba-de-Olho.dmg" ao lado desta pasta.
set -e
cd "${0:A:h}"
./construir.sh
DMG="../Baba-de-Olho.dmg"
PASTA=$(mktemp -d)
ditto "../Babá de Olho.app" "$PASTA/Babá de Olho.app"
ln -s /Applications "$PASTA/Aplicativos"
cp LICENSE "$PASTA/Licença.txt"
cat > "$PASTA/Como instalar.txt" <<'TXT'
BABÁ DE OLHO: COMO INSTALAR

1. Arraste "Babá de Olho" para a pasta "Aplicativos".
2. Abra o app pela pasta Aplicativos. O Mac vai avisar que não conseguiu
   verificar o app. Clique em OK (não mova para o Lixo).
3. Abra Ajustes do Sistema > Privacidade e Segurança, role até o fim e
   clique em "Abrir Mesmo Assim". Confirme com a sua senha do Mac.
   No macOS 14: clique no app com o botão direito e escolha Abrir.
4. Permita o uso da câmera, do microfone e, se o Mac pedir, da rede local.

O aviso aparece porque o app não tem certificado pago da Apple.
Só abra se você baixou de: https://github.com/athossouza/baba-de-olho

Este app é um apoio e não substitui a supervisão de um adulto.
TXT
rm -f "$DMG"
hdiutil create -quiet -volname "Babá de Olho" -srcfolder "$PASTA" -format UDZO "$DMG"
rm -rf "$PASTA"
shasum -a 256 "$DMG"
