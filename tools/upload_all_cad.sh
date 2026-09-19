#!/bin/bash
# Upload automático de TODOS os arquivos CAD encontrados no sistema

cd /home/irismar/uber/tools

# Encontrar todos os arquivos CAD no diretório home
echo "🔍 Procurando arquivos CAD..."
find /home/irismar -type f \( -name "*.dwg" -o -name "*.dxf" -o -name "*.stp" -o -name "*.step" -o -name "*.iges" -o -name "*.igs" -o -name "*.sat" -o -name "*.sab" -o -name "*.prt" -o -name "*.asm" -o -name "*.sldprt" -o -name "*.sldasm" \) 2>/dev/null | head -20

# Pegar diretórios únicos
DIRS=$(find /home/irismar -type f \( -name "*.dwg" -o -name "*.dxf" -o -name "*.stp" -o -name "*.step" -o -name "*.iges" -o -name "*.igs" -o -name "*.sat" -o -name "*.sab" -o -name "*.prt" -o -name "*.asm" -o -name "*.sldprt" -o -name "*.sldasm" \) 2>/dev/null | xargs -r dirname | sort -u)

if [ -z "$DIRS" ]; then
    echo "❌ Nenhum arquivo CAD encontrado"
    exit 1
fi

echo "📁 Diretórios com arquivos CAD:"
echo "$DIRS"

# Upload de cada diretório
for dir in $DIRS; do
    echo ""
    echo "📤 Enviando: $dir"
    ./upload_cad_files.sh -s "$dir" --no-verify
done

echo ""
echo "✅ Todos os uploads concluídos!"
