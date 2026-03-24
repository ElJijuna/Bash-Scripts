#!/bin/sh

# Leer nombre del paquete
name=$(jq -r '.name' package.json)

# Obtener último commit corto
commit=$(git rev-parse --short HEAD)

# Obtener historial de commits con autor y committer
commit_list=$(git log --pretty=format:'{"commit":"%h","author":"%an","author_email":"%ae","committer":"%cn","committer_email":"%ce"},')

# Construir array JSON válido
commit_array="[${commit_list%,}]"

# Construir el objeto final
final_report=$(jq -n \
  --arg commit "$commit" \
  --argjson commits "$commit_array" \
  '{commit: $commit, commits: $commits}')

final_report_file="${name}--versions.json"

# Guardar en archivo
echo "$final_report" > "$final_report_file"
echo "✅ Reporte guardado en: $final_report_file"
