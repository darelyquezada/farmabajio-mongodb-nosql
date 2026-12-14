import random
from datetime import datetime, timedelta, timezone
from pymongo import MongoClient

client = MongoClient("mongodb://localhost:27017/")
db = client["farmabajio"]
col = db["recetas"]

col.delete_many({})

sucursales = ["Aguascalientes", "Zacatecas", "Jalisco"]
medicamentos_pool = [
    ("MED-AMOX-500", "Amoxicilina 500 mg", "1 cápsula cada 8 horas", 7, 21),
    ("MED-LOSA-50", "Losartán 50 mg", "1 tableta cada 24 horas", 30, 30),
    ("MED-METF-850", "Metformina 850 mg", "1 tableta cada 12 horas con alimentos", 30, 60),
    ("MED-OMEP-20", "Omeprazol 20 mg", "1 cápsula en ayunas cada 24 horas", 14, 14),
    ("MED-PARA-500", "Paracetamol 500 mg", "1 tableta cada 8 horas por 3 días", 3, 9),
]

base_date = datetime(2026, 1, 1, tzinfo=timezone.utc)
docs = []

for i in range(1, 10001):
    pac_num = random.randint(1, 2500)
    meds_elegidos = random.sample(medicamentos_pool, k=random.randint(1, 3))
    docs.append({
        "folio_receta": f"REC-2026-{i:06d}",
        "fecha": base_date + timedelta(minutes=i * 15),
        "sucursal": random.choice(sucursales),
        "paciente": {
            "id_paciente": f"PAC-{pac_num:05d}",
            "nombre": f"Paciente {pac_num}"
        },
        "medico": {
            "id_medico": f"MED-{random.randint(1, 120):04d}",
            "nombre": f"Dr. Médico {random.randint(1, 120)}",
            "cedula": f"{random.randint(1000000, 9999999)}"
        },
        "medicamentos": [
            {
                "codigo_med": m[0],
                "nombre": m[1],
                "dosis": m[2],
                "duracion_dias": m[3],
                "cantidad": m[4]
            }
            for m in meds_elegidos
        ]
    })

col.insert_many(docs)
print("Insertadas:", col.count_documents({}))