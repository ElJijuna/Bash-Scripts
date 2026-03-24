#!/bin/bash

# Validar parámetros
if [ -z "$1" ]; then
  echo "❌ Debes pasar el nombre del reporte para poder generarlo"
  exit 1
fi

report_name=$1
target=${2:-.} # opcional, por defecto el directorio actual
final_report_file="$report_name--trivy-report.json"

# Leer nombre del paquete
name=$(jq -r '.name' package.json)

# Fecha y hora
date=$(($(date +%s) * 1000))

# Commit
commit=$(git rev-parse --short HEAD)

# Ejecutar trivy
echo "🔍 Ejecutando trivy sobre: $target"
report=$(trivy fs "$target" --format json --quiet)

# Construir el objeto final
final_report=$(jq -n \
  --arg name "$name" \
  --arg date "$date" \
  --arg commit "$commit" \
  --argjson report "$report" \
  '{name: $name, date: $date, commit: $commit, report: $report}')

# Guardar en archivo
echo "$final_report" | jq -c > "${final_report_file}"
echo "✅ Reporte guardado en: ${final_report_file}"
