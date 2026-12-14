# FarmaBajío — Implementación NoSQL con MongoDB y Docker

Repositorio del **Examen Tercer Parcial** de la materia **Ingeniería de Datos I** (Universidad Autónoma de Aguascalientes). Contiene los archivos de infraestructura con Docker Compose, scripts de carga de datos en Python y scripts automatizados en Bash para los casos prácticos de **FarmaBajío** (sucursales en Aguascalientes, Zacatecas y Jalisco).

---

## Requisitos previos

- **Docker** y **Docker Compose** (`docker compose`)
- **Python 3** con la librería `pymongo`:
  ```bash
  pip install pymongo
  ```
- Entorno tipo Unix/Linux con `bash` y `awk` (probado en Linux Mint).

---

## Estructura del repositorio

```text
farmabajio-mongodb-nosql/
├── ejercicio-ii/                 # Modelado de recetas, validación $jsonSchema e índices
│   ├── docker-compose.yml
│   └── scripts/
│       ├── cargar_recetas.py     # Carga 10,000 recetas sintéticas en farmabajio.recetas
│       └── ejecutar_recetas.sh   # Automatiza todo el flujo del Ejercicio II
├── ejercicio-iii/                # Replica Set de 3 nodos y pruebas de failover
│   ├── docker-compose.yml
│   └── scripts/
│       └── ejecutar_replica.sh   # Inicializa rs0, prueba replicación y mide failover
├── ejercicio-iv/                 # Clúster shardeado (config-server, 2 shards y mongos)
│   ├── docker-compose.yml
│   └── scripts/
│       ├── cargar_ventas.py      # Carga 50,000 ventas sintéticas en farmabajio.ventas
│       └── ejecutar_sharding.sh  # Levanta el clúster, shardea ventas y compara consultas
└── README.md
```

---

## Guía de ejecución

> **Nota importante:** Cada script `.sh` detiene y elimina los contenedores Docker que estén en ejecución previamente (`docker rm -f`) y limpia los volúmenes del ejercicio antes de arrancar, evitando conflictos con el puerto `27017`.

### 1. Ejercicio II — Recetas médicas, validación e índices

Levanta una instancia única de MongoDB 8 (`farmabajio-mongo`), crea la colección `recetas` con validación estricta `$jsonSchema`, verifica el rechazo de un documento incompleto, inserta **10,000 recetas** y compara el plan de ejecución (`explain("executionStats")`) antes (`COLLSCAN`) y después (`IXSCAN` + `FETCH`) de crear el índice en `paciente.id_paciente`.

```bash
cd ejercicio-ii
chmod +x scripts/ejecutar_recetas.sh
./scripts/ejecutar_recetas.sh
```

### 2. Ejercicio III — Replica Set y alta disponibilidad (Failover)

Levanta 3 nodos de MongoDB (`replica-primario`, `replica-secundario-1` y `replica-secundario-2`), inicializa el replica set `rs0`, inserta recetas en el primario, verifica la lectura desde un secundario, apaga el primario midiendo el tiempo de elección del nuevo `PRIMARY` y finalmente lo vuelve a encender para comprobar que se reincorpora como `SECONDARY`.

```bash
cd ejercicio-iii
chmod +x scripts/ejecutar_replica.sh
./scripts/ejecutar_replica.sh
```

### 3. Ejercicio IV — Sharding horizontal en colección `ventas`

Despliega un clúster shardeado compuesto por un servidor de configuración (`configReplSet`), dos shards (`shard1ReplSet` y `shard2ReplSet`) y un router (`mongos`). Habilita sharding en la base de datos `farmabajio`, particiona `ventas` mediante `{ folio: "hashed" }`, carga **50,000 ventas**, muestra su distribución entre ambos shards y compara una búsqueda dirigida por `folio` (`SINGLE_SHARD`) frente a una búsqueda dispersa por `sucursal` (`SHARD_MERGE`).

```bash
cd ejercicio-iv
chmod +x scripts/ejecutar_sharding.sh
./scripts/ejecutar_sharding.sh
```

---

## Limpieza al finalizar

Para detener y eliminar los contenedores y volúmenes del ejercicio que hayas ejecutado al final, corre dentro de su carpeta:

```bash
docker compose down -v
```
