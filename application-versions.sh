#!/bin/sh

# Leer nombre del paquete
name=$(jq -r '.name' package.json)

# Obtener ultimo commit
commit=$(git rev-parse --short HEAD)

# Obtener historial de commits y transformarlo a [a,b,c,...] array.
commits=$(git log --pretty=format:"%h")

commit_array="["

for commit in $commits; do
  commit_array="$commit_array\"$commit\","
done

commits="${commit_array%,}]"

# Construir el objeto final
final_report=$(jq -n \
  --arg commit "$commit" \
  --argjson commits "$commits" \
  '{commit: $commit, commits: $commits}')

final_report_file="${name}--versions.json"  

# Guardar en archivo
echo "$final_report" > "${final_report_file}"
echo "✅ Reporte guardado en: ${final_report_file}"
