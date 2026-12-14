#!/usr/bin/env bash
set -euo pipefail

# Script de ejecución para el Ejercicio III (Replica Set en MongoDB):
# 0. Detiene y elimina contenedores previos y limpia volúmenes del proyecto
# 1. Levanta los 3 nodos (replica-primario, replica-secundario-1, replica-secundario-2)
# 2. Inicializa el replica set rs0 y verifica cuál es PRIMARY y cuáles SECONDARY
# 3. Inserta recetas en el primario y verifica replicación en un secundario
# 4. Detiene el primario actual, mide la elección del nuevo primario y vuelve a encender el nodo anterior

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "==> 0. Limpiando contenedores en ejecución previa y estado anterior del proyecto..."
RUNNING_CONTAINERS="$(docker ps -q)"
if [[ -n "${RUNNING_CONTAINERS}" ]]; then
  docker rm -f ${RUNNING_CONTAINERS}
fi
docker compose -f "${PROJECT_DIR}/docker-compose.yml" down -v --remove-orphans

echo "==> 1. Levantando los 3 servidores del replica set con Docker Compose..."
docker compose -f "${PROJECT_DIR}/docker-compose.yml" up -d --wait

echo "==> 2a. Inicializando el replica set 'rs0'..."
docker exec farmabajio-replica-primario mongosh --quiet --eval '
rs.initiate({
  _id: "rs0",
  members: [
    { _id: 0, host: "replica-primario:27017", priority: 2 },
    { _id: 1, host: "replica-secundario-1:27017", priority: 1 },
    { _id: 2, host: "replica-secundario-2:27017", priority: 1 }
  ]
});
'

echo "Esperando a que se complete la elección inicial de PRIMARY..."
until docker exec farmabajio-replica-primario mongosh --quiet --eval 'quit(rs.isMaster().ismaster ? 0 : 1)' >/dev/null 2>&1; do
  sleep 1
done

echo "==> 2b. Estado inicial del replica set (PRIMARY y SECONDARY):"
docker exec farmabajio-replica-primario mongosh --quiet --eval '
printjson(rs.status().members.map(m => ({ name: m.name, stateStr: m.stateStr, health: m.health })));
'

echo "==> 3a. Insertando recetas en el nodo primario..."
docker exec farmabajio-replica-primario mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
db.recetas.insertMany([
  {
    folio_receta: "REC-REP-001",
    fecha: new Date(),
    sucursal: "Aguascalientes",
    paciente: { id_paciente: "PAC-00010", nombre: "Sofía Herrera" },
    medico: { nombre: "Dr. Luis Navarro", cedula: "4411223" },
    medicamentos: [{ nombre: "Losartán 50 mg", dosis: "1 cada 24h", cantidad: 30 }]
  },
  {
    folio_receta: "REC-REP-002",
    fecha: new Date(),
    sucursal: "Jalisco",
    paciente: { id_paciente: "PAC-00025", nombre: "Diego Ramos" },
    medico: { nombre: "Dra. Elena Ortiz", cedula: "9988776" },
    medicamentos: [{ nombre: "Omeprazol 20 mg", dosis: "1 en ayunas", cantidad: 14 }]
  }
]);
print("Total recetas en primario:", db.recetas.countDocuments());
'

sleep 2

echo "==> 3b. Leyendo recetas replicadas desde el nodo secundario (replica-secundario-1)..."
docker exec farmabajio-replica-secundario-1 mongosh --quiet --eval '
db.getMongo().setReadPref("secondary");
const db = db.getSiblingDB("farmabajio");
print("Total recetas en secundario:", db.recetas.countDocuments());
printjson(db.recetas.find({ folio_receta: { $in: ["REC-REP-001", "REC-REP-002"] } }).toArray());
'

echo "==> 4a. Apagando el nodo primario (farmabajio-replica-primario) y midiendo failover..."
START_TS=$(date +%s.%N)
date -u +"Inicio stop (UTC): %Y-%m-%dT%H:%M:%SZ"
docker stop farmabajio-replica-primario >/dev/null

NEW_PRIMARY=""
while [[ -z "${NEW_PRIMARY}" ]]; do
  NEW_PRIMARY=$(docker exec farmabajio-replica-secundario-1 mongosh --quiet --eval '
    const p = rs.status().members.find(m => m.stateStr === "PRIMARY");
    if (p) print(p.name);
  ' 2>/dev/null || true)
  [[ -z "${NEW_PRIMARY}" ]] && sleep 0.5
done

END_TS=$(date +%s.%N)
ELAPSED=$(awk -v start="${START_TS}" -v end="${END_TS}" 'BEGIN { printf "%.2f", end - start }')
date -u +"Nuevo primario detectado (UTC): %Y-%m-%dT%H:%M:%SZ"
echo "Nuevo PRIMARY elegido: ${NEW_PRIMARY} (tiempo transcurrido: ${ELAPSED} s)"

docker exec farmabajio-replica-secundario-1 mongosh --quiet --eval '
printjson(rs.status().members.map(m => ({ name: m.name, stateStr: m.stateStr, health: m.health })));
'

echo "==> 4b. Volviendo a encender farmabajio-replica-primario y comprobando su rol..."
docker start farmabajio-replica-primario >/dev/null
sleep 4

docker exec farmabajio-replica-secundario-1 mongosh --quiet --eval '
printjson(rs.status().members.map(m => ({ name: m.name, stateStr: m.stateStr, health: m.health })));
'

echo "==> Flujo del Ejercicio III completado."