#!/bin/sh

# Validar parámetros
if [ -z "$1" ]; then
  echo "❌ Debes ingresar el nombre del reporte generado: cloc-languages--web-audit"
  exit 1
fi

report=$1
filename="$report.json"

# Obtener ultimo commit
commit=$(git rev-parse --short HEAD -- "$filename")

# Obtener historial de commits y transformarlo a [a,b,c,...] array.
commits=$(git log --pretty=format:"%h" -- "$filename")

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

final_report_file="${report}--versions.json"  

# Guardar en archivo
echo "$final_report" | jq -c > "${final_report_file}"
echo "✅ Reporte guardado en: ${final_report_file}"
