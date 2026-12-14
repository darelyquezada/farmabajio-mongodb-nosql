#!/usr/bin/env bash
set -euo pipefail

# Script de ejecución para el Ejercicio IV (Sharding en MongoDB):
# 0. Detiene y elimina contenedores previos y limpia volúmenes del proyecto
# 1. Levanta config-server, shard-1, shard-2 y mongos (iniciando config-server y shards primero)
# 2. Inicializa los replica sets internos (configReplSet, shard1ReplSet, shard2ReplSet) y registra los shards en mongos
# 3. Habilita sharding en 'farmabajio' y particiona 'ventas' con { folio: "hashed" }
# 4. Ejecuta el script Python para insertar 50,000 ventas y muestra la distribución entre shards
# 5. Ejecuta explain("executionStats") buscando por 'folio' (1 shard) y por 'sucursal' (2 shards)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Detectar ruta del script de carga en Python
if [[ -f "${SCRIPT_DIR}/cargar_ventas.py" ]]; then
  SEED_SCRIPT="${SCRIPT_DIR}/cargar_ventas.py"
elif [[ -f "${SCRIPT_DIR}/seed_ventas.py" ]]; then
  SEED_SCRIPT="${SCRIPT_DIR}/seed_ventas.py"
elif [[ -f "${PROJECT_DIR}/cargar_ventas.py" ]]; then
  SEED_SCRIPT="${PROJECT_DIR}/cargar_ventas.py"
elif [[ -f "${PROJECT_DIR}/seed_ventas.py" ]]; then
  SEED_SCRIPT="${PROJECT_DIR}/seed_ventas.py"
else
  echo "Error: No se encontró el script de carga (cargar_ventas.py o seed_ventas.py)." >&2
  exit 1
fi

echo "==> 0. Limpiando contenedores en ejecución previa y estado anterior del proyecto..."
RUNNING_CONTAINERS="$(docker ps -q)"
if [[ -n "${RUNNING_CONTAINERS}" ]]; then
  docker rm -f ${RUNNING_CONTAINERS}
fi
docker compose -f "${PROJECT_DIR}/docker-compose.yml" down -v --remove-orphans

echo "==> 1. Levantando config-server, shard-1 y shard-2..."
docker compose -f "${PROJECT_DIR}/docker-compose.yml" up -d --wait config-server shard-1 shard-2

echo "==> 2a. Inicializando replica sets internos (configReplSet, shard1ReplSet, shard2ReplSet)..."
docker exec farmabajio-config-server mongosh --port 27019 --quiet --eval '
rs.initiate({
  _id: "configReplSet",
  configsvr: true,
  members: [{ _id: 0, host: "config-server:27019" }]
});
'

docker exec farmabajio-shard-1 mongosh --port 27018 --quiet --eval '
rs.initiate({
  _id: "shard1ReplSet",
  members: [{ _id: 0, host: "shard-1:27018" }]
});
'

docker exec farmabajio-shard-2 mongosh --port 27020 --quiet --eval '
rs.initiate({
  _id: "shard2ReplSet",
  members: [{ _id: 0, host: "shard-2:27020" }]
});
'

echo "Esperando a que configReplSet, shard1ReplSet y shard2ReplSet elijan PRIMARY..."
until docker exec farmabajio-config-server mongosh --port 27019 --quiet --eval 'quit(rs.isMaster().ismaster ? 0 : 1)' >/dev/null 2>&1; do
  sleep 1
done
until docker exec farmabajio-shard-1 mongosh --port 27018 --quiet --eval 'quit(rs.isMaster().ismaster ? 0 : 1)' >/dev/null 2>&1; do
  sleep 1
done
until docker exec farmabajio-shard-2 mongosh --port 27020 --quiet --eval 'quit(rs.isMaster().ismaster ? 0 : 1)' >/dev/null 2>&1; do
  sleep 1
done

echo "==> 2b. Levantando router mongos y registrando ambos shards..."
docker compose -f "${PROJECT_DIR}/docker-compose.yml" up -d --wait mongos

docker exec farmabajio-mongos mongosh --port 27017 --quiet --eval '
sh.addShard("shard1ReplSet/shard-1:27018");
sh.addShard("shard2ReplSet/shard-2:27020");
printjson(sh.status());
'

echo "==> 3. Habilitando sharding en 'farmabajio' y particionando 'ventas' por { folio: "hashed" }..."
docker exec farmabajio-mongos mongosh --port 27017 --quiet --eval '
const admin = db.getSiblingDB("admin");
printjson(admin.runCommand({ enableSharding: "farmabajio" }));
printjson(admin.runCommand({
  shardCollection: "farmabajio.ventas",
  key: { folio: "hashed" }
}));
'

echo "==> 4. Cargando 50,000 ventas de prueba con Python y verificando distribución..."
python3 "${SEED_SCRIPT}"

docker exec farmabajio-mongos mongosh --port 27017 --quiet --eval '
const db = db.getSiblingDB("farmabajio");
db.ventas.getShardDistribution();
'

echo "==> 5a. Búsqueda por 'folio' (shard key -> debe ir a 1 solo shard: SINGLE_SHARD)..."
docker exec farmabajio-mongos mongosh --port 27017 --quiet --eval '
const db = db.getSiblingDB("farmabajio");
const muestra = db.ventas.findOne();
const res = db.ventas.find({ folio: muestra.folio }).explain("executionStats");
printjson({
  folioBuscado: muestra.folio,
  winningStage: res.queryPlanner.winningPlan.stage,
  shardsConsultados: res.executionStats.executionStages.shards.map(s => s.shardName),
  nReturned: res.executionStats.nReturned,
  totalKeysExamined: res.executionStats.totalKeysExamined,
  totalDocsExamined: res.executionStats.totalDocsExamined,
  executionTimeMillis: res.executionStats.executionTimeMillis
});
'

echo "==> 5b. Búsqueda por 'sucursal' (no es shard key -> debe ir a los 2 shards: SHARD_MERGE)..."
docker exec farmabajio-mongos mongosh --port 27017 --quiet --eval '
const db = db.getSiblingDB("farmabajio");
const res = db.ventas.find({ sucursal: "Aguascalientes" }).explain("executionStats");
printjson({
  sucursalBuscada: "Aguascalientes",
  winningStage: res.queryPlanner.winningPlan.stage,
  shardsConsultados: res.executionStats.executionStages.shards.map(s => ({
    shardName: s.shardName,
    nReturned: s.nReturned,
    docsExamined: s.totalDocsExamined
  })),
  nReturnedTotal: res.executionStats.nReturned,
  totalKeysExamined: res.executionStats.totalKeysExamined,
  totalDocsExamined: res.executionStats.totalDocsExamined,
  executionTimeMillis: res.executionStats.executionTimeMillis
});
'

echo "==> Flujo del Ejercicio IV completado."