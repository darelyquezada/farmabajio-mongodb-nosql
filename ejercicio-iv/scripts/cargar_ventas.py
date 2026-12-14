import random
from datetime import datetime, timedelta, timezone
from pymongo import MongoClient

client = MongoClient("mongodb://localhost:27017/")
db = client["farmabajio"]
col = db["ventas"]

col.delete_many({})

sucursales = ["Aguascalientes", "Zacatecas", "Jalisco"]
base_fecha = datetime(2026, 1, 1, tzinfo=timezone.utc)
batch = []

for i in range(1, 50001):
    sucursal = random.choice(sucursales)
    prefijo = {"Aguascalientes": "AGS", "Zacatecas": "ZAC", "Jalisco": "JAL"}[sucursal]
    batch.append({
        "folio": f"VTA-{prefijo}-{i:06d}",
        "sucursal": sucursal,
        "fecha": base_fecha + timedelta(minutes=i * 5),
        "cliente": f"CLI-{random.randint(1, 8000):05d}",
        "total": round(random.uniform(45.0, 2500.0), 2)
    })

    if len(batch) == 5000:
        col.insert_many(batch, ordered=False)
        batch.clear()

if batch:
    col.insert_many(batch, ordered=False)

print("Total ventas insertadas:", col.count_documents({}))