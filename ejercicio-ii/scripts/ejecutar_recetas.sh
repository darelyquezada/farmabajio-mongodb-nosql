#!/usr/bin/env bash
set -euo pipefail

# Script de ejecución para el Ejercicio II:
# 0. Detiene y elimina contenedores corriendo anteriormente para liberar el puerto 27017
# 1. Levanta el contenedor de MongoDB (farmabajio-mongo) y espera a que esté healthy
# 2. Crea la colección `recetas` con validación $jsonSchema
# 3. Prueba el rechazo de una receta incompleta (sin paciente ni medicamentos)
# 4. Ejecuta el script Python para insertar 10,000 recetas de prueba
# 5. Ejecuta la consulta por paciente antes y después de crear el índice

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONTAINER_NAME="farmabajio-mongo"

# Detectar ruta del script de carga en Python
if [[ -f "${SCRIPT_DIR}/cargar_recetas.py" ]]; then
  SEED_SCRIPT="${SCRIPT_DIR}/cargar_recetas.py"
elif [[ -f "${SCRIPT_DIR}/seed_recetas.py" ]]; then
  SEED_SCRIPT="${SCRIPT_DIR}/seed_recetas.py"
elif [[ -f "${PROJECT_DIR}/cargar_recetas.py" ]]; then
  SEED_SCRIPT="${PROJECT_DIR}/cargar_recetas.py"
elif [[ -f "${PROJECT_DIR}/seed_recetas.py" ]]; then
  SEED_SCRIPT="${PROJECT_DIR}/seed_recetas.py"
else
  echo "Error: No se encontró el script de carga (cargar_recetas.py o seed_recetas.py)." >&2
  exit 1
fi

echo "==> 0. Limpiando contenedores en ejecución previa y estado anterior del proyecto..."
RUNNING_CONTAINERS="$(docker ps -q)"
if [[ -n "${RUNNING_CONTAINERS}" ]]; then
  docker rm -f ${RUNNING_CONTAINERS}
fi
docker compose -f "${PROJECT_DIR}/docker-compose.yml" down -v --remove-orphans

echo "==> 1. Levantando servicio MongoDB con Docker Compose..."
docker compose -f "${PROJECT_DIR}/docker-compose.yml" up -d --wait

echo "==> 2. Creando colección 'recetas' con validación \$jsonSchema en 'farmabajio'..."
docker exec "${CONTAINER_NAME}" mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
db.recetas.drop();
db.createCollection("recetas", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: ["paciente", "medicamentos"],
      properties: {
        folio_receta: { bsonType: "string" },
        fecha: { bsonType: "date" },
        sucursal: {
          enum: ["Aguascalientes", "Zacatecas", "Jalisco"]
        },
        paciente: {
          bsonType: "object",
          required: ["id_paciente", "nombre"],
          properties: {
            id_paciente: { bsonType: "string" },
            nombre: { bsonType: "string" }
          }
        },
        medico: {
          bsonType: "object",
          required: ["nombre", "cedula"],
          properties: {
            id_medico: { bsonType: "string" },
            nombre: { bsonType: "string" },
            cedula: { bsonType: "string" }
          }
        },
        medicamentos: {
          bsonType: "array",
          minItems: 1,
          items: {
            bsonType: "object",
            required: ["nombre", "dosis", "cantidad"],
            properties: {
              codigo_med: { bsonType: "string" },
              nombre: { bsonType: "string" },
              dosis: { bsonType: "string" },
              duracion_dias: { bsonType: "int" },
              cantidad: { bsonType: ["int", "double"] }
            }
          }
        }
      }
    }
  },
  validationLevel: "strict",
  validationAction: "error"
});
print("Colección recetas creada con validación estricta.");
'

echo "==> 3. Probando validación con receta incompleta (se espera rechazo)..."
docker exec "${CONTAINER_NAME}" mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
try {
  db.recetas.insertOne({
    folio_receta: "REC-ERR-001",
    fecha: new Date(),
    sucursal: "Zacatecas",
    medico: { nombre: "Dra. Laura Castro", cedula: "6543210" },
    medicamentos: []
  });
  print("ERROR INESPERADO: La receta incompleta fue aceptada.");
} catch (e) {
  print("Validación correcta, documento rechazado:", e.name, "-", e.message);
}
'

echo "==> 4. Cargando 10,000 recetas de prueba con Python..."
python3 "${SEED_SCRIPT}"

echo "==> 5a. Ejecutando explain('executionStats') ANTES del índice (COLLSCAN)..."
docker exec "${CONTAINER_NAME}" mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
const res = db.recetas.find({ "paciente.id_paciente": "PAC-00482" }).explain("executionStats");
printjson({
  winningStage: res.queryPlanner.winningPlan.stage,
  nReturned: res.executionStats.nReturned,
  totalKeysExamined: res.executionStats.totalKeysExamined,
  totalDocsExamined: res.executionStats.totalDocsExamined,
  executionTimeMillis: res.executionStats.executionTimeMillis
});
'

echo "==> 5b. Creando índice ascendente en 'paciente.id_paciente'..."
docker exec "${CONTAINER_NAME}" mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
print("Índice creado:", db.recetas.createIndex({ "paciente.id_paciente": 1 }));
'

echo "==> 5c. Ejecutando explain('executionStats') DESPUÉS del índice (IXSCAN + FETCH)..."
docker exec "${CONTAINER_NAME}" mongosh --quiet --eval '
const db = db.getSiblingDB("farmabajio");
const res = db.recetas.find({ "paciente.id_paciente": "PAC-00482" }).explain("executionStats");
printjson({
  winningStage: res.queryPlanner.winningPlan.stage,
  inputStage: res.queryPlanner.winningPlan.inputStage.stage,
  nReturned: res.executionStats.nReturned,
  totalKeysExamined: res.executionStats.totalKeysExamined,
  totalDocsExamined: res.executionStats.totalDocsExamined,
  executionTimeMillis: res.executionStats.executionTimeMillis
});
'

echo "==> Flujo del Ejercicio II completado."