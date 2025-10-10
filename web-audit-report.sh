#!/bin/bash

# Validar parámetros
if [ -z "$1" ]; then
  echo "❌ Debes pasar el runtime (npm, yarn, pnpm, bun)"
  exit 1
fi

if [ -z "$2" ]; then
  echo "❌ Debes pasar el nombre del reporte para poder generarlo"
  exit 1
fi

runtime=$1
report_name=$2
final_report_file="$report_name--web-audit.json"
modo_auditoria=$3 # opcional

# Leer nombre del paquete
name=$(jq -r '.name' package.json)

# Fecha y hora
date=$(($(date +%s) * 1000))

# Commit
commit=$(git rev-parse --short HEAD)

# Ejecutar auditoría
report=$($runtime audit --json $modo_auditoria)

# Leer devDependencies como array
dev_deps=$(jq -r '.devDependencies | keys' package.json)

# Dependencias (solo si el runtime lo soporta)
if [ "$runtime" = "npm" ] || [ "$runtime" = "yarn" ] || [ "$runtime" = "pnpm" ]; then
  echo "🔍 Buscando árbol de dependencias"
  dependencies=$(
    $runtime outdated --json | jq \
      --argjson devDeps "$dev_deps" '
      with_entries(
        .key as $k |
        .value |= {
          current: .current,
          wanted: .wanted,
          latest: .latest,
          dev: ($devDeps | index($k) != null)
        }
      )')
else
  dependencies="{}"
fi

# Versiones
if [ "$runtime" = "bun" ]; then
  echo "📦 Obteniendo versión de bun, node y v8"
  bun_version=$(bun --version)
  node_version=$(node --version)
  v8_version=$(node -p "process.versions.v8")
  versions=$(jq -n --arg bun "$bun_version" --arg node "$node_version" --arg v8 "$v8_version" \
    '{bun: $bun, node: $node, v8: $v8}')
else
  echo "📦 Obteniendo versión de npm, node y v8"
  versions=$($runtime version --json | jq '{npm, node, v8}')
fi

# Construir el objeto final
final_report=$(jq -n \
  --arg runtime "$runtime" \
  --arg name "$name" \
  --arg date "$date" \
  --arg commit "$commit" \
  --argjson report "$report" \
  --argjson dependencies "$dependencies" \
  --argjson versions "$versions" \
  '{runtime: $runtime, date: $date, commit: $commit, name: $name, report: $report, dependencies: $dependencies, versions: $versions}')

# Guardar en archivo
echo "$final_report" | jq -c > "${final_report_file}"
echo "✅ Reporte guardado en: ${final_report_file}"
